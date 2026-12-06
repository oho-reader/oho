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
    this.enabled = true,
    this.errorMessage,
  });

  final String title;
  final T? value;
  final List<SelectionOption<T>> options;
  final ValueChanged<T> onSelected;
  final bool enabled;
  final String? errorMessage;

  T? get _resolvedValue {
    for (final option in options) {
      if (option.value == value) return value;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selected = _resolvedValue;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: LayoutBuilder(
        builder: (context, constraints) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: enabled ? null : theme.disabledColor,
                      ),
                    ),
                    if (errorMessage != null)
                      Text(
                        errorMessage!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              MergeSemantics(
                child: Semantics(
                  label: title,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * .46,
                    ),
                    child: IntrinsicWidth(
                      child: DropdownButtonFormField<T>(
                        key: ValueKey(selected),
                        initialValue: selected,
                        isExpanded: true,
                        isDense: true,
                        decoration: InputDecoration(
                          enabled: enabled,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          border: const OutlineInputBorder(),
                        ),
                        items: [
                          for (final option in options)
                            DropdownMenuItem(
                              value: option.value,
                              child: Text(
                                option.label,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: enabled
                            ? (next) {
                                if (next != null) onSelected(next);
                              }
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
