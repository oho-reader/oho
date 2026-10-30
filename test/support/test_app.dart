import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/models/favorites/favorites.dart';
import 'package:oho/models/history/history.dart';
import 'package:oho/services/comics/comics.dart';
import 'package:oho/models/reader/reader.dart';

Widget testApp({
  required ReaderSettingsModel readerSettings,
  required Widget home,
  LocalComicsService? localComics,
  Favorites? favorites,
  History? history,
}) => ProviderScope(
  overrides: [
    readerSettingsModelProvider.overrideWithValue(readerSettings),
    localCatalogProvider.overrideWithValue(localComics),
    favoritesProvider.overrideWithValue(favorites),
    historyProvider.overrideWithValue(history ?? localComics?.history),
  ],
  child: MaterialApp(home: home),
);
