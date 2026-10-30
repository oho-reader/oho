import 'package:flutter_test/flutter_test.dart';
import 'package:oho/models/sources/filter_selection.dart';
import 'package:oho/models/sources/sources.dart';

SearchFilter group({
  List<String> options = const ['new', 'popular'],
  bool enabled = true,
}) => SearchFilter({
  'key': 'sort',
  'type': 'dropdown',
  'label': '排序',
  'default': 'new',
  'enabled': enabled,
  'options': [
    for (final value in options) {'value': value, 'label': value},
  ],
});

void main() {
  test('Choices round-trip independently for each scope', () {
    final choices = SourceFilterSelections(null);
    choices.apply('alpha/latest', [group()], {'sort': 'popular'});
    expect(choices.forKey('alpha/popular', [group()]), {'sort': 'new'});
    final restored = SourceFilterSelections(choices.json);
    expect(restored.forKey('alpha/latest', [group()]), {'sort': 'popular'});
  });

  test('Source updates drop removed keys and values instead of sending stale filters', () {
    final choices = SourceFilterSelections(
      '{"alpha":{"sort":"popular","removed":"yes"}}',
    );
    expect(
      choices.forKey('alpha', [
        group(options: ['new']),
      ]),
      {'sort': 'new'},
    );
    expect(choices.forKey('alpha', []), isEmpty);
  });

  test('Disabled groups preserve current values and cannot be overwritten', () {
    final choices = SourceFilterSelections('{"alpha":{"sort":"popular"}}');
    choices.apply(
      'alpha',
      [group(enabled: false)],
      {'sort': 'new', 'extra': 'value'},
    );
    expect(choices.forKey('alpha', [group()]), {'sort': 'popular'});
    expect(choices.json, '{"alpha":{"sort":"popular"}}');
  });

  test('Invalid preferences fall back to defaults', () {
    for (final raw in ['not json', '[]', '{"alpha":"invalid"}']) {
      expect(SourceFilterSelections(raw).forKey('alpha', [group()]), {
        'sort': 'new',
      });
    }
  });
}
