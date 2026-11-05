import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/ui/settings/diagnostics.dart';

class AppSettingsPage extends ConsumerWidget {
  const AppSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(tagTranslationProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('应用')),
      body: ListView(
        children: [
          if (model == null)
            const ListTile(title: Text('标签翻译服务未初始化'))
          else
            ListenableBuilder(
              listenable: model,
              builder: (context, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SwitchListTile(
                    secondary: const Icon(Icons.translate),
                    title: const Text('启用 EhTagTranslation'),
                    value: model.enabled,
                    onChanged: (value) => model.setEnabled(value),
                  ),
                  ListTile(
                    leading: const Icon(Icons.system_update_alt),
                    title: const Text('更新数据库'),
                    enabled: model.enabled && !model.busy,
                    onTap: model.enabled && !model.busy
                        ? () async {
                            await model.update();
                            if (!context.mounted) return;
                            final error = model.error;
                            if (error != null || model.enabled) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(error ?? '数据库更新成功')),
                              );
                            }
                          }
                        : null,
                  ),
                ],
              ),
            ),
          ListTile(
            leading: const Icon(Icons.bug_report_outlined),
            title: const Text('日志'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => DiagnosticsPage(log: ref.read(appLogProvider)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
