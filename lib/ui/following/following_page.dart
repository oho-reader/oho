import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/domain/following.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';
import 'package:oho/ui/core/comics/comic_annotations.dart';
import 'package:oho/ui/core/comics/comic_cover.dart';
import 'package:oho/ui/core/comics/comic_display.dart';
import 'package:oho/ui/core/comics/comic_list_item.dart';
import 'package:oho/ui/core/comics/comic_list_page.dart';
import 'package:oho/ui/core/comics/comic_providers.dart';
import 'package:oho/ui/favorites/favorite_selection_page.dart';
import 'package:oho/ui/following/following_view_model.dart';

class FollowingPage extends ConsumerWidget {
  const FollowingPage({super.key});

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('操作失败：$error')));
      }
    }
  }

  Future<void> _settings(BuildContext context, FollowingViewModel model) =>
      showDialog<void>(
        context: context,
        builder: (context) => ListenableBuilder(
          listenable: model,
          builder: (context, _) => AlertDialog(
            title: const Text('追更设置'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('自动检查'),
                  value: model.automatic ?? false,
                  onChanged: model.automatic == null || model.saving
                      ? null
                      : (value) =>
                            _run(context, () => model.setAutomatic(value!)),
                ),
                if (model.settingsError != null)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('设置加载失败：${model.settingsError}'),
                    trailing: TextButton(
                      onPressed: model.loadSettings,
                      child: const Text('重试'),
                    ),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('关闭'),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(followingViewModelProvider);
    final result = ref.watch(followingEntriesProvider);
    final annotations = ref.watch(comicAnnotationsProvider);
    final display = ref.watch(comicDisplayProvider);
    final content = ref.watch(comicRepositoryProvider);
    final sourceNames = ref.watch(sourceNamesProvider);
    final log = ref.read(appLogProvider);
    return ListenableBuilder(
      listenable: model ?? const AlwaysStoppedAnimation(0),
      builder: (context, _) {
        final entries = result.asData?.value ?? const <FollowingEntry>[];
        final byId = {
          for (final entry in entries) entry.comic.identity.key: entry,
        };
        final checks = model?.checks;
        final listEntries = [
          for (final entry in entries)
            ComicListEntry(
              id: entry.comic.identity.key,
              identity: entry.comic.identity,
              title: entry.comic.title,
              summary: entry.comic,
              cover: comicIdentityCover(
                content,
                entry.comic.identity,
                summary: entry.comic,
              ),
              badge: sourceNames[entry.comic.sourceId] ?? entry.comic.sourceId,
              footer: [
                if (entry.hasUpdates)
                  '${entry.unread.length} 个新章节 · ${entry.unread.last.title}',
                if (checks?.checkingComic(entry.comic.identity) == true)
                  '正在检查更新',
                if (checks?.errors[entry.comic.identity.key] case final error?)
                  '检查失败：$error',
              ].join(' · '),
              onOpen: () => openComicDetail(context, entry.comic),
            ),
        ];
        final error = result.error ?? annotations.error;
        return ComicListPage(
          key: const PageStorageKey('following'),
          title: '追更',
          entries: display.prepare(annotations.decorate(listEntries)),
          sectionTitle: (entry) => byId[entry.id]!.hasUpdates ? '有更新' : '其他追更',
          actions: [
            IconButton(
              tooltip: '检查全部',
              icon: const Icon(Icons.refresh),
              onPressed: checks == null || checks.checking || entries.isEmpty
                  ? null
                  : () => _run(context, checks.checkAll),
            ),
            IconButton(
              tooltip: '追更设置',
              icon: const Icon(Icons.settings_outlined),
              onPressed: model == null ? null : () => _settings(context, model),
            ),
          ],
          loading: error == null && (result.isLoading || annotations.loading),
          error: error == null ? null : '无法加载追更',
          onRetry: () {
            ref.invalidate(followingEntriesProvider);
            ref.invalidate(favoritesSnapshotProvider);
            ref.invalidate(historyEntriesProvider);
          },
          entryMenuActions: (entry) => [
            PopupMenuItem(value: entry.onOpen, child: const Text('跳转详情')),
          ],
          onRefreshInformation: model?.check,
          refreshInformationLabel: '检查更新',
          onAddToFavorites: favoriteAddAction(context, ref, listEntries),
          canDelete: model != null,
          entryDeleteLabel: '取消追更',
          deleteLabel: '取消追更',
          onDelete: (ids) async {
            await model?.remove(
              entries
                  .where((entry) => ids.contains(entry.comic.identity.key))
                  .map((entry) => entry.comic.identity),
            );
          },
          deleteTitle: (count) => '取消追更 $count 部作品？',
          deleteMessage: '',
          onFailure: (action, error, stack) =>
              log.error('following', action, error: error, stack: stack),
        );
      },
    );
  }
}
