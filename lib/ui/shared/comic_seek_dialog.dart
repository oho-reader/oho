import 'package:material_ui/material_ui.dart';

import '../../models/comics/pagination.dart';

/// A source-neutral form. Site parameter syntax never reaches presentation.
class ComicSeekDialog extends StatefulWidget {
  const ComicSeekDialog({
    super.key,
    required this.anchor,
    required this.capabilities,
  });
  final String anchor;
  final ComicSeekCapabilities capabilities;

  @override
  State<ComicSeekDialog> createState() => _ComicSeekDialogState();
}

class _ComicSeekDialogState extends State<ComicSeekDialog> {
  final _form = GlobalKey<FormState>();
  final _input = TextEditingController();
  late ComicSeekType _type = widget.capabilities.types.first;
  late String? _unit = _type.units.firstOrNull;
  DateTime _date = DateUtils.dateOnly(DateTime.now());
  static const _labels = {
    'timeOffset': '时间偏移',
    'date': '日期',
    'identifier': '标识',
  };
  static const _units = {'day': '天', 'week': '周', 'month': '月', 'year': '年'};

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit(String direction) {
    if (!_form.currentState!.validate()) return;
    Navigator.pop(
      context,
      ComicSeekRequest(
        anchor: widget.anchor,
        kind: _type.kind,
        direction: direction,
        unit: _type.kind == 'timeOffset' ? _unit : null,
        value: _type.kind == 'date'
            ? '${_date.year.toString().padLeft(4, '0')}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}'
            : _type.kind == 'timeOffset'
            ? int.parse(_input.text.trim())
            : _input.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('跳转'),
    content: Form(
      key: _form,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _type.kind,
              decoration: const InputDecoration(labelText: '定位方式'),
              items: [
                for (final type in widget.capabilities.types)
                  DropdownMenuItem(
                    value: type.kind,
                    child: Text(type.label ?? _labels[type.kind]!),
                  ),
              ],
              onChanged: (kind) => setState(() {
                _type = widget.capabilities.types.firstWhere(
                  (type) => type.kind == kind,
                );
                _unit = _type.units.firstOrNull;
                _input.clear();
              }),
            ),
            const SizedBox(height: 16),
            if (_type.kind == 'date')
              OutlinedButton(
                onPressed: () async {
                  final date = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime(1),
                    lastDate: DateTime(9999, 12, 31),
                  );
                  if (mounted && date != null) setState(() => _date = date);
                },
                child: Text(
                  '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}',
                ),
              )
            else
              TextFormField(
                key: ValueKey(_type.kind),
                controller: _input,
                autofocus: true,
                keyboardType:
                    _type.kind == 'timeOffset' || _type.format == 'digits'
                    ? TextInputType.number
                    : TextInputType.text,
                decoration: InputDecoration(
                  labelText:
                      _type.label ??
                      (_type.kind == 'timeOffset' ? '偏移量' : '标识'),
                ),
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.isEmpty) return '请输入定位值';
                  if (_type.kind == 'timeOffset' &&
                      (!RegExp(r'^[0-9]+$').hasMatch(text) ||
                          (int.tryParse(text) ?? 0) < 1)) {
                    return '请输入正整数';
                  }
                  if (_type.format == 'digits' &&
                      !RegExp(r'^[0-9]+$').hasMatch(text)) {
                    return '请输入数字';
                  }
                  return null;
                },
              ),
            if (_type.kind == 'timeOffset') ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                key: ValueKey('unit/${_type.kind}'),
                initialValue: _unit,
                decoration: const InputDecoration(labelText: '单位'),
                items: [
                  for (final unit in _type.units)
                    DropdownMenuItem(value: unit, child: Text(_units[unit]!)),
                ],
                onChanged: (unit) => setState(() => _unit = unit),
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      for (final direction in _type.directions)
        TextButton(
          onPressed: () => _submit(direction),
          child: Text(widget.capabilities.directions[direction]!),
        ),
    ],
  );
}
