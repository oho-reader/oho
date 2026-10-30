import 'package:oho/database/repositories/source_secrets.dart';

class MemorySourceSecrets implements SourceSecrets {
  final values = <String, String>{};
  String _key(String id, String key) => '$id/$key';
  @override
  Future<String?> read(String sourceId, String key) async =>
      values[_key(sourceId, key)];
  @override
  Future<void> write(String sourceId, String key, String? value) async {
    final id = _key(sourceId, key);
    if (value == null) {
      values.remove(id);
    } else {
      values[id] = value;
    }
  }

  @override
  Future<void> removeSource(String sourceId) async =>
      values.removeWhere((key, _) => key.startsWith('$sourceId/'));
}
