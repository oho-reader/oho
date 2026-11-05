import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:koni_archive/io.dart' as koni;
import 'package:oho/data/services/local/archive.dart';
import 'package:oho/data/services/local/directory.dart';
import 'package:path/path.dart' as p;

/// A session-owned worker: indexes containers without reading image contents,
/// then decodes selected entries directly to caller-owned staging files.
/// A small reader LRU bounds open files and solid-container decoder caches.
class ContainerArchive {
  ContainerArchive._(
    this._isolate,
    this._commands,
    this._lifecycle,
    this._subscription,
    this._stopped,
  );
  final Isolate _isolate;
  final SendPort _commands;
  final ReceivePort _lifecycle;
  final StreamSubscription<dynamic> _subscription;
  final Completer<String> _stopped;
  final Set<ReceivePort> _pending = {};
  Future<void>? _closing;

  void _notifyStopped(String reason) {
    for (final reply in _pending) {
      reply.sendPort.send({'stopped': reason});
    }
  }

  static Future<ContainerArchive> create() async {
    final ready = ReceivePort();
    final lifecycle = ReceivePort();
    final stopped = Completer<String>();
    ContainerArchive? archive;
    final subscription = lifecycle.listen((event) {
      final reason = event is List ? event.join('\n') : '压缩包处理进程已退出';
      if (!stopped.isCompleted) stopped.complete(reason);
      archive?._notifyStopped(reason);
    });
    Isolate? isolate;
    try {
      isolate = await Isolate.spawn(
        _worker,
        ready.sendPort,
        onExit: lifecycle.sendPort,
        onError: lifecycle.sendPort,
      );
      final commands = await Future.any<SendPort>([
        ready.first.then((port) => port as SendPort),
        stopped.future.then((reason) => throw StateError(reason)),
      ]);
      archive = ContainerArchive._(
        isolate,
        commands,
        lifecycle,
        subscription,
        stopped,
      );
      return archive;
    } catch (_) {
      isolate?.kill(priority: Isolate.immediate);
      await subscription.cancel();
      lifecycle.close();
      rethrow;
    } finally {
      ready.close();
    }
  }

  Future<Object?> _call(
    String operation,
    Map<String, Object?> arguments,
  ) async {
    if (_closing != null && operation != 'close') {
      throw StateError('压缩包会话已关闭');
    }
    if (_stopped.isCompleted) throw StateError(await _stopped.future);
    final reply = ReceivePort();
    _pending.add(reply);
    try {
      _commands.send((operation, arguments, reply.sendPort));
      final result = await reply.first as Map;
      if (result['stopped'] != null) {
        throw StateError(result['stopped'] as String);
      }
      if (result.containsKey('error')) {
        final message = result['error'] as String;
        final Object error = result['io'] == true
            ? FileSystemException(
                message,
                arguments['destination'] as String? ?? '',
              )
            : FormatException(message);
        Error.throwWithStackTrace(
          error,
          StackTrace.fromString(result['stack'] as String),
        );
      }
      return result['value'];
    } finally {
      _pending.remove(reply);
      reply.close();
    }
  }

  Future<ArchiveImportEntry> open(String source, String title) async {
    final paths = (await _call('index', {'source': source}) as List)
        .cast<String>();
    final root = ArchiveImportEntry._(this, source, '', title, true);
    final nodes = <String, ArchiveImportEntry>{'': root};
    for (final path in paths) {
      final parts = path.split('/');
      var prefix = '';
      var parent = root;
      for (var i = 0; i < parts.length; i++) {
        prefix = prefix.isEmpty ? parts[i] : '$prefix/${parts[i]}';
        final key = prefix.toLowerCase();
        final directory = i < parts.length - 1;
        var node = nodes[key];
        if (node != null) {
          if (node.isDirectory != directory || node._entry != prefix) {
            throw const FormatException('压缩包包含冲突的文件或目录路径');
          }
        } else {
          node = ArchiveImportEntry._(
            this,
            source,
            prefix,
            parts[i],
            directory,
          );
          nodes[key] = node;
          parent._children.add(node);
        }
        parent = node;
      }
    }
    return root;
  }

  Future<Uint8List> _read(String source, String entry) async {
    final data = await _call('read', {'source': source, 'entry': entry});
    return (data as TransferableTypedData).materialize().asUint8List();
  }

