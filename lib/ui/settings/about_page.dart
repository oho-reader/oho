import 'package:material_ui/material_ui.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('关于')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: const [
        SelectableText('本应用使用 EhTagTranslation/Database 及贡献者提供的中文标签翻译数据。'),
      ],
    ),
  );
}
