import 'package:material_ui/material_ui.dart';

import '../../services/source/catalog.dart';
import 'source_action.dart';

/// Credentials stay on this page, never in the expanded source settings list.
class SourceLoginPage extends StatefulWidget {
  const SourceLoginPage({
    super.key,
    required this.catalog,
    required this.sourceId,
    required this.login,
    required this.settings,
    required this.values,
  });

  final SourceService catalog;
  final String sourceId;
  final Map<String, Object?> login;
  final List<Map<String, Object?>> settings;
  final Map<String, Object?> values;

  @override
  State<SourceLoginPage> createState() => _SourceLoginPageState();
}

class _SourceLoginPageState extends State<SourceLoginPage> {
  late final _items = [
    for (final key in widget.login['form'] as List? ?? const [])
      widget.settings.singleWhere((item) => item['key'] == key),
  ];
  late final _inputs = <String, TextEditingController>{
    for (final item in _items.where((item) => item['type'] == 'textfield'))
      item['key']! as String: TextEditingController(
        text: item['secret'] == true
            ? ''
            : widget.values[item['key']] as String? ?? '',
      ),
  };
  final _clearedSecrets = <String>{};
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final input in _inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  Future<void> _submit(String action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final current = await widget.catalog.load(widget.sourceId);
      final changes = <String, Object?>{};
      for (final item in _items.where((item) => item['type'] == 'textfield')) {
        if (item['enabled'] == false) continue;
        final key = item['key']! as String;
        final text = _inputs[key]!.text;
        // Never echo saved secrets. An untouched secret keeps its saved value.
        if (item['secret'] == true &&
            text.isEmpty &&
            !_clearedSecrets.contains(key)) {
          continue;
        }
        // A failed previous login may already have committed edited credentials.
        // Compare with storage, not the snapshot from when this page opened.
        if (text != (await current.settingValue(key) as String? ?? '')) {
          changes[key] = text;
        }
      }
      await widget.catalog.applySettings(widget.sourceId, changes);
      final result = await widget.catalog.runAction(widget.sourceId, action);
      final plugin = await widget.catalog.load(widget.sourceId);
      final settings = await plugin.settings();
      final loggedIn = settings.any(
        (item) => item['role'] == 'login' && item['loggedIn'] == true,
      );
      if (!mounted) return;
      final message = result is Map ? result['message'] as String? : null;
      if (loggedIn) {
        Navigator.pop(context, message);
      } else {
        setState(() => _error = message ?? '源尚未确认登录成功');
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('登录')),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 16),
              children: [
                for (final item in _items)
                  if (item['type'] == 'textfield')
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: TextField(
                        controller: _inputs[item['key']],
                        enabled: !_busy && item['enabled'] != false,
                        obscureText: item['secret'] == true,
                        autocorrect: false,
                        enableSuggestions: item['secret'] != true,
                        decoration: InputDecoration(
                          labelText: item['label']! as String,
                          hintText: _clearedSecrets.contains(item['key'])
                              ? '提交时清除已保存的值'
                              : item['secret'] == true &&
                                    (widget.values[item['key']] as String? ??
                                            '')
                                        .isNotEmpty
                              ? '已保存，留空保持不变'
                              : null,
                          suffixIcon:
                              item['secret'] == true &&
                                  (widget.values[item['key']] as String? ?? '')
                                      .isNotEmpty
                              ? IconButton(
                                  tooltip: '清除已保存的${item['label']}',
                                  onPressed: _busy || item['enabled'] == false
                                      ? null
                                      : () => setState(() {
                                          _inputs[item['key']]!.clear();
                                          _clearedSecrets.add(
                                            item['key']! as String,
                                          );
                                        }),
                                  icon: const Icon(Icons.clear),
                                )
                              : null,
                          border: const OutlineInputBorder(),
                        ),
                        onSubmitted: (_) =>
                            _submit(widget.login['key']! as String),
                      ),
                    )
                  else if (item['type'] == 'button')
                    SourceAction(
                      setting: item,
                      onPressed: _busy || item['enabled'] == false
                          ? null
                          : () => _submit(item['key']! as String),
                    )
                  else
                    ListTile(
                      title: Text(item['label']! as String),
                      subtitle: Text('${item['value'] ?? ''}'),
                    ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: FilledButton.icon(
          onPressed: _busy || widget.login['enabled'] == false
              ? null
              : () => _submit(widget.login['key']! as String),
          icon: const Icon(Icons.login),
          label: Text(widget.login['label']! as String),
        ),
      ),
    ),
  );
}
