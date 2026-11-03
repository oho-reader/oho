import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/search/search_settings.dart';
import 'retry_message.dart';

/// Loads and observes the shared local filtering rules.
class ComicFilterBuilder extends ConsumerWidget {
  const ComicFilterBuilder({super.key, required this.builder});

  final Widget Function(BuildContext context, SearchSettingsModel settings)
  builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(searchSettingsModelProvider)
      .when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => RetryMessage(
          message: '读取过滤设置失败：$error',
          onRetry: () => ref.invalidate(searchSettingsModelProvider),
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
  final int matchCount;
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
      Text(
        enabled ? '已过滤 $matchCount 项' : '未启用过滤',
        style: Theme.of(context).textTheme.bodyMedium,
      ),
    ],
  );
}
