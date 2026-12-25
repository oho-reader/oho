import 'package:oho/data/services/sources/contract/manifest.dart';
import 'package:oho/domain/source.dart';

class SourceData {
  const SourceData({
    required this.id,
    required this.manifestJson,
    required this.scriptName,
    required this.enabled,
    this.sortOrder = 0,
    this.repositoryUrl,
  });
  final String id;
  final String manifestJson;
  final String scriptName;
  final bool enabled;
  final int sortOrder;
  final String? repositoryUrl;
  SourceData copyWith({
    bool? enabled,
    int? sortOrder,
    String? repositoryUrl,
    bool clearRepositoryUrl = false,
  }) => SourceData(
    id: id,
    manifestJson: manifestJson,
    scriptName: scriptName,
    enabled: enabled ?? this.enabled,
    sortOrder: sortOrder ?? this.sortOrder,
    repositoryUrl: clearRepositoryUrl
        ? null
        : (repositoryUrl ?? this.repositoryUrl),
  );
  SourceManifest get manifest =>
      parseSourceManifest('/* @oho-source\n$manifestJson\n*/');
}
