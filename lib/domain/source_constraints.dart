import 'package:oho/domain/source.dart';

Map<String, Object?> sourceObject(Object? value, String label) {
  if (value is! Map || value.keys.any((key) => key is! String)) {
    throw SourceException('invalidData', '$label must be an object');
  }
  return Map<String, Object?>.from(value);
}

String sourceString(Object? value, String label) {
  if (value is! String || value.trim().isEmpty) {
    throw SourceException('invalidData', '$label must be a non-empty string');
  }
  return value;
}

/// Shared, offline parsing for source-declared server address settings.
/// Never silently discard credentials, queries, fragments or deployment paths.
String normalizeSourceAddress(String value, {bool allowPath = false}) {
  const invalid = SourceException('invalidData', '请输入有效的 HTTP(S) 服务器地址');
  final input = value.trim();
  if (input.isEmpty || RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(input)) {
    throw invalid;
  }
  final url = input.contains('://') ? input : 'https://$input';
  final match = RegExp(
    r'^https?://([^/?#]+)(/[^?#]*)?$',
    caseSensitive: false,
  ).firstMatch(url);
  if (match == null || match[1]!.contains('@')) throw invalid;
  final authority = match[1]!;
  if (!RegExp(
    r'^(\[[0-9a-f:.]+\]|[a-z0-9.-]+)(:\d+)?$',
    caseSensitive: false,
  ).hasMatch(authority)) {
    throw invalid;
  }
  final Uri uri;
  try {
    uri = Uri.parse(url);
    if (uri.host.isEmpty || uri.port < 1 || uri.port > 65535) throw invalid;
  } on FormatException {
    throw invalid;
  }
  if (!uri.host.contains(':')) {
    final host = uri.host.endsWith('.')
        ? uri.host.substring(0, uri.host.length - 1)
        : uri.host;
    if (host.length > 253 ||
        host
            .split('.')
            .any(
              (label) =>
                  label.isEmpty ||
                  label.length > 63 ||
                  !RegExp(
                    r'^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$',
                    caseSensitive: false,
                  ).hasMatch(label),
            )) {
      throw invalid;
    }
    if (RegExp(r'^[0-9.]+$').hasMatch(host) &&
        (host.split('.').length != 4 ||
            host.split('.').any((part) => (int.tryParse(part) ?? 256) > 255))) {
      throw invalid;
    }
  }
  // Check before Uri can normalize away traversal segments.
  final path = (match[2] ?? '').replaceFirst(RegExp(r'/+$'), '');
  if (RegExp(
    r'(?:^|/)\.{1,2}(?:/|$)|%2e|%2f|%5c',
    caseSensitive: false,
  ).hasMatch(path)) {
    throw invalid;
  }
  if (!allowPath && path.isNotEmpty) {
    throw const SourceException('invalidData', '服务器地址不能包含部署路径');
  }
  return '${uri.origin}$path';
}

/// Returns the value consumed by both persistence and source settings.get.
Object? normalizeSourceSetting(Map<String, Object?> setting, Object? value) {
  if (setting['address'] == null || value == null) return value;
  if (value is! String) {
    throw const SourceException('invalidData', 'Expected text');
  }
  return normalizeSourceAddress(
    value,
    allowPath: (setting['address'] as Map)['allowPath'] == true,
  );
}

