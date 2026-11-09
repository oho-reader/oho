import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/theme.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/preferences/search_filters.dart';
import 'package:oho/domain/search.dart';
import 'package:oho/ui/core/feedback/page_error.dart';

class SearchFilterSettingsPage extends ConsumerWidget {
  const SearchFilterSettingsPage({super.key});

  Future<void> _edit(
    BuildContext context,
    SearchFilterPreferences settings, [
    int? index,
  ]) async {
    final rule = await showDialog<SearchFilterRule>(
      context: context,
      builder: (_) =>
          _RuleDialog(rule: index == null ? null : settings.rules[index]),
    );
    if (rule == null) return;
    if (index == null) {
      await settings.add(rule);
    } else {
      await settings.update(index, rule);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref
        .watch(searchFilterPreferencesProvider)
        .unwrapPrevious();
    return Scaffold(
      appBar: AppBar(title: const Text('过滤规则')),
      body: settings.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => PageError(
          message: '读取搜索设置失败：$error',
          onRetry: () => ref.invalidate(searchFilterPreferencesProvider),
        ),
        data: (settings) => ListenableBuilder(
          listenable: settings,
          builder: (context, _) => settings.errorMessage != null
              ? PageError(
                  message: settings.errorMessage!,
                  onRetry: () =>
                      ref.invalidate(searchFilterPreferencesProvider),
                )
              : ListView(
                  children: [
                    for (var i = 0; i < settings.rules.length; i++)
                      ListTile(
                        title: Text(settings.rules[i].keyword),
                        subtitle: Text(
                          '${settings.rules[i].scope.label} · ${settings.rules[i].match.label}',
                        ),
                        onTap: () => _edit(context, settings, i),
                        trailing: IconButton(
                          tooltip: '删除规则',
                          style: destructiveButtonStyle(context),
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => settings.remove(i),
                        ),
                      ),
                    ListTile(
                      leading: const Icon(Icons.add),
                      title: const Text('添加规则'),
                      onTap: () => _edit(context, settings),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class _RuleDialog extends StatefulWidget {
  const _RuleDialog({this.rule});
  final SearchFilterRule? rule;

  @override
  State<_RuleDialog> createState() => _RuleDialogState();
}

class _RuleDialogState extends State<_RuleDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _keyword = TextEditingController(text: widget.rule?.keyword);
  late SearchFilterScope _scope = widget.rule?.scope ?? SearchFilterScope.both;
  late SearchFilterMatch _match =
      widget.rule?.match ?? SearchFilterMatch.contains;

  @override
  void dispose() {
    _keyword.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.rule == null ? '添加规则' : '编辑规则'),
    content: SingleChildScrollView(
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _keyword,
              autofocus: true,
              decoration: const InputDecoration(labelText: '关键词'),
              validator: (value) =>
                  value == null || value.trim().isEmpty ? '请输入关键词' : null,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<SearchFilterScope>(
              initialValue: _scope,
              decoration: const InputDecoration(labelText: '匹配范围'),
              items: [
                for (final scope in SearchFilterScope.values)
                  DropdownMenuItem(value: scope, child: Text(scope.label)),
              ],
              onChanged: (scope) => setState(() => _scope = scope!),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<SearchFilterMatch>(
              initialValue: _match,
              decoration: const InputDecoration(labelText: '匹配方式'),
              items: [
                for (final match in SearchFilterMatch.values)
                  DropdownMenuItem(value: match, child: Text(match.label)),
              ],
              onChanged: (match) => setState(() => _match = match!),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () {
          if (!_formKey.currentState!.validate()) return;
          Navigator.pop(
            context,
            SearchFilterRule(
              keyword: _keyword.text,
              scope: _scope,
              match: _match,
            ),
          );
        },
        child: const Text('保存'),
      ),
    ],
  );
}
