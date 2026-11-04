import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashes;
import 'package:pointycastle/export.dart';

import '../../models/sources/api.dart';

const maxCryptoBytes = 8 * 1024 * 1024;

Uint8List sourceBytes(Object? value, {int limit = maxCryptoBytes}) {
  if (value is! Uint8List) {
    throw const SourceException('invalidData', 'Expected Uint8Array');
  }
  if (value.length > limit) {
    throw const SourceException('limitExceeded', 'Byte input too large');
  }
  return value;
}

/// Bound CPU and queued input across all sources, off the UI isolate.
class SourceCryptoHost {
  Future<void> _tail = Future.value();
  int _pending = 0;
  bool _closed = false;
  Future<SendPort>? _port;
  Isolate? _worker;
  ReceivePort? _messages;
  Completer<Object?>? _result;
  Future<Object?> call(String method, Map<String, Object?> args) async {
    if (_closed) throw const SourceException('cancelled', 'Crypto host closed');
    if (method == 'crypto.encode') {
      final text = args['text'];
      if (text is! String) {
        throw const SourceException('invalidData', 'Expected text');
      }
      if (text.length > maxCryptoBytes * 2) {
        throw const SourceException('limitExceeded', 'Text input too large');
      }
    } else {
      sourceBytes(args['bytes']);
      if (method == 'crypto.aesEcbDecrypt') sourceBytes(args['key'], limit: 32);
      if (method == 'crypto.hmacSha256') sourceBytes(args['key']);
    }
    if (_pending >= 4) {
      throw const SourceException('busy', 'Crypto processing queue full');
    }
    _pending++;
    final result = _tail.then((_) => _execute(method, args));
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    try {
      return await result;
    } finally {
      _pending--;
    }
  }

  Future<Object?> _execute(String method, Map<String, Object?> args) async {
    final port = await (_port ??= _start());
    final result = _result = Completer<Object?>();
    port.send((method, args));
    return result.future;
  }

  Future<SendPort> _start() async {
    final ready = Completer<SendPort>();
    final messages = _messages = ReceivePort();
    messages.listen((dynamic message) {
      if (message is SendPort) {
        ready.complete(message);
      } else if (message is Map) {
        final result = _result;
        _result = null;
        if (message['ok'] == true) {
          result?.complete(message['value']);
        } else {
          result?.completeError(
            SourceException.fromJson(
              Map<String, Object?>.from(message['error'] as Map),
            ),
          );
        }
      } else {
        const error = SourceException('cryptoError', 'Crypto worker exited');
        if (!ready.isCompleted) ready.completeError(error);
        _result?.completeError(error);
        _result = null;
        _port = null;
        _worker = null;
        messages.close();
      }
    });
    try {
      _worker = await Isolate.spawn(
        _sourceCryptoWorker,
        messages.sendPort,
        onError: messages.sendPort,
        onExit: messages.sendPort,
        debugName: 'source-crypto',
      );
    } catch (_) {
      messages.close();
      _port = null;
      rethrow;
    }
    return ready.future;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _tail;
    _worker?.kill(priority: Isolate.immediate);
    _messages?.close();
    _worker = null;
    _port = null;
  }
}

void _sourceCryptoWorker(SendPort parent) {
  final requests = ReceivePort();
  parent.send(requests.sendPort);
  requests.listen((dynamic message) {
    final (method, args) = message as (String, Map<String, Object?>);
    try {
      parent.send({'ok': true, 'value': sourceCrypto(method, args)});
    } catch (error) {
      parent.send({
        'ok': false,
        'error':
            (error is SourceException
                    ? error
                    : SourceException('cryptoError', '$error'))
                .toJson(),
      });
    }
  });
}

/// Raw keys only, no implicit password derivation, IV, or secret logging.
Object sourceCrypto(String method, Map<String, Object?> args) {
  if (method == 'crypto.encode') {
    final text = args['text'];
    if (text is! String) {
      throw const SourceException('invalidData', 'Expected text');
    }
    if (text.length > maxCryptoBytes * 2) {
      throw const SourceException('limitExceeded', 'Text input too large');
    }
    try {
      final Uint8List result;
      switch (args['encoding'] ?? 'utf8') {
        case 'utf8':
          result = Uint8List.fromList(utf8.encode(text));
        case 'base64':
          if (text.length % 4 != 0 ||
              !RegExp(
                r'^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$',
              ).hasMatch(text)) {
            throw const FormatException();
          }
          result = base64.decode(text);
        case 'hex':
          if (text.length.isOdd || !RegExp(r'^[0-9a-fA-F]*$').hasMatch(text)) {
            throw const FormatException();
          }
          result = Uint8List.fromList([
            for (var i = 0; i < text.length; i += 2)
              int.parse(text.substring(i, i + 2), radix: 16),
          ]);
        default:
          throw const SourceException('invalidData', 'Unknown encoding');
      }
      return sourceBytes(result);
    } on FormatException {
      throw const SourceException('invalidData', 'Invalid encoded text');
    }
  }
  final bytes = sourceBytes(args['bytes']);
  switch (method) {
    case 'crypto.decode':
      switch (args['encoding'] ?? 'utf8') {
        case 'utf8':
          try {
            return utf8.decode(bytes);
          } on FormatException {
            throw const SourceException('invalidData', 'Invalid UTF-8');
          }
        case 'base64':
          return base64.encode(bytes);
        case 'hex':
          return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
        default:
          throw const SourceException('invalidData', 'Unknown encoding');
      }
    case 'crypto.md5':
      return Uint8List.fromList(hashes.md5.convert(bytes).bytes);
    case 'crypto.sha256':
      return Uint8List.fromList(hashes.sha256.convert(bytes).bytes);
    case 'crypto.hmacSha256':
      final key = sourceBytes(args['key']);
      return Uint8List.fromList(
        hashes.Hmac(hashes.sha256, key).convert(bytes).bytes,
      );
    case 'crypto.aesEcbDecrypt':
      final key = sourceBytes(args['key'], limit: 32);
      final padding = args['padding'] ?? 'pkcs7';
      if (!{16, 24, 32}.contains(key.length) ||
          bytes.length % 16 != 0 ||
          !{'none', 'pkcs7'}.contains(padding) ||
          (padding == 'pkcs7' && bytes.isEmpty)) {
        throw const SourceException(
          'invalidData',
          'Invalid AES key, blocks or padding',
        );
      }
      final cipher = ECBBlockCipher(AESEngine())
        ..init(false, KeyParameter(key));
      final output = Uint8List(bytes.length);
      for (var i = 0; i < bytes.length; i += 16) {
        cipher.processBlock(bytes, i, output, i);
      }
      if (padding == 'none') return output;
      try {
        final count = PKCS7Padding().padCount(output);
        return Uint8List.fromList(output.sublist(0, output.length - count));
      } catch (_) {
        throw const SourceException('invalidData', 'Invalid AES padding');
      }
    default:
      throw const SourceException('unsupported', 'Unknown crypto method');
  }
}
