import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oho/app/providers.dart';
import 'package:oho/ui/settings/diagnostics.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

final _packageInfoProvider = FutureProvider<PackageInfo>(
  (ref) => PackageInfo.fromPlatform(),
);

// Related platform implementations share their parent project's entry.
const _projects = <({String name, String url})>[
  (
    name: 'EhTagTranslation',
    url: 'https://github.com/EhTagTranslation/Database',
  ),
  (name: 'Flutter', url: 'https://github.com/flutter/flutter'),
  (
    name: 'cupertino_icons',
    url: 'https://github.com/flutter/packages/tree/main/third_party/packages/cupertino_icons',
  ),
  (name: 'archive', url: 'https://github.com/brendan-duncan/archive'),
  (
    name: 'file_picker',
    url: 'https://github.com/vicajilau/flutter_file_picker',
  ),
  (
    name: 'scrollable_positioned_list',
    url: 'https://github.com/google/flutter.widgets/tree/master/packages/scrollable_positioned_list',
  ),
  (name: 'Drift', url: 'https://github.com/simolus3/drift'),
  (
    name: 'shared_preferences',
    url: 'https://github.com/flutter/packages/tree/main/packages/shared_preferences',
  ),
  (name: 'path', url: 'https://github.com/dart-lang/core/tree/main/pkgs/path'),
  (
    name: 'path_provider',
    url: 'https://github.com/flutter/packages/tree/main/packages/path_provider',
  ),
  (name: 'Riverpod', url: 'https://github.com/rrousselGit/riverpod'),
  (name: 'jsf', url: 'https://github.com/moluopro/jsf'),
  (name: 'Dio', url: 'https://github.com/cfug/dio'),
  (name: 'cookie_jar', url: 'https://github.com/flutterchina/cookie_jar'),
  (name: 'html', url: 'https://github.com/dart-lang/tools/tree/main/pkgs/html'),
  (
    name: 'flutter_secure_storage',
    url: 'https://github.com/mogol/flutter_secure_storage',
  ),
  (
    name: 'connectivity_plus',
    url: 'https://github.com/fluttercommunity/plus_plugins/tree/main/packages/connectivity_plus',
  ),
  (
    name: 'material_ui',
    url: 'https://github.com/flutter/packages/tree/main/packages/material_ui',
  ),
  (
    name: 'dynamic_color',
    url: 'https://github.com/material-foundation/flutter-packages/tree/main/packages/dynamic_color',
  ),
  (name: 'koni_archive', url: 'https://github.com/zenbaku/koni_archive'),
  (name: 'flutter_avif', url: 'https://github.com/yekeskin/flutter_avif'),
  (name: 'koni_jxl', url: 'https://github.com/zenbaku/koni_jxl'),
  (
    name: 'webview_flutter',
    url: 'https://github.com/flutter/packages/tree/main/packages/webview_flutter',
  ),
  (
    name: 'crypto',
    url: 'https://github.com/dart-lang/core/tree/main/pkgs/crypto',
  ),
  (name: 'Pointy Castle', url: 'https://github.com/bcgit/pc-dart'),
  (name: 'image', url: 'https://github.com/brendan-duncan/image'),
  (name: 'gal', url: 'https://github.com/natsuk4ze/gal'),
  (
    name: 'share_plus',
    url: 'https://github.com/fluttercommunity/plus_plugins/tree/main/packages/share_plus',
  ),
  (
    name: 'package_info_plus',
    url: 'https://github.com/fluttercommunity/plus_plugins/tree/main/packages/package_info_plus',
  ),
  (
    name: 'url_launcher',
    url: 'https://github.com/flutter/packages/tree/main/packages/url_launcher',
  ),
];

Future<void> _openRepository(BuildContext context, String url) async {
  try {
    if (await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
      return;
    }
  } catch (_) {
    // Show the same feedback for unavailable browsers and platform failures.
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
      .showSnackBar(const SnackBar(content: Text('无法打开仓库，请稍后重试')));
}

class _AcknowledgementsPage extends StatelessWidget {
  const _AcknowledgementsPage();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('致谢')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Card(
          margin: EdgeInsets.zero,
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final project in _projects)
                ListTile(
                  title: Text(project.name),
                  onTap: () => _openRepository(context, project.url),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class AboutPage extends ConsumerWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final packageInfo = ref.watch(_packageInfoProvider);
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('关于')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 16),
          Center(
            child: Image.asset(
              'assets/images/logo.png',
              width: 120,
              height: 120,
              fit: BoxFit.contain,
              semanticLabel: 'Oho Logo',
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Oho',
            style: textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            packageInfo.when(
              data: (info) => info.version,
              loading: () => '正在读取版本…',
              error: (error, stack) => '版本信息不可用',
            ),
            style: textTheme.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 32),
          const Divider(),
          const SizedBox(height: 16),
          ListTile(
            title: const Text('致谢'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const _AcknowledgementsPage()),
            ),
          ),
          ListTile(
            title: const Text('日志'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => DiagnosticsPage(log: ref.read(appLogProvider)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
