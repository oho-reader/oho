import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/domain/settings.dart';
import 'package:oho/ui/core/settings/selection_list_tile.dart';
import 'package:oho/ui/settings/comment_filter_settings_page.dart';
import 'package:oho/ui/settings/search_filter_settings_page.dart';
import 'package:oho/ui/settings/search_source_order_page.dart';

class _FavoriteOpenSetting extends ConsumerWidget {
  const _FavoriteOpenSetting();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preferences = ref.watch(favoritePreferencesProvider);
    return preferences.when(
      loading: () =>
          const ListTile(title: Text('点击收藏项时'), subtitle: Text('正在加载设置')),
      error: (error, _) => ListTile(
        title: const Text('点击收藏项时'),
        subtitle: const Text('读取设置失败，点击重试'),
        onTap: () => ref.invalidate(favoritePreferencesProvider),
      ),
      data: (settings) => ListenableBuilder(
        listenable: settings,
        builder: (context, _) => SelectionListTile<FavoriteOpenAction>(
          title: '点击收藏项时',
          value: settings.openAction,
          errorMessage: settings.errorMessage,
          options: [
            for (final action in FavoriteOpenAction.values)
              SelectionOption(value: action, label: action.label),
          ],
          onSelected: (action) => unawaited(settings.setOpenAction(action)),
        ),
      ),
    );
  }
}

class _FollowingAutoCheckSetting extends ConsumerStatefulWidget {
  const _FollowingAutoCheckSetting();

  @override
  ConsumerState<_FollowingAutoCheckSetting> createState() =>
      _FollowingAutoCheckSettingState();
}

class _FollowingAutoCheckSettingState
    extends ConsumerState<_FollowingAutoCheckSetting> {
  bool? _enabled;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final enabled = await ref.read(followingPreferencesProvider).enabled;
      if (!mounted) return;
      setState(() {
        _enabled = enabled;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = '读取设置失败，点击重试');
    }
  }

  Future<void> _setEnabled(bool value) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(followingPreferencesProvider).setEnabled(value);
      if (!mounted) return;
      setState(() => _enabled = value);
      if (value) {
        final checks = ref.read(followingCheckProvider);
        if (checks != null) unawaited(checks.checkAutomatically());
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = '保存设置失败');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_enabled == null && _error != null) {
      return ListTile(
        title: const Text('追更自动检查'),
        subtitle: Text(_error!),
        onTap: _load,
      );
    }
    return SwitchListTile(
      title: const Text('追更自动检查'),
      subtitle: _error == null
          ? null
          : Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
      value: _enabled ?? false,
      onChanged: _enabled == null || _saving ? null : _setEnabled,
    );
  }
}

class BrowsingSettingsPage extends ConsumerWidget {
  const BrowsingSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(tagTranslationProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('浏览与搜索')),
      body: ListView(
        children: [
          ListTile(
            title: const Text('搜索源'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const SearchSourceOrderPage()),
            ),
          ),
          ListTile(
            title: const Text('搜索过滤'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => const SearchFilterSettingsPage(),
              ),
            ),
          ),
          ListTile(
            title: const Text('评论过滤'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => const CommentFilterSettingsPage(),
              ),
            ),
          ),
          const Divider(),
          const _FavoriteOpenSetting(),
          const _FollowingAutoCheckSetting(),
          const Divider(),
          if (model == null)
            const ListTile(title: Text('标签翻译服务未初始化'))
          else
            ListenableBuilder(
              listenable: model,
              builder: (context, _) {
                final canUpdate = model.enabled && !model.busy;
                Future<void> onUpdate() async {
                  await model.update();
                  if (!context.mounted) return;
                  final error = model.error;
                  if (error != null || model.enabled) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text(error ?? '数据库更新成功')));
                  }
                }

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SwitchListTile(
                      title: const Text('启用标签翻译'),
                      value: model.enabled,
                      onChanged: (value) => model.setEnabled(value),
                    ),
                    ListTile(
                      title: const Text('翻译数据库'),
                      subtitle: model.busy ? const Text('正在更新...') : null,
                      enabled: canUpdate,
                      onTap: canUpdate ? onUpdate : null,
                      trailing: FilledButton.tonal(
                        onPressed: canUpdate ? onUpdate : null,
                        child: Text(model.busy ? '更新中' : '更新'),
                      ),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}
