import 'package:oho/data/preferences/preference_notifier.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/stores/preferences_store.dart';
import 'package:oho/domain/settings.dart';

typedef HomePreferencesState = ({
  List<HomeCard> order,
  Set<HomeCard> hidden,
  Set<HomeCard> withoutThumbnails,
});

class HomePreferences extends PreferenceNotifier<HomePreferencesState> {
  HomePreferences({PreferencesStore? store, super.log})
    : super(
        store: store ?? PreferencesStore(),
        keys: const {PrefKeys.homeSettings},
        initialState: (
          order: List<HomeCard>.unmodifiable(HomeCard.values),
          hidden: const <HomeCard>{},
          withoutThumbnails: const <HomeCard>{},
        ),
        kind: 'home',
        loadErrorMessage: '读取首页设置失败，已使用默认设置',
        saveErrorMessage: '未能保存首页设置，重启后可能丢失',
      );

  static const storageKey = 'home.settings';

  List<HomeCard> get order => state.order;
  bool isVisible(HomeCard card) => !state.hidden.contains(card);
  bool showsThumbnails(HomeCard card) =>
      !state.withoutThumbnails.contains(card);

  static Future<HomePreferences> load({PreferencesStore? store, AppLog? log}) =>
      PreferenceNotifier.init(HomePreferences(store: store, log: log));

  Future<void> reorder(int oldIndex, int newIndex) => mutate((s) {
    final next = List<HomeCard>.of(s.order);
    final card = next.removeAt(oldIndex);
    next.insert(newIndex, card);
    return (
      order: List<HomeCard>.unmodifiable(next),
      hidden: s.hidden,
      withoutThumbnails: s.withoutThumbnails,
    );
  });

  Future<void> setVisible(HomeCard card, bool value) => mutate((s) {
    final next = Set<HomeCard>.of(s.hidden);
    value ? next.remove(card) : next.add(card);
    return (
      order: s.order,
      hidden: Set<HomeCard>.unmodifiable(next),
      withoutThumbnails: s.withoutThumbnails,
    );
  });

  Future<void> setThumbnails(HomeCard card, bool value) => mutate((s) {
    final next = Set<HomeCard>.of(s.withoutThumbnails);
    value ? next.remove(card) : next.add(card);
    return (
      order: s.order,
      hidden: s.hidden,
      withoutThumbnails: Set<HomeCard>.unmodifiable(next),
    );
  });

  @override
  Future<HomePreferencesState> decode(PreferenceReader reader) async {
    final json = await reader.getJsonMap(PrefKeys.homeSettings);
    if (json == null) {
      return (
        order: List<HomeCard>.unmodifiable(HomeCard.values),
        hidden: const <HomeCard>{},
        withoutThumbnails: const <HomeCard>{},
      );
    }
    Set<HomeCard> cards(dynamic names) => names is List
        ? HomeCard.values.where((card) => names.contains(card.name)).toSet()
        : const <HomeCard>{};
    final rawOrder = json['order'];
    final order = rawOrder is List
        ? <HomeCard>{
            for (final name in rawOrder)
              ...HomeCard.values.where((card) => card.name == name),
            ...HomeCard.values,
          }.toList()
        : HomeCard.values.toList();
    return (
      order: List<HomeCard>.unmodifiable(order),
      hidden: Set<HomeCard>.unmodifiable(cards(json['hidden'])),
      withoutThumbnails: Set<HomeCard>.unmodifiable(
        cards(json['withoutThumbnails']),
      ),
    );
  }

  @override
  Future<void> encode(PreferenceWriter writer, HomePreferencesState value) =>
      writer.setJsonMap(PrefKeys.homeSettings, {
        'order': value.order.map((card) => card.name).toList(),
        'hidden': value.hidden.map((card) => card.name).toList(),
        'withoutThumbnails': value.withoutThumbnails
            .map((card) => card.name)
            .toList(),
      });
}
