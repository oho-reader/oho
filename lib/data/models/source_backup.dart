import 'dart:convert';

import 'package:oho/data/services/sources/contract/manifest.dart';
import 'package:oho/domain/source.dart';

/// Validated portable source material. Never included in favorites-only exports.
class SourceBackup {
  SourceBackup({
    required this.script,
    required this.enabled,
    required this.order,
    required this.state,
    required this.secrets,
    required this.cookies,
    this.repositoryUrl,
  });
  final String script;
  final bool enabled;
  final int order;
  final Map<String, Object?> state;
  final Map<String, String> secrets;
  final Map<String, String> cookies;
  final String? repositoryUrl;
  String get id => parseSourceManifest(script).id;
  Map<String, Object?> toJson() => {
    'script': script,
    'enabled': enabled,
    'order': order,
    'state': state,
    'secrets': secrets,
    'cookies': cookies,
    if (repositoryUrl != null) 'repositoryUrl': repositoryUrl,
  };

  factory SourceBackup.fromJson(Map data) {
    final script = data['script'] as String;
    if (utf8.encode(script).length > SourceManifest.maxScriptBytes) {
      throw const FormatException('漫画源脚本过大');
    }
    parseSourceManifest(script);
    final state = Map<String, Object?>.from(data['state'] as Map);
    final settings = state['settings'] as List;
    final values = state['state'] as Map;
    final secrets = Map<String, String>.from(data['secrets'] as Map);
    final cookies = Map<String, String>.from(data['cookies'] as Map);
    bool validKey(Object? key) =>
        key is String && key.isNotEmpty && key.length <= 4096;
    if (settings.length > 10000 ||
        values.length > 10000 ||
        secrets.length > 10000 ||
        cookies.length > 10000 ||
        !values.keys.every(validKey) ||
        !secrets.keys.every(validKey)) {
      throw const FormatException('无效的漫画源状态');
    }
    final keys = <String>{};
    for (final row in settings) {
      if (row is! Map ||
          !validKey(row['key']) ||
          !keys.add(row['key'] as String) ||
          row['secret'] is! bool ||
          (row['secret'] == true && row['value'] != null)) {
        throw const FormatException('无效的漫画源设置');
      }
    }
    for (final entry in cookies.entries) {
      // CookieJar stores files under a fixed policy directory. No traversal/ADS.
      final parts = entry.key.split('/');
      if (parts.length != 2 ||
          !RegExp(r'^ie[01]_ps[01]$').hasMatch(parts[0]) ||
          !RegExp(r'^[a-zA-Z0-9_.-]+$').hasMatch(parts[1]) ||
          parts[1] == '.' ||
          parts[1] == '..' ||
          parts[1].length > 255) {
        throw const FormatException('无效的 Cookie 文件名');
      }
      base64Decode(entry.value);
    }
    final order = data['order'] as int;
    if (order < 0) throw const FormatException('无效的漫画源顺序');
    final rawRepoUrl = data['repositoryUrl'];
    if (rawRepoUrl != null &&
        (rawRepoUrl is! String ||
            rawRepoUrl.trim().isEmpty ||
            rawRepoUrl.length > 2048)) {
      throw const FormatException('无效的漫画源仓库来源');
    }
    return SourceBackup(
      script: script,
      enabled: data['enabled'] as bool,
      order: order,
      state: state,
      secrets: secrets,
      cookies: cookies,
      repositoryUrl: rawRepoUrl is String ? rawRepoUrl.trim() : null,
    );
  }
}
