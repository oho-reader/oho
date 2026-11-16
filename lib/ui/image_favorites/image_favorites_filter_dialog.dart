import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/image_favorite.dart';

typedef ImageFavoritesFilter = ({String? sourceId, String? comicKey});

Future<ImageFavoritesFilter?> showImageFavoritesFilterDialog(
  BuildContext context, {
  required List<ImageFavorite> items,
  required Map<String, String> sourceNames,
  required ImageFavoritesFilter initial,
}) => showDialog<ImageFavoritesFilter>(
  context: context,
  builder: (_) =>
      _FilterDialog(items: items, sourceNames: sourceNames, initial: initial),
);

class _FilterDialog extends StatefulWidget {
  const _FilterDialog({
    required this.items,
    required this.sourceNames,
    required this.initial,
  });

  final List<ImageFavorite> items;
  final Map<String, String> sourceNames;
  final ImageFavoritesFilter initial;

  @override
  State<_FilterDialog> createState() => _FilterDialogState();
}

class _FilterDialogState extends State<_FilterDialog> {
  late String? _sourceId = widget.initial.sourceId;
  late String? _comicKey = widget.initial.comicKey;

  void _setSource(String? sourceId) {
    setState(() {
      _sourceId = sourceId;
      if (_comicKey != null &&
          !widget.items.any(
            (item) =>
                item.comic.identity.key == _comicKey &&
                (sourceId == null || item.comic.sourceId == sourceId),
          )) {
        _comicKey = null;
      }
    });
  }

  Widget _option(String title, bool selected, VoidCallback onTap) => Semantics(
    selected: selected,
    inMutuallyExclusiveGroup: true,
    child: ListTile(
      selected: selected,
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
      ),
      title: Text(title),
      onTap: onTap,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final sources =
        widget.items.map((item) => item.comic.sourceId).toSet().toList()
          ..sort();
    final comics = {
      for (final item in widget.items)
        if (_sourceId == null || item.comic.sourceId == _sourceId)
          item.comic.identity.key: item.comic,
    };
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(text, style: Theme.of(context).textTheme.titleSmall),
    );
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: SizedBox(
        width: 640,
        height: MediaQuery.sizeOf(context).height * .8,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                '筛选图片',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  heading('来源'),
                  _option('全部来源', _sourceId == null, () => _setSource(null)),
                  for (final id in sources)
                    _option(
                      widget.sourceNames[id] ?? id,
                      _sourceId == id,
                      () => _setSource(id),
                    ),
                  const Divider(),
                  heading('作品'),
                  _option(
                    '全部作品',
                    _comicKey == null,
                    () => setState(() => _comicKey = null),
                  ),
                  for (final entry in comics.entries)
                    _option(
                      entry.value.title,
                      _comicKey == entry.key,
                      () => setState(() => _comicKey = entry.key),
                    ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () => setState(() {
                      _sourceId = null;
                      _comicKey = null;
                    }),
                    child: const Text('重置'),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, (
                      sourceId: _sourceId,
                      comicKey: _comicKey,
                    )),
                    child: const Text('应用'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
