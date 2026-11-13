import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/data/providers.dart';
import 'package:oho/ui/core/feedback/page_error.dart';
import 'package:oho/ui/app_theme.dart';
import 'package:oho/ui/core/reorderable_item.dart';

class HomeSettingsPage extends ConsumerWidget {
  const HomeSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(homePreferencesProvider);
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('首页栏目')),
        body: settings.errorMessage != null
            ? PageError(
                message: settings.errorMessage!,
                onRetry: () => ref.invalidate(homePreferencesProvider),
              )
            : Column(
                children: [
                  Expanded(
                    child: ReorderableListView.builder(
                      padding: EdgeInsets.zero,
                      buildDefaultDragHandles: false,
                      proxyDecorator: buildReorderProxy,
                      onReorderStart: reorderStarted,
                      itemCount: settings.order.length,
                      onReorderItem: settings.reorder,
                      itemBuilder: (context, index) {
                        final card = settings.order[index];
                        return ReorderablePressFeedback(
                          key: ValueKey(card),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              ReorderablePressRegion(
                                index: index,
                                child: ListTile(
                                  leading: const Padding(
                                    padding: EdgeInsets.symmetric(vertical: 12),
                                    child: Tooltip(
                                      message: '拖动排序',
                                      triggerMode: TooltipTriggerMode.manual,
                                      child: Icon(Icons.drag_handle),
                                    ),
                                  ),
                                  title: Text(card.label),
                                ),
                              ),
                              SwitchListTile(
                                title: const Text('显示此栏目'),
                                value: settings.isVisible(card),
                                onChanged: (value) =>
                                    settings.setVisible(card, value),
                              ),
                              SwitchListTile(
                                title: const Text('显示缩略图'),
                                value: settings.showsThumbnails(card),
                                onChanged: (value) =>
                                    settings.setThumbnails(card, value),
                              ),
                              if (index < settings.order.length - 1)
                                const Divider(),
                            ],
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
