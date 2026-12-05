import 'package:oho/ui/sources/sources_view_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_constraints.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/core/feedback/text_input_dialog.dart';
import 'package:oho/ui/sources/source_action.dart';
import 'package:oho/ui/sources/source_login_page.dart';

/// Renders source-declared settings inline, in declaration order.
class SourceSettings extends StatefulWidget {
  const SourceSettings({
    super.key,
    required this.catalog,
    required this.sourceId,
    this.log,
    this.enabled = true,
    this.onBusyChanged,
  });

  final AppLog? log;
  final SourceRepository catalog;
  final String sourceId;
  final bool enabled;
  final ValueChanged<bool>? onBusyChanged;

  @override
  State<SourceSettings> createState() => _SourceSettingsState();
}

class _SourceSettingsState extends State<SourceSettings> {
  late final _viewModel = SourceSettingsViewModel(
    widget.catalog,
    widget.sourceId,
  );
  SourceSettingsSnapshot _snapshot = const SourceSettingsSnapshot([], {});
  List<Map<String, Object?>> get _settings => _snapshot.settings;
  Map<String, Object?> get _values => _snapshot.values;
  Object? _error;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final snapshot = await _viewModel.load();
      if (!mounted) return;
      setState(() {
        _snapshot = snapshot;
        _error = null;
      });
    } catch (error, stack) {
      widget.log?.error(
        'source',
        'Load source settings failed',
        error: error,
        stack: stack,
        sourceId: widget.sourceId,
      );
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _perform(Future<Object?> Function() operation) async {
    if (_busy || !widget.enabled) return;
    setState(() => _busy = true);
    widget.onBusyChanged?.call(true);
    try {
      final result = await operation();
      if (mounted && result is Map && result['message'] is String) {
        _message(result['message'] as String);
      }
    } catch (error, stack) {
      widget.log?.error(
        'source',
        'Update source setting failed',
        error: error,
        stack: stack,
        sourceId: widget.sourceId,
      );
      if (mounted) _message('$error');
    } finally {
      // Read back committed values even if a post-save hook failed.
      if (mounted) {
        await _load();
        if (mounted) widget.onBusyChanged?.call(false);
      }
    }
  }

  Future<void> _save(String key, Object? value) => _perform(() async {
    await _viewModel.save(key, value);
    return null;
  });

  Future<void> _edit(Map<String, Object?> item) async {
    final key = item['key']! as String;
    final secret = item['secret'] == true;
    String? normalized;
    final value = await showTextInputDialog<String>(
      context,
      title: item['label']! as String,
      initialValue: secret ? '' : (_values[key] as String? ?? ''),
      secret: secret,
      outlined: true,
      validator: (text) {
        try {
          normalized = normalizeSourceSetting(item, text) as String;
          return null;
        } on SourceException catch (error) {
          return error.message;
        }
      },
      parse: (_) => normalized!,
    );
    if (value != null && mounted) await _save(key, value);
  }

  Future<void> _login(Map<String, Object?> item) async {
    if (_busy || !widget.enabled) return;
    if ((item['form'] as List? ?? const []).isEmpty &&
        item['registerUrl'] == null) {
      await _perform(() => _viewModel.action(item['key']! as String));
      return;
    }
    setState(() => _busy = true);
    widget.onBusyChanged?.call(true);
    try {
      final message = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => SourceLoginPage(
            log: widget.log,
            catalog: widget.catalog,
            sourceId: widget.sourceId,
            login: item,
            settings: _settings,
          ),
        ),
      );
      if (mounted && message != null) _message(message);
    } finally {
      if (mounted) {
        await _load();
        if (mounted) widget.onBusyChanged?.call(false);
      }
    }
  }

  List<Map<String, Object?>> get _visibleSettings => _snapshot.visible;

  Widget _item(Map<String, Object?> item) {
    final key = item['key']! as String;
    final label = item['label']! as String;
    final enabled = widget.enabled && !_busy && item['enabled'] != false;
    switch (item['type']) {
      case 'textfield':
        final value = _values[key] as String? ?? '';
        return _SettingRow(
          label: label,
          enabled: enabled,
          subtitle: item['secret'] == true
              ? (value.isEmpty ? '未设置' : '已设置')
              : (value.isEmpty ? '未设置' : value),
          control: IconButton(
            tooltip: '编辑',
            onPressed: enabled ? () => _edit(item) : null,
            icon: const Icon(Icons.edit_outlined),
          ),
        );
      case 'switch':
        return _SettingRow(
          label: label,
          enabled: enabled,
          control: Switch(
            value: _values[key] == true,
            onChanged: enabled ? (value) => _save(key, value) : null,
          ),
        );
      case 'dropdown':
        final options = (item['options']! as List).cast<Map>();
        return _SettingRow(
          label: label,
          enabled: enabled,
          control: IntrinsicWidth(
            child: DropdownButtonFormField<String>(
              key: ValueKey((key, _values[key])),
              initialValue:
                  options.any((option) => option['value'] == _values[key])
                  ? _values[key] as String?
                  : null,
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
                    value: option['value']! as String,
                    child: Text(
                      option['label']! as String,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: enabled ? (value) => _save(key, value) : null,
            ),
          ),
        );
      case 'button':
        return SourceAction(
          setting: item,
          onPressed: !enabled
              ? null
              : item['role'] == 'login'
              ? () => _login(item)
              : () => _perform(() => _viewModel.action(key)),
        );
      default:
        return _SettingRow(
          label: label,
          enabled: enabled,
          control: Text('${item['value'] ?? ''}', textAlign: TextAlign.end),
        );
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null)
          PageError(
            message: '$_error',
            onRetry: _busy || !widget.enabled ? null : _load,
          )
        else ...[
          for (final item in _visibleSettings)
            KeyedSubtree(key: ValueKey(item['key']), child: _item(item)),
          if (!_busy && _settings.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('此漫画源没有设置项'),
            ),
        ],
        const SizedBox(height: 16),
      ],
    ),
  );
}

/// Keeps labels and controls aligned while allowing long labels to wrap.
class _SettingRow extends StatelessWidget {
  const _SettingRow({
    required this.label,
    required this.control,
    required this.enabled,
    this.subtitle,
  });

  final String label;
  final String? subtitle;
  final Widget control;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
                      label,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: enabled ? null : theme.disabledColor,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              MergeSemantics(
                child: Semantics(
                  label: label,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * .46,
                    ),
                    child: control,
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
