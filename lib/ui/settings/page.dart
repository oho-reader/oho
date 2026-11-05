import 'package:material_ui/material_ui.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.onOpenSources,
    required this.onOpenReaderSettings,
    required this.onOpenExploreSettings,
    required this.onOpenCategorySettings,
    required this.onOpenDownloadSettings,
    required this.onOpenThemeSettings,
    required this.onOpenHomeSettings,
    required this.onOpenComicCardSettings,
    required this.onOpenSearchSettings,
    required this.onOpenAppSettings,
    required this.onOpenAbout,
  });

  final VoidCallback onOpenSources;
  final VoidCallback onOpenReaderSettings;
  final VoidCallback onOpenExploreSettings;
  final VoidCallback onOpenCategorySettings;
  final VoidCallback onOpenDownloadSettings;
  final VoidCallback onOpenThemeSettings;
  final VoidCallback onOpenHomeSettings;
  final VoidCallback onOpenComicCardSettings;
  final VoidCallback onOpenSearchSettings;
  final VoidCallback onOpenAppSettings;
  final VoidCallback onOpenAbout;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: const Text('应用'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenAppSettings,
          ),
          ListTile(
            leading: const Icon(Icons.home_outlined),
            title: const Text('首页'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenHomeSettings,
          ),
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('主题'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenThemeSettings,
          ),
          ListTile(
            leading: const Icon(Icons.style_outlined),
            title: const Text('漫画卡片'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenComicCardSettings,
          ),
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: const Text('下载'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenDownloadSettings,
          ),
          ListTile(
            leading: const Icon(Icons.explore_outlined),
            title: const Text('探索'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenExploreSettings,
          ),
          ListTile(
            leading: const Icon(Icons.category_outlined),
            title: const Text('分类'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenCategorySettings,
          ),
          ListTile(
            leading: const Icon(Icons.search),
            title: const Text('搜索'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenSearchSettings,
          ),
          ListTile(
            leading: const Icon(Icons.chrome_reader_mode_outlined),
            title: const Text('阅读器'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenReaderSettings,
          ),
          ListTile(
            leading: const Icon(Icons.extension_outlined),
            title: const Text('漫画源'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenSources,
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('关于'),
            trailing: const Icon(Icons.chevron_right),
            onTap: onOpenAbout,
          ),
        ],
      ),
    );
  }
}
