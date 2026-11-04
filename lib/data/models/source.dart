import 'package:oho/data/services/sources/contract/manifest.dart';
import 'package:oho/domain/source.dart';

class SourceData {
  const SourceData({
    required this.id,
    required this.manifestJson,
    required this.scriptName,
    required this.enabled,
    this.sortOrder = 0,
  });
  final String id;
  final String manifestJson;
  final String scriptName;
  final bool enabled;
  final int sortOrder;
  SourceData copyWith({bool? enabled, int? sortOrder}) => SourceData(
    id: id,
    manifestJson: manifestJson,
    scriptName: scriptName,
    enabled: enabled ?? this.enabled,
    sortOrder: sortOrder ?? this.sortOrder,
  );
  SourceManifest get manifest =>
      parseSourceManifest('/* @oho-source\n$manifestJson\n*/');
}
