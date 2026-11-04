import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/domain/settings.dart';
import 'package:oho/ui/core/feedback/page_error.dart';

class HomeCardSettingsPage extends ConsumerWidget {
  const HomeCardSettingsPage({super.key, required this.card});

  final HomeCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(homePreferencesProvider);
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: Text(card.label)),
        body: settings.errorMessage != null
            ? PageError(
                message: settings.errorMessage!,
                onRetry: () => ref.invalidate(homePreferencesProvider),
              )
            : ListView(
                children: [
                  CheckboxListTile(
                    title: const Text('显示此栏目'),
                    value: settings.isVisible(card),
                    onChanged: (value) {
                      if (value != null) settings.setVisible(card, value);
                    },
                  ),
                  CheckboxListTile(
                    title: const Text('显示缩略图'),
                    value: settings.showsThumbnails(card),
                    onChanged: (value) {
                      if (value != null) settings.setThumbnails(card, value);
                    },
                  ),
                ],
              ),
      ),
    );
  }
}
