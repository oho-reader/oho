import 'package:flutter/material.dart';

import '../discover/pages/category_page.dart';
import '../discover/pages/explore_page.dart';
import '../discover/pages/home_page.dart';
import '../discover/pages/search_page.dart';
import '../downloads/pages/downloads_page.dart';
import '../library/history/store.dart';
import '../library/favorites/store.dart';
import '../library/pages/favorites_page.dart';
import '../library/pages/history_page.dart';
import '../library/pages/read_later_page.dart';
import '../local/pages/local_comics_page.dart';
import '../local/storage/store.dart';
import '../preferences/pages/preferences_page.dart';
import '../preferences/reader/preferences.dart';
import '../preferences/reader/settings_page.dart';
import '../sources/pages/sources_page.dart';
import 'app_tab.dart';

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.preferences,
    this.localComics,
    this.history,
    this.favorites,
  });

  final ReaderPreferences preferences;
  final LocalComicStore? localComics;
  final HistoryStore? history;
  final FavoritesStore? favorites;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const _tabs = [
    AppTab.home,
    AppTab.favorites,
    AppTab.explore,
    AppTab.category,
  ];
  AppTab _selectedTab = AppTab.home;

  void _openPage(Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  void _openHomeDestination(HomeDestination destination) {
    final page = switch (destination) {
      HomeDestination.search => const SearchPage(),
      HomeDestination.history => HistoryPage(
        preferences: widget.preferences,
        history: widget.history ?? widget.localComics?.history,
        localComics: widget.localComics,
        favorites: widget.favorites,
      ),
      HomeDestination.readLater => const ReadLaterPage(),
      HomeDestination.downloads => const DownloadsPage(),
      HomeDestination.localComics => LocalComicsPage(
        preferences: widget.preferences,
        store: widget.localComics,
        favorites: widget.favorites,
      ),
      HomeDestination.preferences => PreferencesPage(
        onOpenSources: () => _openPage(const SourcesPage()),
        onOpenReaderSettings: () =>
            _openPage(ReaderSettingsPage(preferences: widget.preferences)),
      ),
    };
    _openPage(page);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _selectedTab == AppTab.favorites
          ? null
          : AppBar(title: Text(_selectedTab.label)),
      body: switch (_selectedTab) {
        AppTab.home => HomePage(onOpen: _openHomeDestination),
        AppTab.favorites => FavoritesPage(
          preferences: widget.preferences,
          store: widget.favorites,
          history: widget.history ?? widget.localComics?.history,
          localComics: widget.localComics,
        ),
        AppTab.explore => const ExplorePage(),
        AppTab.category => const CategoryPage(),
      },
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabs.indexOf(_selectedTab),
        onDestinationSelected: (index) =>
            setState(() => _selectedTab = _tabs[index]),
        destinations: [
          for (final tab in _tabs)
            NavigationDestination(icon: Icon(tab.icon), label: tab.label),
        ],
      ),
    );
  }
}
