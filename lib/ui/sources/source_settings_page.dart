import 'package:flutter/foundation.dart';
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
  final _inputs = <String, TextEditingController>{};
  final _visibleSecrets = <String>{};
  Map<String, Object?> _values = {};
  Map<String, Object?> _original = {};
  Object? _error;
  bool _busy = true;
  bool _allowPop = false;
  bool get _dirty => !mapEquals(_values, _original);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final input in _inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final settings = await widget.plugin.settings();
      final values = <String, Object?>{};
      for (final item in settings) {
        final key = item['key']! as String;
        if (item['type'] == 'button' || item['type'] == 'text') continue;
        final value = await widget.plugin.settingValue(key);
        values[key] = item['type'] == 'textfield' ? (value ?? '') : value;
      }
      if (!mounted) return;
      for (final input in _inputs.values) {
        input.dispose();
      }
      _inputs.clear();
      for (final item in settings.where(
        (item) => item['type'] == 'textfield',
      )) {
        final key = item['key']! as String;
        _inputs[key] = TextEditingController(text: values[key] as String);
      }
      setState(() {
        _settings = settings;
        _values = values;
        _original = Map.of(values);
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

  Future<void> _test(String key) async {
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final result = await widget.catalog.testAction(
        widget.plugin.manifest.id,
        key,
        {
          for (final item in _settings)
            if (item['enabled'] != false &&
                _values.containsKey(item['key']) &&
                _values[item['key']] != _original[item['key']])
              item['key']! as String: _values[item['key']],
        },
      );
      if (mounted && result is Map && result['message'] is String) {
        _message(result['message'] as String);
      }
    } catch (error) {
      if (mounted) _message('$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _apply() async {
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      await widget.catalog.applySettings(widget.plugin.manifest.id, {
        for (final entry in _values.entries)
          if (entry.value != _original[entry.key]) entry.key: entry.value,
      });
      if (!mounted) return;
      setState(() => _original = Map.of(_values));
      await _load();
      if (mounted) _message('更改已生效');
    } catch (error) {
      if (mounted) _message('$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _onPop(bool didPop, Object? result) async {
    if (didPop || _busy || !_dirty) return;
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('放弃未保存的更改？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('继续编辑'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('放弃更改'),
          ),
        ],
      ),
    );
    if (discard != true || !mounted) return;
    setState(() => _allowPop = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop(result);
  }

  Widget _item(Map<String, Object?> item) {
    final key = item['key']! as String;
    final label = item['label']! as String;
    final enabled = !_busy && item['enabled'] != false;
    switch (item['type']) {
      case 'textfield':
        final secret = item['secret'] == true;
        return TextField(
          key: ValueKey(key),
          controller: _inputs[key],
          enabled: enabled,
          obscureText: secret && !_visibleSecrets.contains(key),
          autocorrect: false,
          enableSuggestions: !secret,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
            suffixIcon: secret
                ? IconButton(
                    tooltip: _visibleSecrets.contains(key) ? '隐藏' : '显示',
                    onPressed: enabled
                        ? () => setState(() {
                            if (!_visibleSecrets.add(key)) {
                              _visibleSecrets.remove(key);
                            }
                          })
                        : null,
                    icon: Icon(
                      _visibleSecrets.contains(key)
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                  )
                : null,
          ),
          onChanged: (value) => setState(() => _values[key] = value),
        );
      case 'switch':
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          value: _values[key] == true,
          onChanged: enabled
              ? (value) => setState(() => _values[key] = value)
              : null,
        );
      case 'dropdown':
        final options = (item['options']! as List).cast<Map>();
        return DropdownButtonFormField<String>(
          key: ValueKey(key),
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
          onChanged: enabled
              ? (value) => setState(() => _values[key] = value)
              : null,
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
    canPop: _allowPop || (!_dirty && !_busy),
    onPopInvokedWithResult: _onPop,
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
                            : () => _test(item['key']! as String),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text(item['label']! as String),
                      ),
                      const SizedBox(height: 8),
                    ],
                    FilledButton(
                      onPressed: _busy || !_dirty ? null : _apply,
                      child: const Text('确认更改'),
                    ),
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
