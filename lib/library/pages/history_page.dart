import 'package:flutter/material.dart';

import '../../database/app_database.dart';
import '../../local/storage/store.dart';
import '../../preferences/reader/preferences.dart';
import '../../reader/navigation/reading_navigation.dart';
import '../../widgets/comic_list.dart';
import '../history/store.dart';
import '../favorites/store.dart';
import '../widgets/library_view.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({
    super.key,
    required this.preferences,
    this.history,
    this.localComics,
    this.favorites,
  });

  final ReaderPreferences preferences;
  final HistoryStore? history;
  final LocalComicStore? localComics;
  final FavoritesStore? favorites;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  late Future<List<LocalComic>> _comics;
  Stream<List<HistoryEntry>>? _history;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _comics = widget.localComics?.list() ?? Future.value(<LocalComic>[]);
    _history = widget.history?.watch();
  }

  Future<void> _open(HistoryEntry entry, LocalComic? comic) async {
    if (_opening) return;
    if (comic == null || widget.localComics == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('漫画内容不可用')));
      return;
    }
    _opening = true;
    try {
      await ReadingNavigation(
        preferences: widget.preferences,
        history: widget.history,
      ).open(
        context,
        comic: entry.identity,
        firstChapterId: 'main',
        loadChapter: (_) => widget.localComics!.chapter(comic),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('打开失败：$error')));
      }
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) => LibraryView(
    favorites: widget.favorites,
    builder: (context, metadata) => FutureBuilder<List<LocalComic>>(
      future: _comics,
      builder: (context, comics) => StreamBuilder<List<HistoryEntry>>(
        stream: _history,
        initialData: widget.history == null ? const [] : null,
        builder: (context, snapshot) {
          final entries = snapshot.data ?? [];
          final localById = {
            for (final comic in comics.data ?? <LocalComic>[]) comic.id: comic,
          };
          final error = comics.error ?? snapshot.error ?? metadata.error;
          final listEntries = [
            for (final entry in entries)
              ComicListEntry(
                id: entry.identity.key,
                identity: entry.identity,
                title: entry.title,
                cover: ComicCover(
                  image:
                      entry.source == 'local' &&
                          localById.containsKey(entry.comicId)
                      ? FileImage(
                          widget.localComics!
                              .chapter(localById[entry.comicId]!)
                              .pageFile(0),
                        )
                      : null,
                ),
                coverLabel: '${entry.pageIndex + 1}/${entry.pageCount}',
                footer: _HistoryFooter(entry: entry),
                onOpen: () => _open(
                  entry,
                  entry.source == 'local' ? localById[entry.comicId] : null,
                ),
              ),
          ];
          return ComicListPage(
            title: '历史',
            entries: metadata.decorate(listEntries),
            onAddToFavorites: metadata.addAction(context, listEntries),
            loading:
                error == null &&
                (comics.connectionState != ConnectionState.done ||
                    !snapshot.hasData ||
                    metadata.loading),
            error: error == null ? null : '无法加载历史：$error',
            onRetry: () => setState(_load),
            emptyText: '暂无阅读历史',
            onDelete: (ids) async {
              await widget.history?.delete(
                entries
                    .where((entry) => ids.contains(entry.identity.key))
                    .map((entry) => entry.identity),
              );
            },
            deleteTitle: (count) => '删除 $count 条历史？',
            deleteMessage: '将同时清除所选漫画的阅读进度，此操作不可撤销。漫画文件不受影响。',
          );
        },
      ),
    ),
  );
}

/// History-specific metadata stays with history, not in the shared list.
class _HistoryFooter extends StatelessWidget {
  const _HistoryFooter({required this.entry});

  final HistoryEntry entry;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Container(
        constraints: const BoxConstraints(maxWidth: 72),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          entry.source == 'local' ? 'Local' : entry.source,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: Theme.of(context).colorScheme.onPrimaryContainer,
          ),
        ),
      ),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          '${entry.chapterId == 'main' ? '第1章' : entry.chapterId}-第${entry.pageIndex + 1}页${entry.completed ? ' · 已读完' : ''}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.right,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ],
  );
}
