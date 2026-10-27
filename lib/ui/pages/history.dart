import 'package:flutter/material.dart';

import '../../local/catalog.dart';
import '../../preferences/reader.dart';
import '../../library/history.dart';
import '../../library/favorites.dart';
import '../widgets/comic_list.dart';
import '../widgets/comic_cover.dart';
import '../widgets/library_content.dart';
import '../widgets/library_metadata.dart';

class HistoryPage extends StatefulWidget {
  const HistoryPage({
    super.key,
    required this.preferences,
    this.history,
    this.localComics,
    this.favorites,
  });

  final ReaderPreferences preferences;
  final History? history;
  final LocalCatalog? localComics;
  final Favorites? favorites;

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  late Future<LibraryContent> _content;
  Stream<List<HistoryEntry>>? _history;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _content = LibraryContent.load(
      localComics: widget.localComics,
      preferences: widget.preferences,
      history: widget.history,
    );
    _history = widget.history?.watch();
  }

  @override
  Widget build(BuildContext context) => LibraryView(
    favorites: widget.favorites,
    builder: (context, metadata) => FutureBuilder<LibraryContent>(
      future: _content,
      builder: (context, content) => StreamBuilder<List<HistoryEntry>>(
        stream: _history,
        initialData: widget.history == null ? const [] : null,
        builder: (context, snapshot) {
          final entries = snapshot.data ?? [];
          final error = content.error ?? snapshot.error ?? metadata.error;
          final listEntries = [
            for (final entry in entries)
              ComicListEntry(
                id: entry.identity.key,
                identity: entry.identity,
                title: entry.title,
                cover:
                    content.data?.cover(entry.identity) ?? const ComicCover(),
                coverLabel: '${entry.pageIndex + 1}/${entry.pageCount}',
                footer: _HistoryFooter(entry: entry),
                onOpen: () => content.data?.open(context, entry.identity),
              ),
          ];
          return ComicListPage(
            title: '历史',
            entries: metadata.decorate(listEntries),
            onAddToFavorites: metadata.addAction(context, listEntries),
            loading:
                error == null &&
                (content.connectionState != ConnectionState.done ||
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
