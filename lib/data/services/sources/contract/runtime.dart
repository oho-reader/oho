/// The only values crossing the plugin boundary are JSON and Uint8List.
typedef SourceHostCall = Future<Object?> Function(
  String method,
  Map<String, Object?> args,
);

/// Engine-specific handles never escape this seam.
abstract interface class SourceRuntime {
  Map<String, Object?> get description;
  Future<Object?> invoke(String method, Map<String, Object?> args);
  Future<void> close();
}

typedef SourceRuntimeFactory = Future<SourceRuntime> Function(
  String script,
  SourceHostCall host,
);