  Future<int> _write(
    String source,
    String entry,
    String destination,
    int limit,
  ) async => await _call('write', {
    'source': source,
    'entry': entry,
    'destination': destination,
    'limit': limit,
  }) as int;

  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    try {
      await _call('close', {});
    } on StateError {
      // An exited worker owns no live handles. Its exit notification can also
      // race its successful close reply because they use different ports.
    } finally {
      _isolate.kill(priority: Isolate.immediate);
      await _subscription.cancel();
      _lifecycle.close();
      if (!_stopped.isCompleted) _stopped.complete('压缩包会话已关闭');
      _notifyStopped('压缩包会话已关闭');
    }
  }

  static Future<void> _worker(SendPort ready) async {
    final commands = ReceivePort();
    final readers = <String, _ContainerReader>{};
    ready.send(commands.sendPort);
    try {
      await for (final raw in commands) {
        final (operation, arguments, reply) =
            raw as (String, Map<String, Object?>, SendPort);
        try {
          if (operation == 'close') {
            for (final reader in readers.values) {
              await reader.close();
            }
            readers.clear();
            reply.send({'value': null});
            break;
          }
          final source = arguments['source'] as String;
          var reader = readers.remove(source);
          if (reader == null) {
            // Solid decoders may retain a whole decoded block. Keep at most
            // one RAR/7Z reader alive, rather than multiplying that memory by
            // the number of comics in a batch. ZIP readers retain only indexes.
            for (final key in readers.keys.toList()) {
              if (readers[key]!._native != null) {
                await readers.remove(key)!.close();
              }
            }
            if (readers.length >= 4) {
              await readers.remove(readers.keys.first)!.close();
            }
            reader = await _ContainerReader.open(source);
          }
          readers[source] = reader;
          final Object value;
          switch (operation) {
            case 'index':
              value = reader.items;
            case 'read':
              value = TransferableTypedData.fromList([
                await reader.read(arguments['entry'] as String),
              ]);
            case 'write':
              value = await reader.write(
                arguments['entry'] as String,
                arguments['destination'] as String,
                arguments['limit'] as int,
              );
            default:
              throw StateError('未知的压缩包操作');
          }
          reply.send({'value': value});
        } catch (error, stack) {
          reply.send({
            'error': error is FormatException ? error.message : '$error',
            'stack': '$stack',
            'io': error is FileSystemException,
          });
          if (operation == 'close') break;
        }
      }
    } finally {
      for (final reader in readers.values) {
        await reader.close();
      }
      commands.close();
    }
  }
}

/// Virtual entries share the same directory semantics as SAF/filesystem entries.
/// Image writes bypass openRead: no temporary extracted image, no second copy.
class ArchiveImportEntry extends ImportEntry {
  ArchiveImportEntry._(
    this._archive,
    this._source,
    this._entry,
    String name,
    bool directory,
  ) : super('$_source!/$_entry', name, isDirectory: directory);
  final ContainerArchive _archive;
  final String _source;
  final String _entry;
  final List<ImportEntry> _children = [];

  @override
  Future<List<ImportEntry>> children() async => List.of(_children);

  /// Only small metadata is collected in memory. Large entries must use writeTo.
  @override
  Stream<List<int>> openRead() async* {
    yield await _archive._read(_source, _entry);
  }

  @override
  Future<int> writeTo(
    String destination, {
    required int maxBytes,
    void Function()? checkCancellation,
  }) async {
    checkCancellation?.call();
    final count = await _archive._write(_source, _entry, destination, maxBytes);
    checkCancellation?.call();
    return count;
  }
}

class _ContainerReader {
  _ContainerReader();
  InputFileStream? _zipStream;
  koni.Archive? _native;
  final _zipEntries = <String, ZipFileHeader>{};
  final _nativeEntries = <String, koni.ArchiveEntry>{};
  final items = <String>[];

  static Future<_ContainerReader> open(String source) async {
    if (await File(source).length() > ArchiveImporter.maxExtractedBytes) {
      throw const FormatException('压缩包超过 2 GB');
    }
    final reader = _ContainerReader();
    try {
      await reader._index(source);
      return reader;
    } catch (_) {
      await reader.close();
      rethrow;
    }
  }

