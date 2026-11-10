import 'package:flutter_test/flutter_test.dart';
import 'package:oho/data/repositories/preferences/comment_filters.dart';

import '../../helpers/memory_preferences.dart';

void main() {
  test(
    'normalizes keywords and restores saved additions and removals',
    () async {
      final store = MemoryPreferences();
      final settings = await CommentFilterPreferences.load(store);
      expect(settings.keywords, isEmpty);
      await settings.add(' Spoiler ');
      await settings.add('spoiler');
      await settings.add('  ');
      await settings.add('广告');
      expect(settings.keywords, ['Spoiler', '广告']);
      expect(settings.hides('Contains SPOILER text'), isTrue);
      expect(settings.hides('这里有广告'), isTrue);
      expect(settings.hides('A normal comment'), isFalse);
      await settings.remove(0);
      final restored = await CommentFilterPreferences.load(store);
      expect(restored.keywords, ['广告']);
      expect(restored.hides('spoiler'), isFalse);
      settings.dispose();
      restored.dispose();
    },
  );
}
