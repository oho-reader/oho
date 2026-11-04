import 'package:oho/ui/comic_detail/page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/explore.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/categories/list.dart';
import 'package:oho/ui/core/feedback/loading_overlay.dart';
import 'package:oho/ui/core/comics/source_list.dart';

class ExploreHome extends StatefulWidget {
  const ExploreHome({
    super.key,
    required this.catalog,
    required this.entry,
    required this.hides,
    this.refreshRevision = 0,
  });
  final ExploreRepository catalog;
  final SourceExplore entry;
  final int refreshRevision;
  final bool Function(ComicSummary comic) hides;
  @override
  State<ExploreHome> createState() => _ExploreHomeState();
}

class _ExploreHomeState extends State<ExploreHome> {
  List<ExploreSection>? _sections;
  Object? _error;
  bool _loading = false;
  @override
  void initState() {
    super.initState();
    _sections = widget.catalog.cachedHome(widget.entry);
    if (_sections == null || widget.catalog.homeStale(widget.entry)) _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true) &&
        widget.catalog.homeStale(widget.entry)) {
      _load();
    }
  }

  @override
  void didUpdateWidget(ExploreHome oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshRevision != oldWidget.refreshRevision) _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final sections = await widget.catalog.getHome(widget.entry);
      if (mounted) setState(() => _sections = sections);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _more(ExploreSection section) {
    final entry = widget.entry;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CategoryListPage(
          entry: CategoryEntry(
            CategorySource(entry.sourceId, entry.manifest.name, entry.revision),
            section.title,
            section.more!,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LoadingOverlay(
    loading: _loading,
    error: _error == null ? null : '推荐加载失败：$_error',
    onRetry: _load,
    child: CustomScrollView(
      key: PageStorageKey(
        'explore-home/${widget.entry.key}/${widget.entry.revision}',
      ),
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        for (final section in _sections ?? <ExploreSection>[]) ...[
          SliverToBoxAdapter(
            child: ListTile(
              title: Text(
                section.title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              trailing: section.more == null
                  ? null
                  : TextButton(
                      onPressed: () => _more(section),
                      child: const Text('更多'),
                    ),
            ),
          ),
          SourceComicSliver(
            onOpen: (comic) => openComicDetail(context, comic),
            comics: section.comics
                .where((comic) => !widget.hides(comic))
                .toList(),
          ),
        ],
      ],
    ),
  );
}
