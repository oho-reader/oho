import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:oho/data/services/sources/contract/manifest.dart';
import 'package:oho/domain/remote_source.dart';
import 'package:oho/domain/source.dart';

const _remoteTimeout = Duration(seconds: 30);

abstract interface class RemoteSourceTransport {
  Future<Uint8List> getBytes(Uri uri, {required int maxBytes});
  void close();
}

class HttpRemoteSourceTransport implements RemoteSourceTransport {
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: _remoteTimeout,
      receiveTimeout: _remoteTimeout,
      headers: {'User-Agent': 'Oho'},
    ),
  );

  @override
  Future<Uint8List> getBytes(Uri uri, {required int maxBytes}) async {
    var current = uri;
    for (var redirects = 0; redirects < 6; redirects++) {
      validateRepositoryIndexUrl(current.toString());
      final response = await _dio.getUri<ResponseBody>(
        current,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (status) =>
              status == 200 || {301, 302, 303, 307, 308}.contains(status),
        ),
      );
      if (response.statusCode == 200) {
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in response.data!.stream) {
          if (bytes.length + chunk.length > maxBytes) {
            throw const SourceException('invalidManifest', '远程文件超过大小限制');
          }
          bytes.add(chunk);
        }
        return bytes.takeBytes();
      }
      await response.data!.stream.listen(null).cancel();
      final location = response.headers.value('location');
      if (location == null || location.trim().isEmpty) {
        throw const SourceException('requestFailed', '缺少重定向地址');
      }
      current = current.resolve(location);
    }
    throw const SourceException('requestFailed', '重定向次数过多');
  }

  @override
  void close() => _dio.close(force: true);
}

class DownloadedRemoteSource {
  const DownloadedRemoteSource(this.script, this.manifest);
  final String script;
  final SourceManifest manifest;
}

class RemoteSourceCatalogClient {
  RemoteSourceCatalogClient({RemoteSourceTransport? transport})
    : _transport = transport ?? HttpRemoteSourceTransport();

  final RemoteSourceTransport _transport;

  void close() => _transport.close();

  Future<RemoteSourceIndex> fetchIndex(String rawUrl) async {
    final uri = validateRepositoryIndexUrl(rawUrl);
    final normalizedUrl = uri.toString();
    final bytes = await _transport.getBytes(
      uri,
      maxBytes: RemoteSourceIndex.maxIndexBytes,
    );
    return parseRemoteSourceIndex(normalizedUrl, bytes);
  }

  Future<DownloadedRemoteSource> downloadSource(RemoteSourceEntry entry) async {
    if (!entry.isCompatible) {
      throw const SourceException('incompatibleApi', '该漫画源需要更新 App 后安装');
    }
    final indexUri = validateRepositoryIndexUrl(entry.repositoryUrl);
    final scriptUri = resolveRemoteScriptUri(indexUri, entry.path);
    final bytes = await _transport.getBytes(
      scriptUri,
      maxBytes: SourceManifest.maxScriptBytes,
    );
    if (bytes.length != entry.size) {
      throw const SourceException('integrityFailed', '漫画源脚本大小与索引不匹配');
    }
    final digest = sha256.convert(bytes).toString();
    if (digest != entry.sha256) {
      throw const SourceException('integrityFailed', '漫画源脚本 SHA-256 校验失败');
    }
    final String script;
    try {
      script = utf8.decode(bytes);
    } on FormatException {
      throw const SourceException('invalidManifest', '漫画源脚本不是有效的 UTF-8 文本');
    }
    final manifest = parseSourceManifest(script);
    if (manifest.id != entry.id ||
        manifest.name != entry.name ||
        manifest.version != entry.version ||
        manifest.apiVersionValue != entry.apiVersion) {
      throw const SourceException('integrityFailed', '漫画源脚本头部信息与仓库索引不一致');
    }
    return DownloadedRemoteSource(script, manifest);
  }
}

