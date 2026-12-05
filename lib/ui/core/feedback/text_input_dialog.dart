import 'package:material_ui/material_ui.dart';

/// Synchronous single-field text input dialog with validation and optional password toggle.
Future<T?> showTextInputDialog<T>(
  BuildContext context, {
  required String title,
  required T Function(String text) parse,
  String initialValue = '',
  String? labelText,
  String? helperText,
  String confirmLabel = '确认',
  TextInputType? keyboardType,
  bool selectAll = false,
  bool secret = false,
  bool outlined = false,
  String? Function(String text)? validator,
}) => showDialog<T>(
  context: context,
  builder: (_) => _TextInputDialog<T>(
    title: title,
    initialValue: initialValue,
    labelText: labelText,
    helperText: helperText,
    confirmLabel: confirmLabel,
    keyboardType: keyboardType,
    selectAll: selectAll,
    secret: secret,
    outlined: outlined,
    validator: validator,
    parse: parse,
  ),
);

class _TextInputDialog<T> extends StatefulWidget {
  const _TextInputDialog({
    required this.title,
    required this.initialValue,
    required this.labelText,
    required this.helperText,
    required this.confirmLabel,
    required this.keyboardType,
    required this.selectAll,
    required this.secret,
    required this.outlined,
    required this.validator,
    required this.parse,
  });

  final String title;
  final String initialValue;
  final String? labelText;
  final String? helperText;
  final String confirmLabel;
  final TextInputType? keyboardType;
  final bool selectAll;
  final bool secret;
  final bool outlined;
  final String? Function(String text)? validator;
  final T Function(String text) parse;

  @override
  State<_TextInputDialog<T>> createState() => _TextInputDialogState<T>();
}

class _TextInputDialogState<T> extends State<_TextInputDialog<T>> {
  late final _input = TextEditingController(text: widget.initialValue)
    ..selection = widget.selectAll
        ? TextSelection(baseOffset: 0, extentOffset: widget.initialValue.length)
        : TextSelection.collapsed(offset: widget.initialValue.length);
  String? _error;
  bool _showSecret = false;

  void _submit() {
    final text = _input.text;
    final error = widget.validator?.call(text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, widget.parse(text));
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextFormField(
      controller: _input,
      autofocus: true,
      keyboardType: widget.keyboardType,
      textInputAction: TextInputAction.done,
      obscureText: widget.secret && !_showSecret,
      autocorrect: !widget.secret && !widget.outlined,
      enableSuggestions: !widget.secret,
      decoration: InputDecoration(
        labelText: widget.labelText,
        helperText: widget.helperText,
        errorText: _error,
        border: widget.outlined ? const OutlineInputBorder() : null,
        suffixIcon: widget.secret
            ? IconButton(
                tooltip: _showSecret ? '隐藏密码' : '显示密码',
                onPressed: () => setState(() => _showSecret = !_showSecret),
                icon: Icon(
                  _showSecret ? Icons.visibility_off : Icons.visibility,
                ),
              )
            : null,
      ),
      onChanged: (_) {
        if (_error != null) setState(() => _error = null);
      },
      onFieldSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
    ],
  );
}
