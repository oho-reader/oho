import 'dart:convert';

import '../history/history.dart';

enum FavoriteReadState {
  completed('读完'),
  unfinished('未读完'),
  unread('没读');

  const FavoriteReadState(this.label);
  final String label;
}

enum FavoriteSort {
  custom('自定义'),
  titleAscending('名称升序'),
  titleDescending('名称降序'),
  newest('最新优先'),
  oldest('最早优先'),
  author('作者');

  const FavoriteSort(this.label);
  final String label;
}

class FavoriteViewSettings {
  const FavoriteViewSettings({
    this.states = const {...FavoriteReadState.values},
    this.sort = FavoriteSort.custom,
    this.remoteSort,
  });
  final Set<FavoriteReadState> states;
  final FavoriteSort sort;
  final String? remoteSort;

  bool includes(HistoryEntry? history) => states.contains(
    history == null
        ? FavoriteReadState.unread
        : history.completed
        ? FavoriteReadState.completed
        : FavoriteReadState.unfinished,
  );

  FavoriteViewSettings copyWith({
    Set<FavoriteReadState>? states,
    FavoriteSort? sort,
    String? remoteSort,
  }) => FavoriteViewSettings(
    states: states ?? this.states,
    sort: sort ?? this.sort,
    remoteSort: remoteSort ?? this.remoteSort,
  );

  String encode() => jsonEncode({
    'states': states.map((s) => s.name).toList(),
    'sort': sort.name,
    'remoteSort': remoteSort,
  });
  factory FavoriteViewSettings.decode(String? value) {
    if (value == null) return const FavoriteViewSettings();
    final data = jsonDecode(value) as Map;
    return FavoriteViewSettings(
      states: data['states'] == null
          ? {...FavoriteReadState.values}
          : {
              for (final name in data['states'] as List)
                ...FavoriteReadState.values.where((s) => s.name == name),
            },
      sort:
          FavoriteSort.values
              .where((s) => s.name == data['sort'])
              .firstOrNull ??
          FavoriteSort.custom,
      remoteSort: data['remoteSort'] as String?,
    );
  }
}
