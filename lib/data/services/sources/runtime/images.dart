import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:oho/data/services/sources/runtime/crypto.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_constraints.dart';

/// Shared by all sources. Persistent worker isolate, one CPU job at a time, at most four admitted jobs.
class SourceImageHost {
  Future<void> _tail = Future.value();
  int _pending = 0;
  bool _closed = false;
  Future<SendPort>? _port;
  Isolate? _worker;
  ReceivePort? _messages;
  Completer<Object?>? _result;
  static const maxInputBytes = 32 * 1024 * 1024;
  static const maxOutputBytes = 32 * 1024 * 1024;
  static const maxPixels = 24 * 1024 * 1024;
  static const maxDimension = 32768;

  Future<Object?> call(String method, Map<String, Object?> args) async {
    if (_closed) throw const SourceException('cancelled', 'Image host closed');
    final bytes = sourceBytes(args['bytes'], limit: maxInputBytes);
    if (_pending >= 4) {
      throw const SourceException('busy', 'Image processing queue full');
    }
    _pending++;
    final previous = _tail;
    final transferableArgs = <String, Object?>{
      ...args,
      'bytes': TransferableTypedData.fromList([bytes]),
    };
    final result = previous.then((_) => _execute(method, transferableArgs));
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
    final value = await result.future;
    if (value is TransferableTypedData) {
      return value.materialize().asUint8List();
    }
    return value;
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
        const error = SourceException('imageError', 'Image worker exited');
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
        _sourceImageWorker,
        messages.sendPort,
        onError: messages.sendPort,
        onExit: messages.sendPort,
        debugName: 'source-image',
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

void _sourceImageWorker(SendPort parent) {
  final inbox = ReceivePort();
  parent.send(inbox.sendPort);
  inbox.listen((dynamic message) {
    final (String method, Map<String, Object?> args) =
        message as (String, Map<String, Object?>);
    try {
      final rawBytes = args['bytes'];
      final normalizedArgs = rawBytes is TransferableTypedData
          ? <String, Object?>{
              ...args,
              'bytes': rawBytes.materialize().asUint8List(),
            }
          : args;
      final value = _process(method, normalizedArgs);
      final payload = value is Uint8List
          ? TransferableTypedData.fromList([value])
          : value;
      parent.send({'ok': true, 'value': payload});
    } on SourceException catch (error) {
      parent.send({'ok': false, 'error': error.toJson()});
    } catch (error) {
      parent.send({
        'ok': false,
        'error': SourceException('imageError', '$error').toJson(),
      });
    }
  });
}

int _integer(Object? value, String name, {bool positive = false}) {
  if (value is! int || value < (positive ? 1 : 0)) {
    throw SourceException('invalidData', 'Invalid image $name');
  }
  return value;
}

void _dimensions(int width, int height) {
  if (width > SourceImageHost.maxDimension ||
      height > SourceImageHost.maxDimension ||
      width * height > SourceImageHost.maxPixels) {
    throw const SourceException('limitExceeded', 'Image dimensions too large');
  }
}

Object _process(String method, Map<String, Object?> args) {
  try {
    img.Decoder.defaultMaxPixels = SourceImageHost.maxPixels;
    final bytes = sourceBytes(
      args['bytes'],
      limit: SourceImageHost.maxInputBytes,
    );
    // Deliberately support only static JPEG/PNG/WebP. Animated sources must skip transforms.
    final img.Decoder decoder;
    if (img.JpegDecoder().isValidFile(bytes)) {
      decoder = img.JpegDecoder();
    } else if (img.PngDecoder().isValidFile(bytes)) {
      decoder = img.PngDecoder();
    } else if (img.WebPDecoder().isValidFile(bytes)) {
      decoder = img.WebPDecoder();
    } else {
      throw const SourceException(
        'unsupported',
        'Image processing supports static JPEG/PNG/WebP',
      );
    }
    final info = decoder.startDecode(bytes);
    if (info == null || info.width < 1 || info.height < 1) {
      throw const SourceException('invalidData', 'Invalid image');
    }
    _dimensions(info.width, info.height);
    if (info is img.WebPInfo ? info.hasAnimation : info.numFrames != 1) {
      throw const SourceException(
        'unsupported',
        'Animated image processing is unsupported',
      );
    }
    if (method == 'image.info') {
      return {'width': info.width, 'height': info.height};
    }
    if (method != 'image.compose') {
      throw const SourceException('unsupported', 'Unknown image method');
    }
    final width = _integer(args['width'], 'width', positive: true);
    final height = _integer(args['height'], 'height', positive: true);
    _dimensions(width, height);
    final pieces = args['pieces'];
    if (pieces is! List || pieces.isEmpty || pieces.length > 4096) {
      throw const SourceException(
        'invalidData',
        'Expected 1..4096 image pieces',
      );
    }
    final format = args['format'] ?? 'jpeg';
    final quality = args['quality'] ?? 90;
    if (!{'jpeg', 'png'}.contains(format) ||
        quality is! int ||
        quality < 1 ||
        quality > 100) {
      throw const SourceException('invalidData', 'Invalid image encoding');
    }
    var area = 0;
    final regions = <List<int>>[];
    for (final value in pieces) {
      final piece = sourceObject(value, 'piece');
      final sx = _integer(piece['sx'], 'sx');
      final sy = _integer(piece['sy'], 'sy');
      final w = _integer(piece['width'], 'piece width', positive: true);
      final h = _integer(piece['height'], 'piece height', positive: true);
      final dx = _integer(piece['dx'], 'dx');
      final dy = _integer(piece['dy'], 'dy');
      if (sx + w > info.width ||
          sy + h > info.height ||
          dx + w > width ||
          dy + h > height) {
        throw const SourceException(
          'invalidData',
          'Image region out of bounds',
        );
      }
      area += w * h;
      if (area > SourceImageHost.maxPixels * 2) {
        throw const SourceException(
          'limitExceeded',
          'Image region work too large',
        );
      }
      regions.add([sx, sy, w, h, dx, dy]);
    }
    final image = decoder.decodeFrame(0);
    if (image == null) {
      throw const SourceException('invalidData', 'Image decoding failed');
    }
    final output = img.Image(
      width: width,
      height: height,
      numChannels: format == 'png' ? 4 : 3,
    );
    for (final r in regions) {
      img.compositeImage(
        output,
        image,
        srcX: r[0],
        srcY: r[1],
        srcW: r[2],
        srcH: r[3],
        dstX: r[4],
        dstY: r[5],
        dstW: r[2],
        dstH: r[3],
        blend: img.BlendMode.direct,
      );
    }
    final Uint8List encoded = format == 'png'
        ? img.encodePng(output)
        : img.encodeJpg(output, quality: quality);
    if (encoded.length > SourceImageHost.maxOutputBytes) {
      throw const SourceException('limitExceeded', 'Encoded image too large');
    }
    return encoded;
  } on SourceException {
    rethrow;
  } catch (_) {
    throw const SourceException('invalidData', 'Image processing failed');
  }
}
