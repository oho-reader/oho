import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/core/settings/reorderable_toggle_list.dart';

class ReorderableToggleSettingsPage<T> extends StatelessWidget {
  const ReorderableToggleSettingsPage({
    super.key,
    required this.title,
    required this.value,
    required this.onRetry,
    required this.listenable,
    required this.entries,
    required this.onReorder,
    required this.onChanged,
    this.errorOf,
    this.formatLoadError,
  });

  final String title;
  final AsyncValue<T?> value;
  final VoidCallback onRetry;
  final Listenable Function(T data) listenable;
  final String? Function(T data)? errorOf;
  final List<ToggleListEntry> Function(T data) entries;
  final void Function(T data, int oldIndex, int newIndex) onReorder;
  final void Function(T data, String id, bool enabled) onChanged;
  final String Function(Object error)? formatLoadError;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: value.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => PageError(
        message: formatLoadError?.call(error) ?? '$error',
        onRetry: onRetry,
      ),
      data: (data) => data == null
          ? const SizedBox.expand()
          : ListenableBuilder(
              listenable: listenable(data),
              builder: (context, _) {
                final error = errorOf?.call(data);
                if (error != null) {
                  return PageError(message: error, onRetry: onRetry);
                }
                return ReorderableToggleList(
                  entries: entries(data),
                  onReorder: (oldIndex, newIndex) =>
                      onReorder(data, oldIndex, newIndex),
                  onChanged: (id, enabled) => onChanged(data, id, enabled),
                );
              },
            ),
    ),
  );
}
