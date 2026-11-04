import 'package:oho/domain/source_constraints.dart';

/// Validated settings returned by a runtime, without persistence or publication.
List<Map<String, Object?>> parseSourceSettings(Object? value) {
  validateSettingDeclarations(value);
  return [
    for (final item in value as List)
      Map<String, Object?>.unmodifiable(sourceObject(item, 'setting')),
  ];
}
