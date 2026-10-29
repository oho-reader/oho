import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';

class HomeSettingsPage extends ConsumerWidget {
  const HomeSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(homeSettingsModelProvider);
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('首页')),
        body: Column(
          children: [
            if (settings.errorMessage case final message?)
              Padding(padding: const EdgeInsets.all(16), child: Text(message)),
            Expanded(
              child: ReorderableListView.builder(
                padding: const EdgeInsets.all(16),
                buildDefaultDragHandles: false,
                itemCount: settings.order.length,
                onReorderItem: settings.reorder,
                itemBuilder: (context, index) {
                  final card = settings.order[index];
                  return Card.outlined(
                    key: ValueKey(card),
                    child: Column(
                      children: [
                        ListTile(
                          leading: ReorderableDragStartListener(
                            index: index,
                            child: const Tooltip(
                              message: '拖动排序',
                              child: Icon(Icons.drag_handle),
                            ),
                          ),
                          title: Text(card.label),
                          trailing: Semantics(
                            label: '显示${card.label}',
                            child: Switch(
                              value: settings.isVisible(card),
                              onChanged: (value) =>
                                  settings.setVisible(card, value),
                            ),
                          ),
                        ),
                        SwitchListTile(
                          title: const Text('显示缩略图'),
                          value: settings.showsThumbnails(card),
                          onChanged: (value) =>
                              settings.setThumbnails(card, value),
                        ),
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
