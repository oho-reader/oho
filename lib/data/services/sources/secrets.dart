import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class SourceSecrets {
  Future<String?> read(String sourceId, String key);
  Future<void> write(String sourceId, String key, String? value);
  Future<void> removeSource(String sourceId);
}

abstract interface class PortableSourceSecrets {
  Future<Map<String, String>> exportSource(String sourceId);
}

class SecureSourceSecrets implements SourceSecrets, PortableSourceSecrets {
  SecureSourceSecrets({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _storage;
  String _prefix(String id) => 'oho.source.$id/';
  @override
  Future<String?> read(String sourceId, String key) =>
      _storage.read(key: '${_prefix(sourceId)}$key');
  @override
  Future<void> write(String sourceId, String key, String? value) =>
      value == null
      ? _storage.delete(key: '${_prefix(sourceId)}$key')
      : _storage.write(key: '${_prefix(sourceId)}$key', value: value);
  @override
  Future<Map<String, String>> exportSource(String sourceId) async {
    final prefix = _prefix(sourceId);
    return {
      for (final entry in (await _storage.readAll()).entries)
        if (entry.key.startsWith(prefix))
          entry.key.substring(prefix.length): entry.value,
    };
  }

  @override
  Future<void> removeSource(String sourceId) async {
    for (final key in (await _storage.readAll()).keys.where(
      (key) => key.startsWith(_prefix(sourceId)),
    )) {
      await _storage.delete(key: key);
    }
  }
}
