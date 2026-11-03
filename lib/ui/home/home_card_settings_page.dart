import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../models/home/home.dart';
import '../shared/page_error.dart';

class HomeCardSettingsPage extends ConsumerWidget {
  const HomeCardSettingsPage({super.key, required this.card});

  final HomeCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(homeSettingsModelProvider);
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: Text(card.label)),
        body: settings.errorMessage != null
            ? PageError(
                message: settings.errorMessage!,
                onRetry: () => ref.invalidate(homeSettingsModelProvider),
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
