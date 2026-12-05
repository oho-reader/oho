import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/ui/core/comics/source_filter_groups.dart';

void main() {
  testWidgets('handles single-select, multi-select, and disabled groups', (
    tester,
  ) async {
    final sort = SearchFilter({
      'key': 'sort',
      'label': '排序',
      'type': 'dropdown',
      'options': [
        {'value': 'new', 'label': '最新'},
        {'value': 'hot', 'label': '最热'},
      ],
    });
    final tags = SearchFilter({
      'key': 'tags',
      'label': '标签',
      'type': 'multiselect',
      'options': [
        {'value': 'a', 'label': '标签A'},
        {'value': 'b', 'label': '标签B'},
      ],
    });
    final locked = SearchFilter({
      'key': 'locked',
      'label': '禁用',
      'type': 'dropdown',
      'enabled': false,
      'options': [
        {'value': 'x', 'label': '不可选'},
      ],
    });

    final values = <String, Object?>{'sort': 'new', 'tags': <String>[]};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SourceFilterGroups(
              groups: [sort, tags, locked],
              values: values,
              onChanged: (key, value) => setState(() => values[key] = value),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('最热'));
    await tester.pump();
    expect(values['sort'], 'hot');

    await tester.tap(find.text('标签A'));
    await tester.pump();
    await tester.tap(find.text('标签B'));
    await tester.pump();
    expect(values['tags'], ['a', 'b']);

    await tester.tap(find.text('标签A'));
    await tester.pump();
    expect(values['tags'], ['b']);

    await tester.tap(find.text('不可选'));
    await tester.pump();
    expect(values.containsKey('locked'), isFalse);
  });
}
