import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/data/repositories/preferences/search_filters.dart';
import 'package:oho/ui/core/feedback/page_error.dart';

/// Loads and observes the shared local filtering rules.
class ComicFilterBuilder extends ConsumerWidget {
  const ComicFilterBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, SearchFilterPreferences settings)
  builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(searchFilterPreferencesProvider)
      .unwrapPrevious()
      .when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => PageError(
          message: '读取过滤设置失败：$error',
          onRetry: () => ref.invalidate(searchFilterPreferencesProvider),
        ),
        data: (settings) => ListenableBuilder(
          listenable: settings,
          builder: (context, _) => builder(context, settings),
        ),
      );
}

class ComicFilterOptions extends StatelessWidget {
  const ComicFilterOptions({
    super.key,
    required this.enabled,
    required this.matchCount,
    required this.onChanged,
  });

  final bool enabled;

  /// Null while the draft no longer matches the applied filtering state.
  final int? matchCount;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        '过滤',
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.bold),
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('启用'),
        value: enabled,
        onChanged: (value) => onChanged(value ?? false),
      ),
      if (matchCount != null)
        Text(
          enabled ? '已过滤 $matchCount 项' : '未启用过滤',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
    ],
  );
}
