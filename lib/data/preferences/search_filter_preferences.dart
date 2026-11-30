import 'package:oho/data/preferences/preference_notifier.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/search.dart';
import 'package:oho/domain/source_display.dart';

/// Application-wide search presentation preferences, independent of sources.
class SearchFilterPreferences
    extends PreferenceNotifier<List<SearchFilterRule>> {
  SearchFilterPreferences({PreferencesStore? store})
    : super(
        store: store ?? PreferencesStore(),
        keys: const {PrefKeys.searchSettings},
        initialState: const <SearchFilterRule>[],
        kind: 'search_filters',
        saveErrorMessage: '未能保存搜索设置，重启后可能丢失',
      );

  static const storageKey = 'search.settings';

  List<SearchFilterRule> get rules => state;

  bool hides(ComicSummary comic, {SourceDisplay? display}) =>
      state.any((rule) => rule.matches(comic, display: display));

  static Future<SearchFilterPreferences> load([PreferencesStore? store]) =>
      PreferenceNotifier.init(SearchFilterPreferences(store: store));

  Future<void> add(SearchFilterRule rule) =>
      mutate((s) => List<SearchFilterRule>.unmodifiable([...s, rule]));

  Future<void> update(int index, SearchFilterRule rule) => mutate((s) {
    final next = List<SearchFilterRule>.of(s);
    next[index] = rule;
    return List<SearchFilterRule>.unmodifiable(next);
  });

  Future<void> reorder(int oldIndex, int newIndex) => mutate((s) {
    final next = List<SearchFilterRule>.of(s);
    next.insert(newIndex, next.removeAt(oldIndex));
    return List<SearchFilterRule>.unmodifiable(next);
  });

  Future<void> remove(int index) => mutate((s) {
    final next = List<SearchFilterRule>.of(s)..removeAt(index);
    return List<SearchFilterRule>.unmodifiable(next);
  });

  @override
  Future<List<SearchFilterRule>> decode(PreferenceReader reader) async {
    final data = await reader.getJsonMap(PrefKeys.searchSettings);
    if (data == null || data['rules'] is! List) return const [];
    return List<SearchFilterRule>.unmodifiable([
      for (final value in data['rules'] as List)
        ?SearchFilterRule.fromJson(value),
    ]);
  }

  @override
  Future<void> encode(PreferenceWriter writer, List<SearchFilterRule> value) =>
      writer.setJsonMap(PrefKeys.searchSettings, {
        'rules': [for (final rule in value) rule.toJson()],
      });
}