void validateSettingDeclarations(
  Object? value, {
  bool allowMultiselect = false,
}) {
  final keys = <String>{};
  for (final item in sourceList(value, 'settings')) {
    final setting = sourceObject(item, 'setting');
    final key = sourceString(setting['key'], 'setting.key');
    if (key.length > 128) {
      throw const SourceException('invalidData', 'Setting key too long');
    }
    if (!keys.add(key)) {
      throw const SourceException('invalidData', 'Duplicate setting key');
    }
    sourceString(setting['label'], 'setting.label');
    if (!{
      if (allowMultiselect) 'multiselect',
      'dropdown',
      'button',
      'textfield',
      'switch',
      'text',
    }.contains(setting['type'])) {
      throw const SourceException('invalidData', 'Unknown setting type');
    }
    for (final flag in ['secret', 'enabled']) {
      if (setting[flag] != null && setting[flag] is! bool) {
        throw SourceException('invalidData', '$flag must be boolean');
      }
    }
    if (setting['secret'] == true && setting['type'] != 'textfield') {
      throw const SourceException(
        'invalidData',
        'Only textfield can be secret',
      );
    }
    if (setting.containsKey('address')) {
      final address = sourceObject(setting['address'], 'setting.address');
      if (setting['type'] != 'textfield' ||
          setting['secret'] == true ||
          address.keys.any((key) => key != 'allowPath') ||
          (address.containsKey('allowPath') && address['allowPath'] is! bool)) {
        throw const SourceException(
          'invalidData',
          'Invalid server address declaration',
        );
      }
      final initial = setting['default'];
      if (initial != null && initial != '') {
        normalizeSourceSetting(setting, initial);
      }
    }
    final role = setting['role'];
    if (role != null &&
        (setting['type'] != 'button' || !{'login', 'logout'}.contains(role))) {
      throw const SourceException('invalidData', 'Invalid action role');
    }
    if (setting.containsKey('loggedIn') &&
        (role != 'login' || setting['loggedIn'] is! bool)) {
      throw const SourceException('invalidData', 'Invalid login state');
    }
    if (role == 'login' && setting['loggedIn'] is! bool) {
      throw const SourceException('invalidData', 'Login must declare loggedIn');
    }
    if (setting.containsKey('registerUrl')) {
      if (role != 'login') {
        throw const SourceException(
          'invalidData',
          'Only login can declare registerUrl',
        );
      }
      validateSourceUrl(setting['registerUrl']);
    }
    if (setting.containsKey('form') && role != 'login') {
      throw const SourceException(
        'invalidData',
        'Only login can declare a form',
      );
    }
    if (setting.containsKey('actionLabel')) {
      if (setting['type'] != 'button' || role != null) {
        throw const SourceException('invalidData', 'Invalid actionLabel');
      }
      sourceString(setting['actionLabel'], 'setting.actionLabel');
    }
    if (setting.containsKey('icon') &&
        (setting['type'] != 'button' ||
            !{
              'refresh',
              'check',
              'login',
              'logout',
              'play',
            }.contains(setting['icon']))) {
      throw const SourceException('invalidData', 'Invalid action icon');
    }
    if (setting['type'] == 'dropdown' || setting['type'] == 'multiselect') {
      final values = <String>{};
      for (final option in sourceList(setting['options'], 'options')) {
        final data = sourceObject(option, 'option');
        final id = sourceString(data['value'], 'option.value');
        if (!values.add(id)) {
          throw const SourceException('invalidData', 'Duplicate option value');
        }
        sourceString(data['label'], 'option.label');
      }
      final defaultValue = setting['default'];
      final validDefault = setting['type'] == 'multiselect'
          ? defaultValue is List &&
                defaultValue.every((v) => v is String && values.contains(v)) &&
                defaultValue.toSet().length == defaultValue.length
          : defaultValue is String && values.contains(defaultValue);
      if (values.isEmpty || (setting.containsKey('default') && !validDefault)) {
        throw const SourceException(
          'invalidData',
          'Invalid dropdown default or empty options',
        );
      }
    }
    if (setting['default'] != null) {
      if ((setting['type'] == 'textfield' && setting['default'] is! String) ||
          (setting['type'] == 'switch' && setting['default'] is! bool)) {
        throw const SourceException('invalidData', 'Invalid setting default');
      }
    }
  }
  final settings = (value as List).cast<Map>();
  final logins = settings.where((item) => item['role'] == 'login').toList();
  if (logins.length > 1 ||
      (settings.any((item) => item['role'] == 'logout') && logins.isEmpty)) {
    throw const SourceException('invalidData', 'Invalid account actions');
  }
  for (final login in logins) {
    final form = sourceList(login['form'] ?? [], 'login.form');
    final used = <String>{};
    for (final raw in form) {
      final key = sourceString(raw, 'login.form key');
      final matches = settings.where((item) => item['key'] == key);
      if (!used.add(key) ||
          matches.isEmpty ||
          matches.single['role'] != null ||
          !{'textfield', 'button', 'text'}.contains(matches.single['type'])) {
        throw const SourceException('invalidData', 'Invalid login form item');
      }
    }
  }
}