  static bool _supported(String name) =>
      ArchiveImporter.imageExtensions.contains(
        p.posix.extension(name).toLowerCase(),
      ) ||
      ArchiveImporter.supportedExtensions.contains(
        p.posix.extension(name).toLowerCase().replaceFirst('.', ''),
      ) ||
      {
        'comicinfo.xml',
        'oho-comic.json',
        'oho-collection.json',
      }.contains(p.posix.basename(name).toLowerCase());

  static String _safe(String raw) {
    final name = raw.replaceAll('\\', '/');
    final trimmed = name.endsWith('/')
        ? name.substring(0, name.length - 1)
        : name;
    final parts = trimmed.split('/');
    if (name.length > 4096 ||
        parts.length > 16 ||
        name.startsWith('/') ||
        name.contains(':') ||
        name.contains('\u0000') ||
        parts.any(
          (part) =>
              part.isEmpty ||
              part == '..' ||
              part == '.' ||
              part.endsWith('.') ||
              part.endsWith(' ') ||
              RegExp(
                r'^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)',
                caseSensitive: false,
              ).hasMatch(part),
        )) {
      throw const FormatException('压缩包包含不安全的路径');
    }
    return trimmed;
  }

  static bool _badMetadata(String name, int size) =>
      {
        'comicinfo.xml',
        'oho-comic.json',
      }.contains(p.posix.basename(name).toLowerCase()) &&
      (size <= 0 || size > 1024 * 1024);

  static int _limit(String name) {
    if (ArchiveImporter.supportedExtensions.contains(
      p.posix.extension(name).toLowerCase().replaceFirst('.', ''),
    )) {
      return ArchiveImporter.maxExtractedBytes;
    }
    return ArchiveImporter.imageExtensions.contains(
          p.posix.extension(name).toLowerCase(),
        )
        ? ArchiveImporter.maxImageBytes
        : 1024 * 1024;
  }

  Future<void> _index(String source) async {
    final handle = File(source).openSync();
    late final List<int> magic;
    try {
      magic = handle.readSync(6);
    } finally {
      handle.closeSync();
    }
    final seen = <String>{};
    var total = 0;
    void add(String name, int size) {
      if (!seen.add(name.toLowerCase())) {
        throw const FormatException('压缩包包含重复路径');
      }
      if (!_badMetadata(name, size)) {
        if (size <= 0 || size > _limit(name)) {
          throw FormatException('文件为空或超过大小限制：$name');
        }
        total += size;
        if (total > ArchiveImporter.maxExtractedBytes) {
          throw const FormatException('容器解压总量超过 2 GB');
        }
      }
      items.add(name);
    }

    bool same(List<int> signature) =>
        magic.length == signature.length &&
        magic.indexed.every((v) => v.$2 == signature[v.$1]);
    if (same(const [0x52, 0x61, 0x72, 0x21, 0x1a, 0x07]) ||
        same(const [0x37, 0x7a, 0xbc, 0xaf, 0x27, 0x1c])) {
      final archive = await koni.openArchiveFile(
        source,
        options: const koni.ArchiveReadOptions(
          maxEntrySize: ArchiveImporter.maxExtractedBytes,
          maxEntryCount: ArchiveImporter.maxPages * 2,
          maxContainerDecodeSize: ArchiveImporter.maxExtractedBytes,
          verifyChecksums: true,
        ),
      );
      _native = archive;
      for (final entry in archive.entries) {
        if (entry.isEncrypted) throw const FormatException('不支持加密压缩包');
        if (entry.pathEscapedRoot) throw const FormatException('压缩包包含不安全的路径');
        final name = _safe(entry.path);
        if (!entry.isFile) continue;
        if (!_supported(name)) continue;
        add(name, entry.uncompressedSize);
        _nativeEntries[name] = entry;
      }
      return;
    }
    final stream = InputFileStream(source);
    _zipStream = stream;
    final zip = ZipDirectory()..read(stream);
    if (zip.fileHeaders.length > ArchiveImporter.maxPages * 2) {
      throw const FormatException('压缩包条目过多');
    }
    for (final header in zip.fileHeaders) {
      if (header.generalPurposeBitFlag & 1 != 0 ||
          (header.file?.flags ?? 0) & 1 != 0) {
        throw const FormatException('不支持加密压缩包');
      }
      final name = _safe(header.filename);
      final mode = (header.externalFileAttributes >> 16) & 0xf000;
      if (mode == 0xa000) throw const FormatException('不支持压缩包中的符号链接');
      final directory =
          header.filename.replaceAll('\\', '/').endsWith('/') || mode == 0x4000;
      if (directory || !_supported(name)) continue;
      add(name, header.uncompressedSize);
      _zipEntries[name] = header;
    }
  }

