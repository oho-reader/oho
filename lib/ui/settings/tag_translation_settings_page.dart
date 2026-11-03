import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../shared/loading_overlay.dart';
import '../../services/tag_translation/tag_translation.dart';

class TagTranslationSettingsPage extends ConsumerWidget {
  const TagTranslationSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(tagTranslationProvider);
    Widget content() => ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SwitchListTile(
          title: const Text('中文标签翻译'),
          subtitle: const Text('仅翻译漫画源明确声明的 EhTag 标签；长按标签查看原文。不改变搜索查询。'),
          value: model?.enabled ?? false,
          onChanged: model == null ? null : (value) => model.setEnabled(value),
        ),
        const Text('首次启用下载后可离线使用。应用运行或恢复前台时，每周仅在 Wi-Fi 下自动检查；应用被关闭后不会下载。'),
        if (model?.busy == true) ...[const Text('正在检查或下载标签翻译…')],
        FilledButton.tonal(
          onPressed: model == null || !model.enabled || model.busy
              ? null
              : () => model.update(),
          child: const Text('手动更新'),
        ),
        SelectableText(
          '数据库版本：${model?.index?.metadata['release'] ?? '尚未下载'}\n'
          '提交：${model?.index?.metadata['sha'] ?? '无'}\n'
          '更新时间：${model?.index?.metadata['published'] ?? '无'}',
        ),
        const SizedBox(height: 24),
        const Text('数据来源与许可'),
        const SelectableText(translationAttribution),
        const SelectableText(
          '来源：$translationSourceUrl\n许可：$translationLicenseUrl',
        ),
        const SizedBox(height: 12),
        const SelectableText('修改说明：$translationChanges'),
        const SizedBox(height: 12),
        const Text('发布前须按数据库 README 要求提交 Issue 登记使用。Oho 未代替用户提交登记。'),
        if (model == null) const Text('翻译服务未初始化，标签显示原文。'),
      ],
    );
    return Scaffold(
      appBar: AppBar(title: const Text('标签翻译')),
      body: model == null
          ? content()
          : ListenableBuilder(
              listenable: model,
              builder: (_, _) => LoadingOverlay(
                loading: model.busy,
                error: model.error,
                onRetry: model.enabled ? () => model.update() : null,
                child: content(),
              ),
            ),
    );
  }
}
