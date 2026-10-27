import 'package:flutter/material.dart';

import '../ui/pages/category.dart';
import '../ui/pages/explore.dart';
import '../ui/pages/home.dart';
import '../ui/pages/search.dart';
import '../ui/pages/downloads.dart';
import '../library/history.dart';
import '../library/favorites.dart';
import '../ui/pages/favorites.dart';
import '../ui/pages/history.dart';
import '../ui/pages/read_later.dart';
import '../ui/pages/local.dart';
import '../local/catalog.dart';
import '../ui/pages/settings/settings.dart';
import '../preferences/reader.dart';
import '../ui/pages/settings/reader.dart';
import '../ui/pages/sources.dart';

// Stable identities; display order is determined by the shell's tab list.
enum AppTab {
  home('Home', Icons.home_outlined),
  favorites('Favorites', Icons.favorite_outline),
  explore('Explore', Icons.explore_outlined),
  category('Category', Icons.category_outlined);

  const AppTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.preferences,
    this.localComics,
    this.history,
    this.favorites,
  });

  final ReaderPreferences preferences;
  final LocalCatalog? localComics;
  final History? history;
  final Favorites? favorites;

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
