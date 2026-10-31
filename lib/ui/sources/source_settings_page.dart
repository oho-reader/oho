import 'package:material_ui/material_ui.dart';

import '../../services/source/catalog.dart';

class SourceSettingsPage extends StatefulWidget {
  const SourceSettingsPage({
    super.key,
    required this.catalog,
    required this.plugin,
  });
  final SourceService catalog;
  final SourcePlugin plugin;
  @override
  State<SourceSettingsPage> createState() => _SourceSettingsPageState();
}

class _SourceSettingsPageState extends State<SourceSettingsPage> {
  List<Map<String, Object?>> _settings = [];
  Map<String, Object?> _values = {};
  Object? _error;
  bool _busy = true;
  late SourcePlugin _plugin = widget.plugin;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      _plugin = await widget.catalog.load(widget.plugin.manifest.id);
      final settings = await _plugin.settings();
      final values = <String, Object?>{};
      for (final item in settings) {
        final key = item['key']! as String;
        if (item['type'] == 'button' || item['type'] == 'text') continue;
        values[key] = await _plugin.settingValue(key);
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
    setState(() => _busy = true);
    try {
      final result = await operation();
      if (mounted && result is Map && result['message'] is String) {
        _message(result['message'] as String);
      }
    } catch (error) {
      if (mounted) _message('$error');
    } finally {
      // Read back committed values even if a post-save hook failed.
      if (mounted) await _load();
    }
  }

  Future<void> _save(String key, Object? value) => _perform(() async {
    await widget.catalog.setSetting(_plugin.manifest.id, key, value);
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
      ),
    );
    if (value != null && mounted) await _save(key, value);
  }

  Widget _item(Map<String, Object?> item) {
    final key = item['key']! as String;
    final label = item['label']! as String;
    final enabled = !_busy && item['enabled'] != false;
    switch (item['type']) {
      case 'textfield':
        final value = _values[key] as String? ?? '';
        return ListTile(
          key: ValueKey(key),
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          subtitle: Text(
            item['secret'] == true
                ? (value.isEmpty ? '未设置' : '已设置')
                : (value.isEmpty ? '未设置' : value),
          ),
          trailing: IconButton(
            tooltip: '编辑',
            onPressed: enabled ? () => _edit(item) : null,
            icon: const Icon(Icons.edit_outlined),
          ),
        );
      case 'switch':
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          value: _values[key] == true,
          onChanged: enabled ? (value) => _save(key, value) : null,
        );
      case 'dropdown':
        final options = (item['options']! as List).cast<Map>();
        return DropdownButtonFormField<String>(
          key: ValueKey((key, _values[key])),
          initialValue: options.any((option) => option['value'] == _values[key])
              ? _values[key] as String?
              : null,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
          items: [
            for (final option in options)
              DropdownMenuItem(
                value: option['value']! as String,
                child: Text(option['label']! as String),
              ),
          ],
          onChanged: enabled ? (value) => _save(key, value) : null,
        );
      default:
        return ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          trailing: Text('${item['value'] ?? ''}'),
        );
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: Text(widget.plugin.manifest.name)),
      bottomNavigationBar: _error != null || _settings.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final item in _settings.where(
                      (item) => item['type'] == 'button',
                    )) ...[
                      OutlinedButton.icon(
                        onPressed: _busy || item['enabled'] == false
                            ? null
                            : () => _perform(
                                () => widget.catalog.runAction(
                                  _plugin.manifest.id,
                                  item['key']! as String,
                                ),
                              ),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text(item['label']! as String),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                ),
              ),
            ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            ListTile(
              title: Text('$_error'),
              trailing: IconButton(
                onPressed: _busy ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
            ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final item in _settings.where(
                  (item) => item['type'] != 'button',
                ))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: _item(item),
                  ),
                if (!_busy && _error == null && _settings.isEmpty)
                  const Center(child: Text('此漫画源没有设置项')),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _SettingTextDialog extends StatefulWidget {
  const _SettingTextDialog({
    required this.label,
    required this.value,
    required this.secret,
  });
  final String label;
  final String value;
  final bool secret;

  @override
  State<_SettingTextDialog> createState() => _SettingTextDialogState();
}

class _SettingTextDialogState extends State<_SettingTextDialog> {
  late final _input = TextEditingController(
    text: widget.secret ? '' : widget.value,
  );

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
        hintText: widget.secret ? '输入新值，留空以清除' : null,
        border: const OutlineInputBorder(),
      ),
      onSubmitted: (value) => Navigator.pop(context, value),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _input.text),
        child: const Text('确认'),
      ),
    ],
  );
}
