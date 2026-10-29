import 'explore_fixture.dart';

class CategoryFixture extends ExploreFixture {
  @override
  Future<void> initialize() async {
    categories['alpha'] = [
      {
        'title': '推荐',
        'items': [
          {
            'title': '排行',
            'target': {
              'kind': 'ranking',
              'extra': [1, 'two'],
            },
          },
        ],
      },
      {
        'title': '主题',
        'items': [
          {
            'title': '冒险',
            'target': {'kind': 'tag', 'id': 'adventure'},
          },
        ],
      },
    ];
    categories['beta'] = [
      {
        'title': '主题',
        'items': [
          {
            'title': '爱情',
            'target': {'kind': 'tag', 'id': 'romance'},
          },
        ],
      },
    ];
    await super.initialize();
  }
}
