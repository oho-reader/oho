import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oho/domain/comic.dart';
import 'package:oho/domain/source.dart';
import 'package:oho/domain/source_display.dart';
import 'package:oho/data/services/sources/contract/results.dart';

Map<String, Object?> declaration() => {
  'fields': {
    'author': {
      'label': 'Authors',
      'type': 'text',
      'action': 'search',
      'role': 'author',
    },
    'genre': {'label': 'Genre', 'type': 'text', 'action': 'list'},
    'pages': {'label': 'Pages', 'type': 'text', 'action': 'none'},
    'language': {'label': 'Language', 'type': 'text', 'action': 'none'},
    'score': {'label': 'Score', 'type': 'rating', 'action': 'none'},
  },
  'list': {
    'subtitle': ['author'],
    'tags': ['genre'],
    'stats': ['pages'],
    'badge': ['language'],
    'rating': ['score'],
  },
  'detail': ['pages', 'author', 'genre', 'score'],
  'capabilities': {
    'getComic': ['author', 'genre', 'pages', 'language', 'score'],
    'search': ['author', 'genre'],
    'getList': ['genre'],
  },
};
Map<String, Object?> unavailable() => {
  'state': 'unavailable',
  'reason': 'notProvidedByEndpoint',
};
Map<String, Object?> value(Map<String, Object?> item) => {
  'state': 'value',
  'items': [item],
};
Map<String, Object?> fields() => {
  'author': value({'text': 'Artist', 'query': 'artist:opaque'}),
  'genre': value({
    'text': 'Adventure',
    'translation': {'namespace': 'other', 'name': 'adventure'},
    'target': {
      'nested': [
        0,
        false,
        null,
        {'opaque': 'https://not-a-host-command'},
      ],
    },
  }),
  'pages': value({'text': '0 pages'}),
  'language': {'state': 'empty'},
  'score': value({'value': 0, 'max': 5, 'count': 0}),
};
Map<String, Object?> comic(Map<String, Object?> data) => {
  'id': '1',
  'title': 'Title',
  'fields': data,
  'chapters': <Object?>[],
};

