import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/ui/backup/backup_page.dart';
import 'package:oho/ui/settings/diagnostics_page.dart';

class ApplicationSettingsPage extends ConsumerWidget {
  const ApplicationSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('应用')),
    body: BackupContent(
      additionalActions: [
        const Divider(),
        if (ref.watch(appLockProvider) case final lock?)
          ListenableBuilder(
            listenable: lock,
            builder: (context, _) => SwitchListTile(
              secondary: const Icon(Icons.lock_outline),
              title: const Text('应用锁'),
              value: lock.enabled,
              onChanged: lock.busy
                  ? null
                  : (value) async {
                      await lock.setEnabled(value);
                      if (!context.mounted) return;
                      if (lock.errorMessage case final message?) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text(message)));
                      }
                    },
            ),
          ),
        ListTile(
          leading: const Icon(Icons.article_outlined),
          title: const Text('日志'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => DiagnosticsPage(log: ref.read(appLogProvider)),
            ),
          ),
        ),
      ],
    ),
  );
}