RemoteSourceIndex parseRemoteSourceIndex(String url, Uint8List bytes) {
  final indexUri = validateRepositoryIndexUrl(url);
  final Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(bytes));
  } on FormatException {
    throw const SourceException('invalidIndex', '仓库索引不是有效的 JSON');
  }
  if (decoded is! Map) {
    throw const SourceException('invalidIndex', '仓库索引根节点必须是 JSON 对象');
  }
  final formatVersion = decoded['formatVersion'];
  if (formatVersion is! int ||
      formatVersion != RemoteSourceIndex.supportedFormatVersion) {
    throw const SourceException('incompatibleIndex', '不支持的仓库索引格式版本');
  }
  final name = _requireString(decoded['name'], 'name', maxLen: 256);
  final description = _optionalString(
    decoded['description'],
    'description',
    maxLen: 2048,
  );
  final homepage = _optionalString(
    decoded['homepage'],
    'homepage',
    maxLen: 2048,
  );
  final rawSources = decoded['sources'];
  if (rawSources is! List || rawSources.length > 1000) {
    throw const SourceException('invalidIndex', '仓库索引中的 sources 字段无效');
  }
  final seenIds = <String>{};
  final entries = <RemoteSourceEntry>[];
  for (final item in rawSources) {
    if (item is! Map) {
      throw const SourceException('invalidIndex', '仓库索引包含无效的漫画源条目');
    }
    final id = _requireString(item['id'], 'id', maxLen: 128);
    if (id == 'local' ||
        !RegExp(r'^[a-z][a-z0-9]*(?:[._-][a-z0-9]+)*$').hasMatch(id)) {
      throw SourceException('invalidIndex', '无效的漫画源 ID: $id');
    }
    if (!seenIds.add(id)) {
      throw SourceException('invalidIndex', '仓库索引包含重复的漫画源 ID: $id');
    }
    final entryName = _requireString(item['name'], 'name', maxLen: 256);
    final version = _requireString(item['version'], 'version', maxLen: 128);
    final apiVersion = item['apiVersion'];
    if (apiVersion is! int || apiVersion < 1) {
      throw const SourceException('invalidIndex', '无效的 apiVersion');
    }
    final path = _requireString(item['path'], 'path', maxLen: 1024);
    try {
      resolveRemoteScriptUri(indexUri, path);
    } on FormatException catch (error) {
      throw SourceException('invalidIndex', error.message);
    }
    final size = item['size'];
    if (size is! int || size <= 0 || size > SourceManifest.maxScriptBytes) {
      throw const SourceException('invalidIndex', '无效的脚本大小');
    }
    final hash = _requireString(item['sha256'], 'sha256', maxLen: 64);
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)) {
      throw const SourceException('invalidIndex', '无效的 SHA-256 校验值');
    }
    entries.add(
      RemoteSourceEntry(
        repositoryUrl: indexUri.toString(),
        id: id,
        name: entryName,
        version: version,
        apiVersion: apiVersion,
        description: _optionalString(
          item['description'],
          'description',
          maxLen: 2048,
        ),
        author: _optionalString(item['author'], 'author', maxLen: 256),
        path: path,
        size: size,
        sha256: hash,
      ),
    );
  }
  return RemoteSourceIndex(
    formatVersion: formatVersion,
    url: indexUri.toString(),
    name: name,
    description: description,
    homepage: homepage,
    sources: List.unmodifiable(entries),
  );
}

String _requireString(Object? value, String field, {required int maxLen}) {
  if (value is! String || value.trim().isEmpty || value.length > maxLen) {
    throw SourceException('invalidIndex', '索引缺少或包含无效字段: $field');
  }
  return value.trim();
}

String? _optionalString(Object? value, String field, {required int maxLen}) {
  if (value == null) return null;
  if (value is! String || value.length > maxLen) {
    throw SourceException('invalidIndex', '索引字段无效: $field');
  }
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}