  int _size(String entry) =>
      _zipEntries[entry]?.uncompressedSize ??
      _nativeEntries[entry]?.uncompressedSize ??
      (throw const FormatException('压缩包条目不存在'));

  void _checkSize(String entry, int limit) {
    final size = _size(entry);
    if (size <= 0 || size > limit || size > _limit(entry)) {
      throw FormatException('文件为空或超过大小限制：$entry');
    }
  }

  Future<Uint8List> read(String entry) async {
    _checkSize(entry, 1024 * 1024);
    final native = _nativeEntries[entry];
    if (native != null) {
      final bytes = await _native!.readBytes(native, maxSize: 1024 * 1024);
      if (bytes.length != native.uncompressedSize) {
        throw const FormatException('压缩文件损坏');
      }
      return bytes;
    }
    final memory = OutputMemoryStream();
    final output = _CheckedOutput(memory, _size(entry));
    _decodeZip(entry, output);
    return memory.getBytes();
  }

  Future<int> write(String entry, String destination, int limit) async {
    _checkSize(entry, limit);
    final file = File(destination);
    final target = OutputFileStream(destination);
    // Native readers already verify checksums while streaming.
    final output = _CheckedOutput(
      target,
      _size(entry),
      checksum: _native == null,
    );
    try {
      final native = _nativeEntries[entry];
      if (native != null) {
        await for (final chunk in _native!.openRead(native)) {
          output.writeBytes(chunk);
        }
        if (output.length != native.uncompressedSize) {
          throw const FormatException('压缩文件损坏');
        }
      } else {
        _decodeZip(entry, output);
      }
      return output.length;
    } catch (_) {
      target.closeSync();
      if (await file.exists()) await file.delete();
      rethrow;
    } finally {
      if (target.isOpen) target.closeSync();
    }
  }

  void _decodeZip(String entry, _CheckedOutput output) {
    final header = _zipEntries[entry]!;
    final file = header.file;
    if (file == null || file.uncompressedSize != header.uncompressedSize) {
      throw const FormatException('压缩文件损坏');
    }
    // CRC is accumulated by the same output that writes the decoded bytes.
    // verifyCrc32() would decode the entry a second time.
    file.decompress(output);
    if (output.length != header.uncompressedSize ||
        output.crc != header.crc32) {
      throw const FormatException('压缩文件校验失败');
    }
  }

  Future<void> close() async {
    await _native?.close();
    _native = null;
    _zipStream?.closeSync();
    _zipStream = null;
  }
}

/// Checks actual output size and CRC while retaining the decoder's bounded
/// back-reference access to the target stream. Never buffers an entire image.
class _CheckedOutput extends OutputStream {
  _CheckedOutput(this._target, this._limit, {this._checksum = true})
    : super(byteOrder: _target.byteOrder);
  final OutputStream _target;
  final int _limit;
  final bool _checksum;
  int _length = 0;
  int crc = 0;
  @override
  int get length => _length;
  @override
  void clear() => throw StateError('不允许重置解压输出');
  @override
  void flush() => _target.flush();
  @override
  Uint8List subset(int start, [int? end]) => _target.subset(start, end);
  @override
  void writeByte(int value) {
    if (_length >= _limit) throw const FormatException('解压大小超过限制');
    _target.writeByte(value);
    if (_checksum) crc = getCrc32Byte(crc ^ 0xffffffff, value) ^ 0xffffffff;
    _length++;
  }

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    final count = length ?? bytes.length;
    if (count > _limit - _length) throw const FormatException('解压大小超过限制');
    final chunk = count == bytes.length
        ? bytes
        : bytes is Uint8List
        ? Uint8List.sublistView(bytes, 0, count)
        : bytes.sublist(0, count);
    _target.writeBytes(chunk);
    if (_checksum) crc = getCrc32(chunk, crc);
    _length += count;
  }

  @override
  void writeStream(InputStream stream) {
    while (!stream.isEOS) {
      final count = stream.length < 256 * 1024 ? stream.length : 256 * 1024;
      writeBytes(stream.readBytes(count).toUint8List());
    }
  }
}
