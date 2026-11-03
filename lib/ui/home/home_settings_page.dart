import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import 'home_card_settings_page.dart';
import '../shared/page_error.dart';

class HomeSettingsPage extends ConsumerWidget {
  const HomeSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(homeSettingsModelProvider);
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('首页')),
        body: settings.errorMessage != null
            ? PageError(
                message: settings.errorMessage!,
                onRetry: () => ref.invalidate(homeSettingsModelProvider),
              )
            : Column(
                children: [
                  Expanded(
                    child: ReorderableListView.builder(
                      padding: EdgeInsets.zero,
                      buildDefaultDragHandles: false,
                      itemCount: settings.order.length,
                      onReorderItem: settings.reorder,
                      itemBuilder: (context, index) {
                        final card = settings.order[index];
                        return ListTile(
                          key: ValueKey(card),
                          leading: ReorderableDragStartListener(
                            index: index,
                            child: const Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: Tooltip(
                                message: '拖动排序',
                                child: Icon(Icons.drag_handle),
                              ),
                            ),
                          ),
                          title: Text(card.label),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => HomeCardSettingsPage(card: card),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
