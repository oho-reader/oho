import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/settings/search_filter_settings_page.dart';
import 'package:oho/ui/settings/search_source_order_page.dart';

class SearchSettingsPage extends StatelessWidget {
  const SearchSettingsPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('搜索')),
    body: ListView(
      children: [
        ListTile(
          title: const Text('搜索源'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const SearchSourceOrderPage(),
            ),
          ),
        ),
        ListTile(
          title: const Text('搜索过滤规则'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const SearchFilterSettingsPage(),
            ),
          ),
        ),
      ],
    ),
  );
}
