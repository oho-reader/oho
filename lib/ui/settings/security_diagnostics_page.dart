import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/ui/diagnostics/diagnostics_page.dart';

class SecurityDiagnosticsPage extends ConsumerWidget {
  const SecurityDiagnosticsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('安全与诊断')),
    body: ListView(
      children: [
        if (ref.watch(appLockProvider) case final lock?)
          ListenableBuilder(
            listenable: lock,
            builder: (context, _) => SwitchListTile(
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
