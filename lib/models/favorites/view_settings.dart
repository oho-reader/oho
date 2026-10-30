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
  added('收藏时间'),
  title('标题'),
  lastRead('最近阅读'),
  custom('自定义');

  const FavoriteSort(this.label);
  final String label;
}

class FavoriteViewSettings {
  const FavoriteViewSettings({
    this.grid = false,
    this.states = const {...FavoriteReadState.values},
    this.sort = FavoriteSort.added,
    this.ascending = false,
    this.remoteSort,
  });
  final bool grid;
  final Set<FavoriteReadState> states;
  final FavoriteSort sort;
  final bool ascending;
  final String? remoteSort;

  bool includes(HistoryEntry? history) => states.contains(
    history == null
        ? FavoriteReadState.unread
        : history.completed
        ? FavoriteReadState.completed
        : FavoriteReadState.unfinished,
  );

  FavoriteViewSettings copyWith({
    bool? grid,
    Set<FavoriteReadState>? states,
    FavoriteSort? sort,
    bool? ascending,
    String? remoteSort,
  }) => FavoriteViewSettings(
    grid: grid ?? this.grid,
    states: states ?? this.states,
    sort: sort ?? this.sort,
    ascending: ascending ?? this.ascending,
    remoteSort: remoteSort ?? this.remoteSort,
  );

  String encode() => jsonEncode({
    'grid': grid,
    'states': states.map((s) => s.name).toList(),
    'sort': sort.name,
    'ascending': ascending,
    'remoteSort': remoteSort,
  });
  factory FavoriteViewSettings.decode(String? value) {
    if (value == null) return const FavoriteViewSettings();
    final data = jsonDecode(value) as Map;
    return FavoriteViewSettings(
      grid: data['grid'] == true,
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
          FavoriteSort.added,
      ascending: data['ascending'] == true,
      remoteSort: data['remoteSort'] as String?,
    );
  }
}
