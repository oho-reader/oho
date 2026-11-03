import 'package:material_ui/material_ui.dart';

import '../ui/category/category_page.dart';
import '../ui/category/category_settings_page.dart';
import '../ui/explore/explore_page.dart';
import '../ui/explore/explore_settings_page.dart';
import '../ui/home/home_page.dart';
import '../ui/home/home_settings_page.dart';
import '../ui/shared/main_page_actions.dart';
import '../ui/search/search_settings_page.dart';
import '../ui/downloads/download_settings_page.dart';
import '../ui/favorites/favorites_page.dart';
import '../ui/history/history_page.dart';
import '../ui/read_later/read_later_page.dart';
import '../ui/local/local_page.dart';
import '../ui/settings/settings_page.dart';
import '../ui/settings/about_page.dart';
import '../ui/settings/app_settings_page.dart';
import '../ui/reader/reader_settings_page.dart';
import '../ui/sources/sources_page.dart';
import '../ui/theme/theme_settings_page.dart';

// Stable identities; display order is determined by the shell's tab list.
enum AppTab {
  home('首页', Icons.home_outlined),
  favorites('收藏', Icons.bookmark_border),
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
  final _visited = <AppTab>{AppTab.home};
  final _pageStorage = PageStorageBucket();

  void _openPage(Widget page) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PageStorage(bucket: _pageStorage, child: page),
      ),
    );
  }

  void _openSettings() => _openPage(_settingsPage());

  Widget _settingsPage() => SettingsPage(
    onOpenAppSettings: () => _openPage(const AppSettingsPage()),
    onOpenAbout: () => _openPage(const AboutPage()),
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
              actions: [MainPageActions(onOpenSettings: _openSettings)],
            )
          : null,
      body: IndexedStack(
        index: _tabs.indexOf(_selectedTab),
        children: [
          for (final tab in _tabs)
            TickerMode(
              enabled: tab == _selectedTab,
              child: !_visited.contains(tab)
                  ? const SizedBox.shrink()
                  : switch (tab) {
                      AppTab.home => HomePage(onOpen: _openHomeDestination),
                      AppTab.favorites => FavoritesPage(
                        onOpenSettings: _openSettings,
                      ),
                      AppTab.explore => ExplorePage(
                        onOpenSettings: _openSettings,
                      ),
                      AppTab.category => CategoryPage(
                        onOpenSettings: _openSettings,
                      ),
                    },
            ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tabs.indexOf(_selectedTab),
        onDestinationSelected: (index) => setState(() {
          _selectedTab = _tabs[index];
          _visited.add(_selectedTab);
        }),
        destinations: [
          for (final tab in _tabs)
            NavigationDestination(icon: Icon(tab.icon), label: tab.label),
        ],
      ),
    );
  }
}
