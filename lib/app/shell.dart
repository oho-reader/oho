import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/categories/page.dart';
import 'package:oho/ui/settings/categories.dart';
import 'package:oho/ui/settings/comic_cards.dart';
import 'package:oho/ui/settings/downloads.dart';
import 'package:oho/ui/explore/page.dart';
import 'package:oho/ui/settings/explore.dart';
import 'package:oho/ui/favorites/page.dart';
import 'package:oho/ui/history_page.dart';
import 'package:oho/ui/home_page.dart';
import 'package:oho/ui/settings/home.dart';
import 'package:oho/ui/local/page.dart';
import 'package:oho/ui/read_later_page.dart';
import 'package:oho/ui/settings/reader.dart';
import 'package:oho/ui/settings/search.dart';
import 'package:oho/ui/settings/about.dart';
import 'package:oho/ui/settings/app.dart';
import 'package:oho/ui/settings/page.dart';
import 'package:oho/ui/navigation.dart';
import 'package:oho/ui/sources/page.dart';
import 'package:oho/ui/settings/theme.dart';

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
    onOpenComicCardSettings: () => _openPage(const ComicCardSettingsPage()),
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
