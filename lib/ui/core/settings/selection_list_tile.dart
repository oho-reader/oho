import 'package:material_ui/material_ui.dart';

class SelectionOption<T> {
  const SelectionOption({required this.value, required this.label});

  final T value;
  final String label;
}

class SelectionListTile<T> extends StatelessWidget {
  const SelectionListTile({
    super.key,
    required this.title,
    required this.value,
    required this.options,
    required this.onSelected,
    this.dialogTitle,
    this.errorMessage,
  });

  final String title;
  final T value;
  final List<SelectionOption<T>> options;
  final ValueChanged<T> onSelected;
  final String? dialogTitle;
  final String? errorMessage;

  String get _currentLabel {
    for (final option in options) {
      if (option.value == value) return option.label;
    }
    return '';
  }

  Future<void> _openDialog(BuildContext context) async {
    final selected = await showDialog<T>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(dialogTitle ?? title),
        children: [
          for (final option in options)
            ListTile(
              title: Text(option.label),
              trailing: option.value == value ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, option.value),
            ),
        ],
      ),
    );
    if (selected != null && context.mounted) {
      onSelected(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      title: Text(title),
      subtitle: errorMessage == null
          ? null
          : Text(errorMessage!, style: TextStyle(color: colors.error)),
      trailing: Text(
        _currentLabel,
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: colors.onSurfaceVariant),
      ),
      onTap: () => _openDialog(context),
    );
  }
}
