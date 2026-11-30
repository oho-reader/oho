import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/following/following_page.dart';
import 'package:oho/ui/categories/categories_page.dart';
import 'package:oho/ui/backup/backup_page.dart';
import 'package:oho/ui/settings/appearance_settings_page.dart';
import 'package:oho/ui/settings/browsing_settings_page.dart';
import 'package:oho/ui/settings/download_settings_page.dart';
import 'package:oho/ui/explore/explore_page.dart';
import 'package:oho/ui/favorites/favorites_page.dart';
import 'package:oho/ui/history/history_page.dart';
import 'package:oho/ui/home/home_page.dart';
import 'package:oho/ui/image_favorites/image_favorites_page.dart';
import 'package:oho/ui/local/local_page.dart';
import 'package:oho/ui/read_later/read_later_page.dart';
import 'package:oho/ui/settings/reader_settings_page.dart';
import 'package:oho/ui/settings/about_page.dart';
import 'package:oho/ui/settings/security_diagnostics_page.dart';
import 'package:oho/ui/settings/settings_page.dart';
import 'package:oho/ui/navigation.dart';
import 'package:oho/ui/sources/sources_page.dart';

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
    onOpenAppearanceSettings: () => _openPage(const AppearanceSettingsPage()),
    onOpenBrowsingSettings: () => _openPage(const BrowsingSettingsPage()),
    onOpenReaderSettings: () => _openPage(const ReaderSettingsPage()),
    onOpenDownloadSettings: () => _openPage(const DownloadSettingsPage()),
    onOpenSources: () => _openPage(const SourcesPage()),
    onOpenBackup: () => _openPage(const BackupPage()),
    onOpenSecurityDiagnostics: () => _openPage(const SecurityDiagnosticsPage()),
    onOpenAbout: () => _openPage(const AboutPage()),
  );

  void _openHomeDestination(HomeDestination destination) {
    final page = switch (destination) {
      HomeDestination.imageFavorites => const ImageFavoritesPage(),
      HomeDestination.following => const FollowingPage(),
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
        height: 56,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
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