void main() {
  final invalid = throwsA(isA<SourceException>());
  test(
    'declaration changes never reinterpret stale item types or navigation',
    () {
      final updated = declaration();
      (updated['fields'] as Map)['genre'] = {
        'label': 'Genre',
        'type': 'text',
        'action': 'search',
      };
      (updated['fields'] as Map)['score'] = {
        'label': 'Score',
        'type': 'text',
        'action': 'none',
      };
      (updated['list'] as Map)['rating'] = <String>[];
      (updated['list'] as Map)['stats'] = ['score'];
      final projection = ComicProjection.from(
        ComicSummary.fromJson('site', comic(fields())),
        SourceDisplay.fromJson(updated),
      );
      expect(projection.subtitle, 'Artist');
      expect(projection.tags, isEmpty);
      expect(projection.stats, isNull);
      expect(projection.detail.map((field) => field.fieldId), [
        'pages',
        'author',
      ]);
    },
  );
  test(
    'declaration round trips and validates slots and action declarations',
    () {
      final display = SourceDisplay.fromJson(declaration());
      expect(
        SourceDisplay.fromJson(jsonDecode(jsonEncode(display.toJson())))
            .toJson(),
        display.toJson(),
      );
      for (final plan in [
        {
          'subtitle': ['missing'],
        },
        {
          'subtitle': ['score'],
        },
        {
          'rating': ['pages'],
        },
        {
          'subtitle': ['author'],
          'tags': ['author'],
        },
        {
          'badge': ['pages', 'language'],
        },
        {'tags': null},
      ]) {
        expect(
          () => SourceDisplay.fromJson({...declaration(), 'list': plan}),
          invalid,
        );
      }
      expect(
        () => SourceDisplay.fromJson({
          ...declaration(),
          'capabilities': {'getChapter': []},
        }),
        invalid,
      );
      final d = declaration();
      (d['fields'] as Map)['score'] = {
        'label': 'Score',
        'type': 'rating',
        'action': 'search',
      };
      expect(() => SourceDisplay.fromJson(d), invalid);
    },
  );

  test('fields are complete with strict states and no inferred clears', () {
    final display = SourceDisplay.fromJson(declaration());
    display.validateFields(fields(), method: 'getComic');
    for (final bad in [
      null,
      {},
      {'state': 'empty', 'items': []},
      {'state': 'unavailable'},
      {'state': 'unavailable', 'reason': 'unknown'},
      {'state': 'value', 'items': []},
      {
        'state': 'value',
        'items': [
          {'text': ' '},
        ],
      },
    ]) {
      expect(
        () => display.validateFields({
          ...fields(),
          'pages': bad,
        }, method: 'getComic'),
        invalid,
      );
    }
    final missing = fields()..remove('pages');
    expect(() => display.validateFields(missing), invalid);
    expect(
      () => display.validateFields({...fields(), 'extra': unavailable()}),
      invalid,
    );
  });

  test('navigation exactly matches action and rating renderer', () {
    final display = SourceDisplay.fromJson(declaration());
    for (final bad in [
      {
        'author': value({'text': 'A'}),
      },
      {
        'author': value({'text': 'A', 'target': {}}),
      },
      {
        'genre': value({'text': 'G', 'query': 'g'}),
      },
      {
        'pages': value({'text': '0', 'query': '0'}),
      },
      {
        'pages': value({'text': '0', 'kind': 'metadata'}),
      },
      {
        'genre': value({
          'text': 'G',
          'target': {'bad': double.nan},
        }),
      },
      {
        'score': value({'text': '0'}),
      },
      {
        'score': {
          'state': 'value',
          'items': [
            {'value': 0, 'max': 5},
            {'value': 1, 'max': 5},
          ],
        },
      },
      {
        'score': value({'value': 0, 'max': 5, 'query': '0'}),
      },
      {
        'score': value({'value': 0, 'max': 0}),
      },
      {
        'score': value({'value': 0, 'max': 5, 'count': -1}),
      },
    ]) {
      expect(() => display.validateFields({...fields(), ...bad}), invalid);
    }
  });

  test('capabilities gate empty as well as value; recommendations use their own hook', () {
    final d = declaration();
    (d['capabilities'] as Map)['getRecommendations'] = ['genre'];
    final display = SourceDisplay.fromJson(d);
    final search = {
      ...fields(),
      'pages': unavailable(),
      'language': unavailable(),
      'score': unavailable(),
    };
    display.validateFields(search, method: 'search');
    expect(
      () => display.validateFields({
        ...search,
        'pages': {'state': 'empty'},
      }, method: 'search'),
      invalid,
    );
    expect(
      () => display.validateFields(search, method: 'getRecommendations'),
      invalid,
    );
    display.validateFields({
      ...search,
      'author': unavailable(),
    }, method: 'getRecommendations');
    expect(
      () => display.validateFields(fields(), method: 'getRecommendations'),
      invalid,
    );
  });

  test('projection preserves zero, translation and opaque target without enrichment', () {
    final display = SourceDisplay.fromJson(declaration());
    final summary = ComicSummary.fromJson('source', comic(fields()));
    final restored = ComicSummary.fromJson(
      'source',
      jsonDecode(jsonEncode(summary.toJson())),
    );
    final projection = ComicProjection.from(restored, display);
    expect(projection.subtitle, 'Artist');
    expect(projection.stats, '0 pages');
    expect(projection.badge, isNull);
    expect(projection.rating!.value, 0);
    expect(projection.rating!.count, 0);
    expect(
      projection.tags.single.target,
      ((fields()['genre'] as Map)['items'] as List).single['target'],
    );
    expect(projection.tags.single.toComicTag().translation!.name, 'adventure');
    expect(projection.detail.map((group) => group.label), [
      'Pages',
      'Authors',
      'Genre',
      'Score',
    ]);
    expect(display.authorNames(summary), ['Artist']);
    final local = ComicSummary.fromJson(
      'source',
      comic({for (final id in display.fields.keys) id: unavailable()}),
    );
    final empty = ComicProjection.from(local, display);
    expect(empty.subtitle, isNull);
    expect(empty.tags, isEmpty);
    expect(empty.detail, isEmpty);
    expect(empty.rating, isNull);
  });

  test(
    'projection labels are centralized and absent declarations never fall back',
    () {
      final display = SourceDisplay.fromJson(declaration());
      final summary = ComicSummary.fromJson('source', comic(fields()));
      final projection = ComicProjection.from(
        summary,
        display,
        label: (entry) => 'Translated ${entry.text}',
      );
      expect(projection.subtitle, 'Translated Artist');
      expect(projection.stats, 'Translated 0 pages');
      expect(ComicProjection.from(summary, SourceDisplay.empty).tags, isEmpty);
      expect(
        ComicProjection.from(summary, SourceDisplay.empty).subtitle,
        isNull,
      );
      const identity = ComicSummary(
        sourceId: 'local',
        id: '1',
        title: 'Imported',
      );
      expect(
        ComicProjection.from(identity, SourceDisplay.empty).subtitle,
        isNull,
      );
    },
  );

  test('summary serialization carries only declared display fields', () {
    const identity = ComicSummary(sourceId: 'source', id: '1', title: 'Title');
    expect(
      ComicSummary.fromJson('source', {'id': '1', 'title': 'Title'}).fields,
      isEmpty,
    );
    expect(
      () => ComicSummary.fromJson('source', {
        'id': '1',
        'title': 'Title',
        'fields': null,
      }),
      invalid,
    );
    final json = identity.toJson();
    for (final key in [
      'subtitle',
      'tags',
      'footer',
      'badge',
      'rating',
      'listSubtitleTagGroups',
      'listHiddenTagGroups',
    ]) {
      expect(json.containsKey(key), isFalse);
    }
    expect(json['fields'], isEmpty);
  });

  test(
    'result validator requires display and rejects all legacy source keys',
    () {
      final display = SourceDisplay.fromJson(declaration());
      validateSourceResult('getComic', comic(fields()), display: display);
      expect(() => validateSourceResult('getComic', comic(fields())), invalid);
      for (final key in [
        'subtitle',
        'tags',
        'footer',
        'badge',
        'rating',
        'listSubtitleTagGroups',
        'listHiddenTagGroups',
      ]) {
        expect(
          () => validateSourceResult('getComic', {
            ...comic(fields()),
            key: null,
          }, display: display),
          invalid,
        );
      }
      expect(
        () => validateSourceResult('getComic', {
          ...comic(fields()),
          'observed': 'false',
        }, display: display),
        invalid,
      );
      validateSourceResult('getComic', {
        ...comic(fields()),
        'observed': false,
      }, display: display);
      expect(
        () => validateSourceResult('getComic', {
          ...comic(fields()),
          'related': [comic(fields())],
        }, display: display),
        invalid,
      );
    },
  );

  test(
    'description requires exact implemented capabilities and action hooks',
    () {
      Map<String, Object?> description() => {
        'methods': [
          'getComic',
          'resolveImage',
          'getChapter',
          'search',
          'getList',
        ],
        'display': declaration(),
        'settings': [],
        'explore': [],
      };
      validateSourceDescription(description());
      final missing = description()..remove('display');
      expect(() => validateSourceDescription(missing), invalid);
      final d = description();
      ((d['display'] as Map)['capabilities'] as Map).remove('search');
      expect(() => validateSourceDescription(d), invalid);
      final noSearch = description();
      (noSearch['methods'] as List).remove('search');
      ((noSearch['display'] as Map)['capabilities'] as Map).remove('search');
      expect(() => validateSourceDescription(noSearch), invalid);
    },
  );
}