void validateNonnegative(Object? value, String label) {
  if (value is! int || value < 0) {
    throw SourceException(
      'invalidData',
      '$label must be a nonnegative integer',
    );
  }
}

void validateComicMetadata(Map data) {
  if (data['detailSubtitle'] != null) {
    sourceString(data['detailSubtitle'], 'detailSubtitle');
  }
  if (data['likesCount'] != null) {
    validateNonnegative(data['likesCount'], 'likesCount');
  }
  for (final key in ['isLiked', 'canUnlike']) {
    if (data[key] != null && data[key] is! bool) {
      throw SourceException('invalidData', '$key must be a boolean');
    }
  }
  if (data['commentCount'] != null) {
    validateNonnegative(data['commentCount'], 'commentCount');
  }
  if (data['observed'] != null && data['observed'] is! bool) {
    throw const SourceException('invalidData', 'observed must be a boolean');
  }
  if (data['readingMode'] != null &&
      !{'gallery', 'chapters'}.contains(data['readingMode'])) {
    throw const SourceException('invalidData', 'Invalid comic readingMode');
  }
}

void validateComicRating(Map rating) {
  final value = rating['value'];
  final max = rating['max'];
  if (value is! num ||
      max is! num ||
      !value.isFinite ||
      !max.isFinite ||
      max <= 0 ||
      value < 0 ||
      value > max) {
    throw const SourceException('invalidData', 'Invalid rating range');
  }
  if (rating.containsKey('count')) {
    validateNonnegative(rating['count'], 'rating.count');
  }
}

/// Validates opaque source-owned JSON without interpreting target keys.
void validateSourceJson(Object? value) {
  if (value == null ||
      value is String ||
      value is bool ||
      (value is num && value.isFinite)) {
    return;
  }
  if (value is List) {
    for (final item in value) {
      validateSourceJson(item);
    }
    return;
  }
  if (value is Map && value.keys.every((key) => key is String)) {
    for (final item in value.values) {
      validateSourceJson(item);
    }
    return;
  }
  throw const SourceException('invalidData', 'Expected finite JSON value');
}

List<Object?> sourceList(Object? value, String label) {
  if (value is! List) {
    throw SourceException('invalidData', '$label must be an array');
  }
  return value;
}

void validatePositive(Object? value, String label) {
  if (value is! int || value <= 0) {
    throw SourceException('invalidData', '$label must be positive');
  }
}

void validateSourceUrl(Object? value) {
  final uri = Uri.tryParse(sourceString(value, 'url'));
  if (uri == null ||
      !{'http', 'https'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    throw const SourceException(
      'invalidData',
      'Expected an HTTP(S) URL without credentials',
    );
  }
}

void validateSourceFilters(Object? value) {
  validateSettingDeclarations(value, allowMultiselect: true);
  if ((value as List).any(
    (item) => !{'dropdown', 'multiselect'}.contains((item as Map)['type']),
  )) {
    throw const SourceException(
      'invalidData',
      'Filters must be dropdown or multiselect',
    );
  }
}

/// Dates must carry a timezone. No locale-dependent server date strings.
void validateSourceDate(Object? value) {
  if (value is! String ||
      !RegExp(r'^\d{4}-\d{2}-\d{2}T.*(?:Z|[+-]\d{2}:\d{2})$').hasMatch(value) ||
      DateTime.tryParse(value) == null) {
    throw const SourceException(
      'invalidData',
      'Expected ISO date-time with timezone',
    );
  }
}
