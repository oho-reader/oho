import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/data/repositories/tag_translation_repository.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/search.dart';
import 'package:oho/ui/comic_detail/comic_detail_page.dart';

final _suggestionsProvider = FutureProvider.autoDispose
    .family<List<ComicInputSuggestion>, String>((ref, input) async {
      final model = ref.watch(sourceRegistryProvider);
      final resolvers = model?.inputResolvers;
      void changed() {
        if (!listEquals(resolvers, model?.inputResolvers)) ref.invalidateSelf();
      }

      model?.addListener(changed);
      ref.onDispose(() => model?.removeListener(changed));
      return ref.watch(comicRepositoryProvider).inputSuggestions(input);
    }, dependencies: [sourceRegistryProvider, comicRepositoryProvider]);

/// Covers the page below the input while direct-open shortcuts are visible.
class SearchSuggestions extends ConsumerStatefulWidget {
  const SearchSuggestions({
    super.key,
    required this.input,
    required this.focusNode,
    required this.child,
    this.sourceId,
    this.bottomNavigationBar,
  });

  final TextEditingController input;
  final FocusNode focusNode;
  final Widget child;
  final String? sourceId;
  final Widget? bottomNavigationBar;

  @override
  ConsumerState<SearchSuggestions> createState() => _SearchSuggestionsState();
}

class _SearchSuggestionsState extends ConsumerState<SearchSuggestions> {
  String? _dismissedInput;
  List<ComicInputSuggestion> _lastSuggestions = const [];
  bool _inserting = false;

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

  Future<void> _insert(TagSuggestion suggestion) async {
    final sourceId = widget.sourceId;
    final catalog = ref.read(searchRepositoryProvider).value;
    if (sourceId == null || catalog == null || _inserting) return;
    final before = widget.input.value;
    setState(() => _inserting = true);
    try {
      var query = await catalog.tagQuery(
        sourceId,
        suggestion.namespace,
        suggestion.name,
      );
      if (!mounted ||
          widget.sourceId != sourceId ||
          widget.input.value != before) {
        return;
      }
      if (suggestion.excluded) query = '-$query';
      final suffix = before.text.substring(suggestion.end);
      final replacement = '$query${RegExp(r'^\s').hasMatch(suffix) ? '' : ' '}';
      widget.input.value = TextEditingValue(
        text: before.text.replaceRange(
          suggestion.start,
          suggestion.end,
          replacement,
        ),
        selection: TextSelection.collapsed(
          offset: suggestion.start + replacement.length,
        ),
      );
      widget.focusNode.requestFocus();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _inserting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final translations = ref.watch(tagTranslationProvider);
    return NotificationListener<ScrollStartNotification>(
      onNotification: (notification) {
        if (notification.dragDetails != null) widget.focusNode.unfocus();
        return false;
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.focusNode.unfocus,
        child: ListenableBuilder(
          listenable: translations ?? const AlwaysStoppedAnimation(0),
          builder: (context, _) => _buildSuggestions(context, translations),
        ),
      ),
    );
  }

  Widget _buildSuggestions(
    BuildContext context,
    TagTranslationRepository? translations,
  ) {
    final input = widget.input.text.trim();
    final selection = widget.input.selection;
    final tags =
        widget.focusNode.hasFocus &&
            input != _dismissedInput &&
            selection.isCollapsed &&
            ref
                    .watch(sourceRegistryProvider)
                    ?.tagSystem(widget.sourceId ?? '') ==
                'ehtag'
        ? translations?.suggestions(widget.input.text, selection.baseOffset) ??
              const <TagSuggestion>[]
        : const <TagSuggestion>[];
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
    final visible = _lastSuggestions.isNotEmpty || tags.isNotEmpty;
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
                        for (final tag in tags)
                          ListTile(
                            leading: const Icon(Icons.tag),
                            title: Text('${tag.namespace}:${tag.name}'),
                            subtitle:
                                translations?.enabled == true &&
                                    tag.translation != tag.name
                                ? Text(tag.translation)
                                : null,
                            onTap: _inserting ? null : () => _insert(tag),
                          ),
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
