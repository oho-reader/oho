import 'dart:convert';

/// Stable comic identity, independent of any list or reading entry point.
class ComicIdentity {
  const ComicIdentity(this.source, this.id);
  const ComicIdentity.local(String id) : this('local', id);

  final String source;
  final String id;

  String get key => jsonEncode([source, id]);
}
