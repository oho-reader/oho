import 'package:oho/data/preferences/preference_notifier.dart';
import 'package:oho/data/stores/preferences_store.dart';

/// Device-wide keywords used only for comment body presentation.
class CommentFilterPreferences extends PreferenceNotifier<List<String>> {
  CommentFilterPreferences({PreferencesStore? store})
    : super(
        store: store ?? PreferencesStore(),
        keys: const {PrefKeys.commentKeywords},
        initialState: const <String>[],
        kind: 'comments',
        saveErrorMessage: '未能保存评论过滤设置，重启后可能丢失',
      );

  static const storageKey = 'comments.keywords';

  List<String> get keywords => state;

  bool hides(String content) {
    final text = content.toLowerCase();
    return state.any((keyword) => text.contains(keyword.toLowerCase()));
  }

  static Future<CommentFilterPreferences> load([PreferencesStore? store]) =>
      PreferenceNotifier.init(CommentFilterPreferences(store: store));

  static List<String> _normalize(Iterable<String> raw) {
    final list = <String>[];
    for (final value in raw) {
      final keyword = value.trim();
      if (keyword.isEmpty ||
          list.any((item) => item.toLowerCase() == keyword.toLowerCase())) {
        continue;
      }
      list.add(keyword);
    }
    return List<String>.unmodifiable(list);
  }

  Future<void> add(String value) {
    final keyword = value.trim();
    if (keyword.isEmpty ||
        state.any((item) => item.toLowerCase() == keyword.toLowerCase())) {
      return saved;
    }
    return mutate((s) => List<String>.unmodifiable([...s, keyword]));
  }

  Future<void> reorder(int oldIndex, int newIndex) => mutate((s) {
    final next = List<String>.of(s);
    next.insert(newIndex, next.removeAt(oldIndex));
    return List<String>.unmodifiable(next);
  });

  Future<void> remove(int index) => mutate((s) {
    final next = List<String>.of(s)..removeAt(index);
    return List<String>.unmodifiable(next);
  });

  @override
  Future<List<String>> decode(PreferenceReader reader) async =>
      _normalize(await reader.get(PrefKeys.commentKeywords) ?? const []);

  @override
  Future<void> encode(PreferenceWriter writer, List<String> value) =>
      writer.set(PrefKeys.commentKeywords, value);
}
