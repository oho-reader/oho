import 'package:material_ui/material_ui.dart';

import '../../services/explore/explore.dart';
import '../../models/sources/sources.dart';
import '../../services/categories/categories.dart';
import '../category/category_list_page.dart';
import '../shared/comic_strip.dart';
import '../shared/retry_message.dart';

class ExploreHome extends StatefulWidget {
  const ExploreHome({super.key, required this.catalog, required this.entry});
  final ExploreService catalog;
  final SourceExplore entry;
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
    _load();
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
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
            label: const Text('刷新推荐'),
          ),
        ),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null)
          RetryMessage(message: '推荐加载失败：$_error', onRetry: _load),
        if (!_loading && _error == null && _sections?.isEmpty == true)
          const Padding(
            padding: EdgeInsets.all(48),
            child: Center(child: Text('暂无推荐')),
          ),
        for (final section in _sections ?? <ExploreSection>[]) ...[
          ListTile(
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
          if (section.comics.isEmpty)
            const Padding(padding: EdgeInsets.all(16), child: Text('暂无漫画'))
          else
            ComicStrip(comics: section.comics),
        ],
      ],
    ),
  );
}
