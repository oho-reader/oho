import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

const translationSourceUrl = 'https://github.com/EhTagTranslation/Database';
const translationLicenseUrl = '$translationSourceUrl/blob/master/LICENSE.md';
const translationChanges =
    '仅提取纯文本译名和命名空间行名；不包含释义、图片或链接。原始数据库由 EhTagTranslation 及贡献者维护，非 Oho 所有。';
const translationAttribution =
    'EhTagTranslation/Database 及贡献者；主要采用 CC BY-NC-SA 3.0 中国大陆，部分条目另有来源许可。仅限非商业使用，须保留署名与许可。';

// GitHub API and release assets may pause while responding or redirecting.
// The repository separately bounds the total update duration.
const _downloadIdleTimeout = Duration(seconds: 30);

/// Transport must honor the cancellation token; the service also bounds bytes.
abstract interface class TranslationTransport {
  Future<Stream<List<int>>> open(Uri uri, CancelToken cancel);
  void close();
}

class GithubTranslationTransport implements TranslationTransport {
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: _downloadIdleTimeout,
      receiveTimeout: _downloadIdleTimeout,
      headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'Oho'},
    ),
  );

  @override
  Future<Stream<List<int>>> open(Uri uri, CancelToken cancel) async {
    // Follow only individually validated HTTPS redirects, never Dio's automatic ones.
    for (var redirects = 0; redirects < 6; redirects++) {
      validateTranslationUrl(uri);
      final response = await _dio.getUri<ResponseBody>(
        uri,
        cancelToken: cancel,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (status) =>
              status == 200 || {301, 302, 303, 307, 308}.contains(status),
        ),
      );
      if (response.statusCode == 200) return response.data!.stream;
      await response.data!.stream.listen(null).cancel();
      final location = response.headers.value('location');
      if (location == null) throw const FormatException('缺少下载重定向');
      uri = uri.resolve(location);
    }
    throw const FormatException('下载重定向过多');
  }

  @override
  void close() => _dio.close(force: true);
}

void validateTranslationUrl(Uri uri) {
  if (uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      uri.port != 443 ||
      !{
        'api.github.com',
        'github.com',
        'release-assets.githubusercontent.com',
        'objects.githubusercontent.com',
        'github-releases.githubusercontent.com',
      }.contains(uri.host)) {
    throw const FormatException('不受信任的翻译下载地址');
  }
  if (uri.host == 'github.com' &&
      !uri.path.startsWith('/EhTagTranslation/Database/releases/')) {
    throw const FormatException('不是翻译数据库资产');
  }
}

class TranslationIndex {
  TranslationIndex(
    Map<String, String> metadata,
    Map<String, Map<String, String>> names,
  ) : metadata = Map.unmodifiable(metadata),
      names = Map.unmodifiable({
        for (final entry in names.entries)
          entry.key: Map<String, String>.unmodifiable(entry.value),
      });
  final Map<String, String> metadata;
  final Map<String, Map<String, String>> names;
  String? lookup(String namespace, String name) {
    if (namespace != 'tag') return names[namespace]?[name];
    // Some sites expose unqualified content tags. Do not invent a gender or
    // match unrelated author/character names; only identical translations agree.
    final matches = <String>{
      for (final namespace in const ['female', 'male', 'mixed', 'other'])
        if (names[namespace]?[name] case final String label) label,
    };
    return matches.length == 1 ? matches.single : null;
  }

  Map<String, Object> toJson() => {'metadata': metadata, 'names': names};
}

TranslationIndex _decodeIndex(Map raw) {
  final metadata = Map<String, String>.from(raw['metadata'] as Map);
  if (metadata['source'] != translationSourceUrl ||
      metadata['license'] != translationLicenseUrl ||
      metadata['schema'] != '7' ||
      !RegExp(r'^[a-f0-9]{40}$').hasMatch(metadata['sha'] ?? '') ||
      DateTime.tryParse(metadata['published'] ?? '') == null ||
      (metadata['release'] ?? '').isEmpty) {
    throw const FormatException('无效缓存元数据');
  }
  final names = <String, Map<String, String>>{};
  for (final entry in (raw['names'] as Map).entries) {
    names[entry.key as String] = Map<String, String>.from(entry.value as Map);
  }
  if (!names.containsKey('rows')) throw const FormatException('缺少命名空间');
  return TranslationIndex(metadata, names);
}

TranslationIndex _parseText(Uint8List bytes, Map<String, String> release) {
  final raw = jsonDecode(utf8.decode(bytes)) as Map;
  if (raw['version'] != 7 ||
      raw['repo'] != translationSourceUrl ||
      raw['data'] is! List) {
    throw const FormatException(
      '不支持的 EhTagTranslation 数据格式（仅支持 version 7 text）',
    );
  }
  final sha = (raw['head'] as Map)['sha'];
  if (sha is! String || !RegExp(r'^[a-f0-9]{40}$').hasMatch(sha)) {
    throw const FormatException('无效数据库 SHA');
  }
  final names = <String, Map<String, String>>{};
  for (final group in raw['data'] as List) {
    final namespace = group['namespace'];
    final data = group['data'];
    if (namespace is! String ||
        namespace.isEmpty ||
        names.containsKey(namespace) ||
        data is! Map ||
        group['count'] != data.length ||
        group['frontMatters'] is! Map) {
      throw const FormatException('无效命名空间数据');
    }
    final translated = <String, String>{};
    for (final entry in data.entries) {
      final value = (entry.value as Map)['name'];
      if (entry.key is! String || value is! String || value.length > 2048) {
        throw const FormatException('无效纯文本译名');
      }
      if (value.isNotEmpty) translated[entry.key as String] = value;
    }
    names[namespace] = translated;
  }
  return _decodeIndex({
    'metadata': {
      ...release,
      'sha': sha,
      'schema': '7',
      'source': translationSourceUrl,
      'license': translationLicenseUrl,
    },
    'names': names,
  });
}

