import 'package:material_ui/material_ui.dart';

import '../shared/loading_overlay.dart';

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
  });

  final SourceService catalog;
  final String sourceId;
  final Map<String, Object?> login;
  final List<Map<String, Object?>> settings;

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
      item['key']! as String: TextEditingController(),
  };
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final input in _inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  Future<void> _openRegistration() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.catalog.openRegistration(widget.sourceId);
    } on SourceException catch (error) {
      if (mounted && error.code != 'cancelled') {
        setState(() => _error = '$error');
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit(String action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.catalog.runAction(
        widget.sourceId,
        action,
        values: {
          for (final item in _items)
            if (item['type'] == 'textfield' && item['enabled'] != false)
              item['key']! as String: _inputs[item['key']]!.text,
        },
      );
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
      body: LoadingOverlay(
        loading: _busy,
        error: _error,
        onRetry: () => setState(() => _error = null),
        child: Column(
          children: [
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
                  if (widget.login['registerUrl'] != null)
                    Center(
                      child: TextButton.icon(
                        onPressed: _busy || widget.login['enabled'] == false
                            ? null
                            : _openRegistration,
                        icon: const Icon(Icons.link),
                        label: const Text('创建账号'),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _error != null
          ? null
          : SafeArea(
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
