import 'package:material_ui/material_ui.dart';

import '../../services/explore/explore.dart';
import '../../models/comics/comics.dart';
import '../../models/sources/sources.dart';
import '../../services/categories/categories.dart';
import '../category/category_list_page.dart';
import '../shared/source_comic_sliver.dart';
import '../shared/retry_message.dart';
import '../shared/loading_overlay.dart';

class ExploreHome extends StatefulWidget {
  const ExploreHome({
    super.key,
    required this.catalog,
    required this.entry,
    required this.hides,
    this.refreshRevision = 0,
  });
  final ExploreService catalog;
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
    loading: _loading && _sections == null,
    child: CustomScrollView(
      key: PageStorageKey(
        'explore-home/${widget.entry.key}/${widget.entry.revision}',
      ),
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (_error != null)
          SliverToBoxAdapter(
            child: RetryMessage(message: '推荐加载失败：$_error', onRetry: _load),
          ),
        if (!_loading && _error == null && _sections?.isEmpty == true)
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: Text('暂无推荐')),
            ),
          ),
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
          if (section.comics.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(padding: EdgeInsets.all(16), child: Text('暂无漫画')),
            )
          else
            SourceComicSliver(
              comics: section.comics
                  .where((comic) => !widget.hides(comic))
                  .toList(),
            ),
        ],
      ],
    ),
  );
}