/// Immutable version files: rename is the commit point. A corrupt latest file
/// falls back to the previous complete snapshot, metadata and index together.
class TranslationCache {
  TranslationCache(this.directory);
  final Directory directory;
  static const maxBytes = 16 * 1024 * 1024;

  Future<List<File>> _files() async {
    if (!await directory.exists()) return [];
    final files = await directory
        .list()
        .where((f) => f is File && f.path.endsWith('.index'))
        .cast<File>()
        .toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  Future<TranslationIndex?> restore() async {
    for (final file in await _files()) {
      try {
        if (await file.length() > maxBytes) continue;
        final text = await file.readAsString();
        return await Isolate.run(() {
          final envelope = jsonDecode(text) as Map;
          final payload = envelope['payload'] as String;
          if (sha256.convert(utf8.encode(payload)).toString() !=
              envelope['digest']) {
            throw const FormatException('缓存校验失败');
          }
          return _decodeIndex(jsonDecode(payload) as Map);
        });
      } catch (_) {
        /* Try the older committed snapshot. */
      }
    }
    return null;
  }

  Future<void> commit(TranslationIndex index) async {
    await directory.create(recursive: true);
    final bytes = await Isolate.run(() {
      final payload = jsonEncode(index.toJson());
      final encoded = utf8.encode(
        jsonEncode({
          'payload': payload,
          'digest': sha256.convert(utf8.encode(payload)).toString(),
        }),
      );
      return Uint8List.fromList(encoded);
    });
    if (bytes.length > maxBytes) {
      throw const FormatException('缓存过大');
    }
    final path =
        '${directory.path}/${DateTime.now().microsecondsSinceEpoch}.index';
    final temp = File('$path.tmp');
    try {
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(path);
    } finally {
      if (await temp.exists()) await temp.delete();
    }
    try {
      for (final file in (await _files()).skip(2)) {
        await file.delete();
      }
    } catch (_) {
      /* Cleanup must not invalidate a committed snapshot. */
    }
  }
}

class TranslationDownloader {
  TranslationDownloader(this.transport);
  final TranslationTransport transport;
  static const maxDownloadBytes = 8 * 1024 * 1024;
  static final latest = Uri.parse(
    'https://api.github.com/repos/EhTagTranslation/Database/releases/latest',
  );

  Future<Uint8List> _read(Uri uri, int limit, CancelToken cancel) async {
    validateTranslationUrl(uri);
    if (cancel.isCancelled) throw cancel.cancelError!;
    final bytes = BytesBuilder(copy: false);
    final stream = await transport.open(uri, cancel);
    await for (final chunk in stream.timeout(_downloadIdleTimeout)) {
      if (cancel.isCancelled) throw cancel.cancelError!;
      if (bytes.length + chunk.length > limit) {
        throw const FormatException('翻译下载超过大小限制');
      }
      bytes.add(chunk);
    }
    if (cancel.isCancelled) throw cancel.cancelError!;
    return bytes.takeBytes();
  }

  Future<TranslationIndex?> download(
    CancelToken cancel, {
    String? currentRelease,
  }) async {
    final release = jsonDecode(
      utf8.decode(await _read(latest, 1024 * 1024, cancel)),
    ) as Map;
    final tag = release['tag_name'] as String;
    final published = release['published_at'] as String;
    if (tag.isEmpty || DateTime.tryParse(published) == null) {
      throw const FormatException('无效 Release');
    }
    if (tag == currentRelease) return null;
    final asset = (release['assets'] as List)
        .cast<Map>()
        .where((a) => a['name'] == 'db.text.json')
        .single;
    if (asset['size'] is! int ||
        asset['size'] <= 0 ||
        asset['size'] > maxDownloadBytes) {
      throw const FormatException('翻译资产过大或无效');
    }
    final digest = asset['digest'] as String?;
    if (digest != null && !RegExp(r'^sha256:[a-f0-9]{64}$').hasMatch(digest)) {
      throw const FormatException('不支持的资产摘要');
    }
    final bytes = await _read(
      Uri.parse(asset['browser_download_url'] as String),
      maxDownloadBytes,
      cancel,
    );
    if (bytes.length != asset['size']) {
      throw const FormatException('翻译资产完整性校验失败');
    }
    return Isolate.run(() {
      if (digest != null && 'sha256:${sha256.convert(bytes)}' != digest) {
        throw const FormatException('翻译资产完整性校验失败');
      }
      return _parseText(bytes, {
        'release': tag,
        'published': published,
        'digest': ?digest,
      });
    });
  }

  void close() => transport.close();
}
