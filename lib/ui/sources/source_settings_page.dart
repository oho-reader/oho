import 'package:flutter/material.dart';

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

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final settings = await widget.plugin.settings();
      final values = <String, Object?>{};
      for (final item in settings) {
        if (item['type'] != 'button' && item['type'] != 'text') {
          values[item['key']! as String] = await widget.plugin.settingValue(
            item['key']! as String,
          );
        }
      }
      if (mounted) {
        setState(() {
          _settings = settings;
          _values = values;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _execute(Future<Object?> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await action();
      if (mounted && result is Map && result['message'] is String) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(result['message'] as String)));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) await _refresh();
    }
  }

  Future<Object?> _save(String key, Object? value) async {
    await widget.catalog.setSetting(widget.plugin.manifest.id, key, value);
    return null;
  }

  Future<void> _edit(Map<String, Object?> item) async {
    final key = item['key']! as String;
    final result = await showDialog<String>(
      context: context,
      builder: (_) => _TextSettingDialog(
        label: item['label']! as String,
        value: _values[key] as String? ?? '',
        secret: item['secret'] == true,
      ),
    );
    if (mounted && result != null) await _execute(() => _save(key, result));
  }

  Widget _item(Map<String, Object?> item) {
    final key = item['key']! as String;
    final label = item['label']! as String;
    final enabled = !_busy && item['enabled'] != false;
    switch (item['type']) {
      case 'switch':
        return SwitchListTile(
          title: Text(label),
          value: _values[key] == true,
          onChanged: enabled
              ? (value) => _execute(() => _save(key, value))
              : null,
        );
      case 'dropdown':
        final options = (item['options']! as List).cast<Map>();
        final value = _values[key];
        return ListTile(
          title: Text(label),
          trailing: DropdownButton<String>(
            value: options.any((option) => option['value'] == value)
                ? value as String?
                : null,
            items: [
              for (final option in options)
                DropdownMenuItem(
                  value: option['value']! as String,
                  child: Text(option['label']! as String),
                ),
            ],
            onChanged: enabled
                ? (value) => _execute(() => _save(key, value))
                : null,
          ),
        );
      case 'textfield':
        return ListTile(
          title: Text(label),
          subtitle: Text(
            item['secret'] == true
                ? ((_values[key] == null || _values[key] == '') ? '未设置' : '已设置')
                : '${_values[key] ?? ''}',
          ),
          onTap: enabled ? () => _edit(item) : null,
        );
      case 'button':
        return ListTile(
          title: Text(label),
          trailing: const Icon(Icons.chevron_right),
          onTap: enabled
              ? () =>
                    _execute(() => widget.plugin.call('onAction', {'key': key}))
              : null,
        );
      default:
        return ListTile(
          title: Text(label),
          subtitle: Text('${item['value'] ?? ''}'),
        );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.plugin.manifest.name)),
    body: Column(
      children: [
        if (_busy) const LinearProgressIndicator(),
        if (_error != null)
          ListTile(
            title: Text('$_error'),
            trailing: IconButton(
              onPressed: _busy
                  ? null
                  : () {
                      setState(() => _busy = true);
                      _refresh();
                    },
              icon: const Icon(Icons.refresh),
            ),
          ),
        Expanded(
          child: ListView(
            children: [
              ListTile(
                title: Text(
                  '${widget.plugin.manifest.id} · ${widget.plugin.manifest.version}',
                ),
                subtitle: Text(
                  '能力：${(widget.plugin.description['methods'] as List).join(', ')}',
                ),
              ),
              ..._settings.map(_item),
              if (!_busy && _error == null && _settings.isEmpty)
                const ListTile(title: Text('此漫画源没有设置项')),
            ],
          ),
        ),
      ],
    ),
  );
}

class _TextSettingDialog extends StatefulWidget {
  const _TextSettingDialog({
    required this.label,
    required this.value,
    required this.secret,
  });
  final String label;
  final String value;
  final bool secret;
  @override
  State<_TextSettingDialog> createState() => _TextSettingDialogState();
}

class _TextSettingDialogState extends State<_TextSettingDialog> {
  late final _controller = TextEditingController(text: widget.value);
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.label),
    content: TextField(
      controller: _controller,
      autofocus: true,
      obscureText: widget.secret,
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _controller.text),
        child: const Text('保存'),
      ),
    ],
  );
}
