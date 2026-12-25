import 'package:oho/domain/source.dart';

class SourceRepositoryConfig {
  const SourceRepositoryConfig({
    required this.url,
    required this.name,
    this.description,
    this.homepage,
    required this.addedAt,
  });

  final String url;
  final String name;
  final String? description;
  final String? homepage;
  final int addedAt;

  SourceRepositoryConfig copyWith({
    String? name,
    String? description,
    bool clearDescription = false,
    String? homepage,
    bool clearHomepage = false,
    int? addedAt,
  }) => SourceRepositoryConfig(
    url: url,
    name: name ?? this.name,
    description: clearDescription ? null : (description ?? this.description),
    homepage: clearHomepage ? null : (homepage ?? this.homepage),
    addedAt: addedAt ?? this.addedAt,
  );

  Map<String, Object?> toJson() => {
    'url': url,
    'name': name,
    if (description != null) 'description': description,
    if (homepage != null) 'homepage': homepage,
    'addedAt': addedAt,
  };

  factory SourceRepositoryConfig.fromJson(Map data) {
    final url = data['url'];
    final name = data['name'];
    final description = data['description'];
    final homepage = data['homepage'];
    final addedAt = data['addedAt'];
    if (url is! String || url.trim().isEmpty || url.length > 2048) {
      throw const FormatException('无效的漫画源仓库地址');
    }
    final normalizedUrl = validateRepositoryIndexUrl(url).toString();
    if (name is! String || name.trim().isEmpty || name.length > 256) {
      throw const FormatException('无效的漫画源仓库名称');
    }
    if (description != null &&
        (description is! String || description.length > 2048)) {
      throw const FormatException('无效的漫画源仓库描述');
    }
    if (homepage != null && (homepage is! String || homepage.length > 2048)) {
      throw const FormatException('无效的漫画源仓库主页');
    }
    if (addedAt is! int || addedAt < 0) {
      throw const FormatException('无效的漫画源仓库时间');
    }
    return SourceRepositoryConfig(
      url: normalizedUrl,
      name: name.trim(),
      description: description?.trim().isEmpty == true
          ? null
          : description?.trim(),
      homepage: homepage?.trim().isEmpty == true ? null : homepage?.trim(),
      addedAt: addedAt,
    );
  }
}

class RemoteSourceEntry {
  const RemoteSourceEntry({
    required this.repositoryUrl,
    required this.id,
    required this.name,
    required this.version,
    required this.apiVersion,
    this.description,
    this.author,
    required this.path,
    required this.size,
    required this.sha256,
  });

  final String repositoryUrl;
  final String id;
  final String name;
  final String version;
  final int apiVersion;
  final String? description;
  final String? author;
  final String path;
  final int size;
  final String sha256;

  bool get isCompatible => apiVersion == SourceManifest.apiVersion;
}

class RemoteSourceIndex {
  const RemoteSourceIndex({
    required this.formatVersion,
    required this.url,
    required this.name,
    this.description,
    this.homepage,
    required this.sources,
  });

  static const supportedFormatVersion = 1;
  static const maxIndexBytes = 2 * 1024 * 1024;

  final int formatVersion;
  final String url;
  final String name;
  final String? description;
  final String? homepage;
  final List<RemoteSourceEntry> sources;
}

enum RemoteSourceStatus { notInstalled, installed, updatable, incompatible }

bool isLocalDebugHost(String host) =>
    host == 'localhost' || host == '127.0.0.1';

/// Validates a repository index URL. Only HTTPS (and localhost HTTP for debug)
/// is permitted, with no user info or fragment. Never auto-completes paths.
Uri validateRepositoryIndexUrl(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty || trimmed.length > 2048) {
    throw const FormatException('请输入有效的仓库地址');
  }
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme || !uri.hasAuthority || uri.host.isEmpty) {
    throw const FormatException('仓库地址格式无效');
  }
  final scheme = uri.scheme.toLowerCase();
  final host = uri.host.toLowerCase();
  final allowedHttp = scheme == 'http' && isLocalDebugHost(host);
  if (scheme != 'https' && !allowedHttp) {
    throw const FormatException('仅支持 HTTPS 仓库地址');
  }
  if (uri.userInfo.isNotEmpty || uri.hasFragment) {
    throw const FormatException('仓库地址不能包含认证信息或片段');
  }
  return uri;
}

/// Resolves a relative POSIX `.js` path against [indexUri], enforcing no path
/// traversal and identical origin (scheme, host, port).
Uri resolveRemoteScriptUri(Uri indexUri, String relativePath) {
  final trimmed = relativePath.trim();
  if (trimmed.isEmpty ||
      trimmed.startsWith('/') ||
      trimmed.contains('\\') ||
      trimmed.contains('://') ||
      trimmed.contains('?') ||
      trimmed.contains('#') ||
      !trimmed.toLowerCase().endsWith('.js')) {
    throw const FormatException('无效的漫画源相对路径');
  }
  final segments = trimmed.split('/');
  if (segments.any((s) => s.isEmpty || s == '.' || s == '..')) {
    throw const FormatException('漫画源路径包含不允许的段');
  }
  final resolved = indexUri.resolve(trimmed);
  if (resolved.scheme.toLowerCase() != indexUri.scheme.toLowerCase() ||
      resolved.host.toLowerCase() != indexUri.host.toLowerCase() ||
      resolved.port != indexUri.port) {
    throw const FormatException('漫画源脚本必须与仓库索引同源');
  }
  return resolved;
}

class _SemVer {
  const _SemVer(this.major, this.minor, this.patch, this.prerelease);
  final int major;
  final int minor;
  final int patch;
  final List<String> prerelease;

  static final _pattern = RegExp(
    r'^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?(?:\+[0-9A-Za-z.-]+)?$',
  );

  static _SemVer? tryParse(String raw) {
    final match = _pattern.firstMatch(raw.trim());
    if (match == null) return null;
    final major = int.tryParse(match.group(1)!);
    final minor = int.tryParse(match.group(2)!);
    final patch = int.tryParse(match.group(3)!);
    if (major == null || minor == null || patch == null) return null;
    final pre = match.group(4);
    return _SemVer(
      major,
      minor,
      patch,
      pre == null ? const [] : pre.split('.'),
    );
  }

  int compareTo(_SemVer other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);
    if (prerelease.isEmpty && other.prerelease.isEmpty) return 0;
    if (prerelease.isEmpty) return 1;
    if (other.prerelease.isEmpty) return -1;
    final minLen = prerelease.length < other.prerelease.length
        ? prerelease.length
        : other.prerelease.length;
    for (var i = 0; i < minLen; i++) {
      final a = prerelease[i];
      final b = other.prerelease[i];
      if (a == b) continue;
      final aNum = int.tryParse(a);
      final bNum = int.tryParse(b);
      if (aNum != null && bNum != null) return aNum.compareTo(bNum);
      if (aNum != null) return -1;
      if (bNum != null) return 1;
      return a.compareTo(b);
    }
    return prerelease.length.compareTo(other.prerelease.length);
  }
}

/// Returns `< 0`, `0`, `> 0` for valid SemVer strings, or `null` if either is
/// not a valid SemVer string.
int? compareSemver(String a, String b) {
  final parsedA = _SemVer.tryParse(a);
  final parsedB = _SemVer.tryParse(b);
  if (parsedA == null || parsedB == null) return null;
  return parsedA.compareTo(parsedB);
}

/// Returns true only when both versions are valid SemVer and [remote] is
/// strictly newer than [installed].
bool isNewerVersion(String remote, String installed) {
  final comparison = compareSemver(remote, installed);
  return comparison != null && comparison > 0;
}
