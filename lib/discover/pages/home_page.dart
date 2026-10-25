import 'package:flutter/material.dart';

enum HomeDestination {
  search,
  history,
  readLater,
  downloads,
  localComics,
  preferences,
}

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.onOpen});

  final ValueChanged<HomeDestination> onOpen;

  static const _cards = [
    (
      destination: HomeDestination.history,
      title: '历史',
      icon: Icons.history_outlined,
    ),
    (
      destination: HomeDestination.readLater,
      title: '稍后阅读',
      icon: Icons.bookmark_border,
    ),
    (
      destination: HomeDestination.downloads,
      title: '下载',
      icon: Icons.download_outlined,
    ),
    (
      destination: HomeDestination.localComics,
      title: '本地漫画',
      icon: Icons.folder_outlined,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    readOnly: true,
                    showCursor: false,
                    enableInteractiveSelection: false,
                    onTap: () => onOpen(HomeDestination.search),
                    decoration: InputDecoration(
                      hintText: '搜索漫画',
                      prefixIcon: const Icon(Icons.search),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(28),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: '设置',
                  onPressed: () => onOpen(HomeDestination.preferences),
                  icon: const Icon(Icons.settings_outlined),
                ),
              ],
            ),
            const SizedBox(height: 24),
            for (final card in _cards)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Card.outlined(
                  margin: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    leading: Icon(card.icon),
                    title: Text(card.title),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => onOpen(card.destination),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
