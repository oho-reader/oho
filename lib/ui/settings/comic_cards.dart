import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';

class ComicCardSettingsPage extends ConsumerWidget {
  const ComicCardSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(comicCardPreferencesProvider);
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('漫画卡片')),
        body: ListView(
          children: [
            SwitchListTile(
              title: const Text('显示收藏角标'),
              value: settings.showFavoriteBadge,
              onChanged: settings.setShowFavoriteBadge,
            ),
            SwitchListTile(
              title: const Text('显示阅读进度角标'),
              value: settings.showProgressBadge,
              onChanged: settings.setShowProgressBadge,
            ),
            if (settings.errorMessage case final message?)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  message,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
