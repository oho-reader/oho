import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/domain/settings.dart';
import 'package:oho/ui/settings/category_settings_page.dart';
import 'package:oho/ui/settings/comment_filter_settings_page.dart';
import 'package:oho/ui/settings/explore_settings_page.dart';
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
        builder: (context, _) => ListTile(
          leading: const Icon(Icons.bookmarks_outlined),
          title: const Text('点击收藏项时'),
          subtitle: Text(
            settings.errorMessage ?? '${settings.openAction.label} · 长按始终显示菜单',
          ),
          onTap: () async {
            final action = await showDialog<FavoriteOpenAction>(
              context: context,
              builder: (context) => SimpleDialog(
                title: const Text('点击收藏项时'),
                children: [
                  for (final action in FavoriteOpenAction.values)
                    ListTile(
                      title: Text(action.label),
                      trailing: action == settings.openAction
                          ? const Icon(Icons.check)
                          : null,
                      onTap: () => Navigator.pop(context, action),
                    ),
                ],
              ),
            );
            if (action != null && context.mounted) {
              await settings.setOpenAction(action);
            }
          },
        ),
      ),
    );
  }
}

class BrowsingSettingsPage extends ConsumerWidget {
  const BrowsingSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(tagTranslationProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('内容与浏览')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.explore_outlined),
            title: const Text('探索栏目'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const ExploreSettingsPage()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.category_outlined),
            title: const Text('分类栏目'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const CategorySettingsPage()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.search),
            title: const Text('搜索源'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const SearchSourceOrderPage()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.filter_alt_outlined),
            title: const Text('搜索过滤规则'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => const SearchFilterSettingsPage(),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.comments_disabled_outlined),
            title: const Text('评论过滤'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => const CommentFilterSettingsPage(),
              ),
            ),
          ),
          const _FavoriteOpenSetting(),
          const Divider(),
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
                    title: const Text('启用标签翻译'),
                    value: model.enabled,
                    onChanged: (value) => model.setEnabled(value),
                  ),
                  ListTile(
                    leading: const Icon(Icons.system_update_alt),
                    title: const Text('更新翻译数据库'),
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
        ],
      ),
    );
  }
}
