import 'package:material_ui/material_ui.dart';

import '../search/search_page.dart';

class MainPageActions extends StatelessWidget {
  const MainPageActions({super.key, required this.onOpenSettings});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: '搜索',
        icon: const Icon(Icons.search),
        onPressed: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => const SearchPage())),
      ),
      IconButton(
        tooltip: '设置',
        icon: const Icon(Icons.settings_outlined),
        onPressed: onOpenSettings,
      ),
    ],
  );
}
