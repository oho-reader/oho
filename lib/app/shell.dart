import 'package:flutter/material.dart';

import '../ui/category/category_page.dart';
import '../ui/category/category_settings_page.dart';
import '../ui/explore/explore_page.dart';
import '../ui/explore/explore_settings_page.dart';
import '../ui/home/home_page.dart';
import '../ui/home/home_settings_page.dart';
import '../ui/search/search_page.dart';
import '../ui/search/search_settings_page.dart';
import '../ui/downloads/download_settings_page.dart';
import '../ui/favorites/favorites_page.dart';
import '../ui/history/history_page.dart';
import '../ui/read_later/read_later_page.dart';
import '../ui/local/local_page.dart';
import '../ui/settings/settings_page.dart';
import '../ui/reader/reader_settings_page.dart';
import '../ui/sources/sources_page.dart';
import '../ui/theme/theme_settings_page.dart';

// Stable identities; display order is determined by the shell's tab list.
enum AppTab {
  home('首页', Icons.home_outlined),
  favorites('收藏', Icons.favorite_outline),
  explore('探索', Icons.explore_outlined),
  category('分类', Icons.category_outlined);

  const AppTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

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

  void _openSettings() => _openPage(_settingsPage());

  Widget _settingsPage() => SettingsPage(
    onOpenSources: () => _openPage(const SourcesPage()),
    onOpenReaderSettings: () => _openPage(const ReaderSettingsPage()),
    onOpenExploreSettings: () => _openPage(const ExploreSettingsPage()),
    onOpenCategorySettings: () => _openPage(const CategorySettingsPage()),
    onOpenDownloadSettings: () => _openPage(const DownloadSettingsPage()),
    onOpenThemeSettings: () => _openPage(const ThemeSettingsPage()),
    onOpenHomeSettings: () => _openPage(const HomeSettingsPage()),
    onOpenSearchSettings: () => _openPage(const SearchSettingsPage()),
  );

  void _openHomeDestination(HomeDestination destination) {
    final page = switch (destination) {
      HomeDestination.search => const SearchPage(),
      HomeDestination.history => const HistoryPage(),
      HomeDestination.readLater => const ReadLaterPage(),
      HomeDestination.localComics => const LocalComicsPage(),
    };
    _openPage(page);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _selectedTab == AppTab.home
          ? AppBar(
              title: Text(_selectedTab.label),
              actions: [
                IconButton(
                  tooltip: '设置',
                  onPressed: _openSettings,
                  icon: const Icon(Icons.settings_outlined),
                ),
              ],
            )
          : null,
      body: switch (_selectedTab) {
        AppTab.home => HomePage(onOpen: _openHomeDestination),
        AppTab.favorites => const FavoritesPage(),
        AppTab.explore => ExplorePage(onOpenSettings: _openSettings),
        AppTab.category => CategoryPage(onOpenSettings: _openSettings),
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
