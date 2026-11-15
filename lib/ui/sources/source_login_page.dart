import 'package:oho/ui/sources/sources_view_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/repositories/source_repository.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/data/services/logging/log.dart';
import 'package:oho/ui/core/feedback/loading_overlay.dart';
import 'package:oho/ui/sources/source_action.dart';

/// Credentials stay on this page, never in the expanded source settings list.
class SourceLoginPage extends StatefulWidget {
  const SourceLoginPage({
    super.key,
    required this.catalog,
    required this.sourceId,
    required this.login,
    required this.settings,
    this.log,
  });

  final AppLog? log;
  final SourceRepository catalog;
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
  late final _viewModel = SourceSettingsViewModel(
    widget.catalog,
    widget.sourceId,
  );
  bool _busy = false;
  final _visibleSecrets = <String>{};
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
      await _viewModel.openRegistration();
    } on SourceException catch (error, stack) {
      widget.log?.failure(
        'source',
        'Open source registration failed',
        error,
        stack,
        sourceId: widget.sourceId,
      );
      if (mounted && error.code != 'cancelled') {
        setState(() => _error = '$error');
      }
    } catch (error, stack) {
      widget.log?.failure(
        'source',
        'Open source registration failed',
        error,
        stack,
        sourceId: widget.sourceId,
      );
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
      final result = await _viewModel.login(action, {
        for (final item in _items)
          if (item['type'] == 'textfield' && item['enabled'] != false)
            item['key']! as String: _inputs[item['key']]!.text,
      });
      if (!mounted) return;
      final message = result.message;
      if (result.loggedIn) {
        Navigator.pop(context, message);
      } else {
        widget.log?.record(
          LogLevel.warning,
          'source',
          'login_rejected',
          title: 'Source did not confirm login',
          sourceId: widget.sourceId,
          message: message,
        );
        setState(() => _error = message ?? '源尚未确认登录成功');
      }
    } catch (error, stack) {
      widget.log?.failure(
        'source',
        'Source login failed',
        error,
        stack,
        sourceId: widget.sourceId,
      );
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
                          obscureText:
                              item['secret'] == true &&
                              !_visibleSecrets.contains(item['key']),
                          autocorrect: false,
                          enableSuggestions: item['secret'] != true,
                          decoration: InputDecoration(
                            labelText: item['label']! as String,
                            border: const OutlineInputBorder(),
                            suffixIcon: item['secret'] == true
                                ? IconButton(
                                    tooltip:
                                        _visibleSecrets.contains(item['key'])
                                        ? '隐藏密码'
                                        : '显示密码',
                                    onPressed: _busy || item['enabled'] == false
                                        ? null
                                        : () => setState(() {
                                            final key = item['key']! as String;
                                            if (!_visibleSecrets.add(key)) {
                                              _visibleSecrets.remove(key);
                                            }
                                          }),
                                    icon: Icon(
                                      _visibleSecrets.contains(item['key'])
                                          ? Icons.visibility_off
                                          : Icons.visibility,
                                    ),
                                  )
                                : null,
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
