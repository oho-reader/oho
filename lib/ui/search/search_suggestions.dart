import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/providers.dart';
import '../../services/comics/comics.dart';
import '../comic_detail/comic_detail_page.dart';

final _suggestionsProvider = FutureProvider.autoDispose
    .family<List<ComicInputSuggestion>, String>((ref, input) async {
      final model = ref.watch(sourcesModelProvider);
      final resolvers = model?.inputResolvers;
      void changed() {
        if (!listEquals(resolvers, model?.inputResolvers)) ref.invalidateSelf();
      }

      model?.addListener(changed);
      ref.onDispose(() => model?.removeListener(changed));
      return ref.watch(comicsProvider).inputSuggestions(input);
    }, dependencies: [sourcesModelProvider, comicsProvider]);

/// Covers the page below the input while direct-open shortcuts are visible.
class SearchSuggestions extends ConsumerStatefulWidget {
  const SearchSuggestions({
    super.key,
    required this.input,
    required this.focusNode,
    required this.child,
    this.bottomNavigationBar,
  });

  final TextEditingController input;
  final FocusNode focusNode;
  final Widget child;
  final Widget? bottomNavigationBar;

  @override
  ConsumerState<SearchSuggestions> createState() => _SearchSuggestionsState();
}

class _SearchSuggestionsState extends ConsumerState<SearchSuggestions> {
  String? _dismissedInput;
  List<ComicInputSuggestion> _lastSuggestions = const [];

  @override
  void initState() {
    super.initState();
    widget.input.addListener(_changed);
    widget.focusNode.addListener(_changed);
  }

  @override
  void didUpdateWidget(SearchSuggestions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.input != widget.input) {
      oldWidget.input.removeListener(_changed);
      widget.input.addListener(_changed);
    }
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_changed);
      widget.focusNode.addListener(_changed);
    }
  }

  void _changed() => setState(() {
    if (widget.input.text.trim() != _dismissedInput) _dismissedInput = null;
  });

  @override
  void dispose() {
    widget.input.removeListener(_changed);
    widget.focusNode.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final input = widget.input.text.trim();
    var resolving = false;
    if (widget.focusNode.hasFocus &&
        input != _dismissedInput &&
        input.isNotEmpty) {
      final result = ref.watch(_suggestionsProvider(input));
      resolving = result.isLoading;
      if (!resolving) _lastSuggestions = result.value ?? const [];
    } else {
      _lastSuggestions = const [];
    }
    final visible = _lastSuggestions.isNotEmpty;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: visible,
          child: Offstage(
            offstage: visible,
            child: widget.bottomNavigationBar == null
                ? widget.child
                : Column(
                    children: [
                      Expanded(child: widget.child),
                      widget.bottomNavigationBar!,
                    ],
                  ),
          ),
        ),
        if (visible)
          TextFieldTapRegion(
            child: Material(
              color: Theme.of(context).colorScheme.surface,
              child: Column(
                children: [
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.only(left: 16, right: 8),
                    child: Row(
                      children: [
                        const Icon(Icons.hub_outlined),
                        const SizedBox(width: 24),
                        Expanded(
                          child: Text(
                            '建议',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        IconButton(
                          tooltip: '关闭建议',
                          onPressed: () =>
                              setState(() => _dismissedInput = input),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final suggestion in _lastSuggestions)
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            leading: const Icon(Icons.link),
                            title: Text('打开漫画：${suggestion.sourceName}'),
                            subtitle: Text(suggestion.comic.id),
                            trailing: const Icon(Icons.arrow_right),
                            onTap: resolving
                                ? null
                                : () {
                                    widget.focusNode.unfocus();
                                    openComicDetail(context, suggestion.comic);
                                  },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
