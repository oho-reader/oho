import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/core/feedback/text_input_dialog.dart';
import 'package:oho/ui/app_theme.dart';
import 'package:oho/ui/core/reorderable_item.dart';

class CommentFilterSettingsPage extends ConsumerWidget {
  const CommentFilterSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref
        .watch(commentFilterPreferencesProvider)
        .unwrapPrevious();
    return Scaffold(
      appBar: AppBar(title: const Text('评论过滤')),
      body: settings.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => PageError(
          message: '读取评论过滤设置失败：$error',
          onRetry: () => ref.invalidate(commentFilterPreferencesProvider),
        ),
        data: (settings) => ListenableBuilder(
          listenable: settings,
          builder: (context, _) => ReorderableListView.builder(
            buildDefaultDragHandles: false,
            proxyDecorator: buildReorderProxy,
            onReorderStart: reorderStarted,
            onReorderItem: settings.reorder,
            itemCount: settings.keywords.length,
            header: settings.errorMessage == null
                ? null
                : ListTile(title: Text(settings.errorMessage!)),
            itemBuilder: (context, i) => ReorderableActionTile(
              key: ValueKey(settings.keywords[i]),
              index: i,
              title: Text(settings.keywords[i]),
              trailing: IconButton(
                tooltip: '删除关键词',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => settings.remove(i),
              ),
            ),
            footer: ListTile(
              leading: const Icon(Icons.add),
              title: const Text('添加关键词'),
              onTap: () async {
                final keyword = await showTextInputDialog<String>(
                  context,
                  title: '添加关键词',
                  labelText: '关键词',
                  confirmLabel: '保存',
                  validator: (value) => value.trim().isEmpty ? '请输入关键词' : null,
                  parse: (value) => value,
                );
                if (keyword != null) await settings.add(keyword);
              },
            ),
          ),
        ),
      ),
    );
  }
}
