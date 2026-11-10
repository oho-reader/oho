import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/ui/backup/page.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({
    super.key,
    required this.onOpenAppearanceSettings,
    required this.onOpenBrowsingSettings,
    required this.onOpenReaderSettings,
    required this.onOpenDownloadSettings,
    required this.onOpenSources,
    required this.onOpenAbout,
  });

  final VoidCallback onOpenAppearanceSettings;
  final VoidCallback onOpenBrowsingSettings;
  final VoidCallback onOpenReaderSettings;
  final VoidCallback onOpenDownloadSettings;
  final VoidCallback onOpenSources;
  final VoidCallback onOpenAbout;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('设置')),
    body: ListView(
      children: [
        ListTile(
          leading: const Icon(Icons.palette_outlined),
          title: const Text('外观与布局'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpenAppearanceSettings,
        ),
        ListTile(
          leading: const Icon(Icons.explore_outlined),
          title: const Text('内容与浏览'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpenBrowsingSettings,
        ),
        ListTile(
          leading: const Icon(Icons.chrome_reader_mode_outlined),
          title: const Text('阅读器'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpenReaderSettings,
        ),
        ListTile(
          leading: const Icon(Icons.download_outlined),
          title: const Text('下载'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpenDownloadSettings,
        ),
        ListTile(
          leading: const Icon(Icons.extension_outlined),
          title: const Text('漫画源'),
          trailing: const Icon(Icons.chevron_right),
          onTap: onOpenSources,
        ),
        ListTile(
          leading: const Icon(Icons.backup_outlined),
          title: const Text('备份与恢复'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(
            context,
          ).push<void>(MaterialPageRoute(builder: (_) => const BackupPage())),
        ),
        if (ref.watch(appLockProvider) case final lock?)
          ListenableBuilder(
            listenable: lock,
            builder: (context, _) => Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.lock_outline),
                  title: const Text('应用锁'),
                  subtitle: const Text('打开应用时验证身份，并隐藏后台预览'),
                  value: lock.enabled,
                  onChanged: lock.busy ? null : lock.setEnabled,
                ),
                if (lock.errorMessage case final message?)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(
                      message,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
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
