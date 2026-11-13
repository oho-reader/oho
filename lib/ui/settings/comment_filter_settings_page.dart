import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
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
            itemBuilder: (context, i) => ReorderablePressFeedback(
              key: ValueKey(settings.keywords[i]),
              child: Row(
                children: [
                  Expanded(
                    child: ReorderablePressRegion(
                      index: i,
                      child: ListTile(
                        leading: const Tooltip(
                          message: '拖动排序',
                          triggerMode: TooltipTriggerMode.manual,
                          child: Icon(Icons.drag_handle),
                        ),
                        title: Text(settings.keywords[i]),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 16),
                    child: IconButton(
                      tooltip: '删除关键词',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => settings.remove(i),
                    ),
                  ),
                ],
              ),
            ),
            footer: ListTile(
              leading: const Icon(Icons.add),
              title: const Text('添加关键词'),
              onTap: () async {
                final keyword = await showDialog<String>(
                  context: context,
                  builder: (_) => const _KeywordDialog(),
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

class _KeywordDialog extends StatefulWidget {
  const _KeywordDialog();

  @override
  State<_KeywordDialog> createState() => _KeywordDialogState();
}

class _KeywordDialogState extends State<_KeywordDialog> {
  final _form = GlobalKey<FormState>();
  final _keyword = TextEditingController();

  @override
  void dispose() {
    _keyword.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('添加关键词'),
    content: Form(
      key: _form,
      child: TextFormField(
        controller: _keyword,
        autofocus: true,
        decoration: const InputDecoration(labelText: '关键词'),
        validator: (value) =>
            value == null || value.trim().isEmpty ? '请输入关键词' : null,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () {
          if (_form.currentState!.validate()) {
            Navigator.pop(context, _keyword.text);
          }
        },
        child: const Text('保存'),
      ),
    ],
  );
}
