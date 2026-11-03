import 'package:material_ui/material_ui.dart';

import '../shared/page_error.dart';

import '../../models/sources/api.dart';
import '../../services/source/catalog.dart';
import 'source_action.dart';
import 'source_login_page.dart';

/// Renders source-declared settings inline, in declaration order.
class SourceSettings extends StatefulWidget {
  const SourceSettings({
    super.key,
    required this.catalog,
    required this.sourceId,
    this.enabled = true,
    this.onBusyChanged,
  });

  final SourceService catalog;
  final String sourceId;
  final bool enabled;
  final ValueChanged<bool>? onBusyChanged;

  @override
  State<SourceSettings> createState() => _SourceSettingsState();
}

class _SourceSettingsState extends State<SourceSettings> {
  List<Map<String, Object?>> _settings = [];
  Map<String, Object?> _values = {};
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
      final plugin = await widget.catalog.load(widget.sourceId);
      final settings = await plugin.settings();
      final values = <String, Object?>{};
      final formKeys = {
        for (final item in settings)
          if (item['role'] == 'login') ...item['form'] as List? ?? const [],
      };
      for (final item in settings) {
        final key = item['key']! as String;
        if (item['type'] == 'button' ||
            item['type'] == 'text' ||
            formKeys.contains(key)) {
          continue;
        }
        values[key] = await plugin.settingValue(key);
      }
      if (!mounted) return;
      setState(() {
        _settings = settings;
        _values = values;
        _error = null;
      });
    } catch (error) {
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
    } catch (error) {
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
    await widget.catalog.setSetting(widget.sourceId, key, value);
    return null;
  });

  Future<void> _edit(Map<String, Object?> item) async {
    final key = item['key']! as String;
    final value = await showDialog<String>(
      context: context,
      builder: (_) => _SettingTextDialog(
        label: item['label']! as String,
        value: _values[key] as String? ?? '',
        secret: item['secret'] == true,
        setting: item,
      ),
    );
    if (value != null && mounted) await _save(key, value);
  }

  Future<void> _login(Map<String, Object?> item) async {
    if (_busy || !widget.enabled) return;
    if ((item['form'] as List? ?? const []).isEmpty &&
        item['registerUrl'] == null) {
      await _perform(
        () => widget.catalog.runAction(widget.sourceId, item['key']! as String),
      );
      return;
    }
    setState(() => _busy = true);
    widget.onBusyChanged?.call(true);
    try {
      final message = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => SourceLoginPage(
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

  List<Map<String, Object?>> get _visibleSettings {
    final logins = _settings.where((item) => item['role'] == 'login').toList();
    final formKeys = {
      for (final login in logins) ...login['form'] as List? ?? const [],
    };
    return [
      for (final item in _settings)
        if (item['role'] == null && !formKeys.contains(item['key'])) item,
      ...logins.where((login) => login['loggedIn'] != true),
      if (logins.any((login) => login['loggedIn'] == true))
        ..._settings.where((item) => item['role'] == 'logout'),
    ];
  }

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
              : () => _perform(
                  () => widget.catalog.runAction(widget.sourceId, key),
                ),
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

class _SettingTextDialog extends StatefulWidget {
  const _SettingTextDialog({
    required this.label,
    required this.value,
    required this.secret,
    required this.setting,
  });
  final String label;
  final String value;
  final bool secret;
  final Map<String, Object?> setting;

  @override
  State<_SettingTextDialog> createState() => _SettingTextDialogState();
}

class _SettingTextDialogState extends State<_SettingTextDialog> {
  late final _input = TextEditingController(
    text: widget.secret ? '' : widget.value,
  );

  String? _error;

  void _submit() {
    try {
      final value = normalizeSourceSetting(widget.setting, _input.text);
      Navigator.pop(context, value);
    } on SourceException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.label),
    content: TextField(
      controller: _input,
      autofocus: true,
      obscureText: widget.secret,
      autocorrect: false,
      enableSuggestions: !widget.secret,
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        errorText: _error,
      ),
      onChanged: (_) {
        if (_error != null) setState(() => _error = null);
      },
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _submit, child: const Text('确认')),
    ],
  );
}
