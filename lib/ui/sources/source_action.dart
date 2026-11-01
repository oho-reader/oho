import 'package:material_ui/material_ui.dart';

/// Source-declared actions share one row style; authentication has fixed labels.
class SourceAction extends StatelessWidget {
  const SourceAction({
    super.key,
    required this.setting,
    required this.onPressed,
  });

  final Map<String, Object?> setting;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final role = setting['role'];
    final loggedIn = setting['loggedIn'] == true;
    final label = switch (role) {
      'login' => loggedIn ? '重新登录' : '登录',
      'logout' => '注销',
      _ => setting['label']! as String,
    };
    final icon = switch (role) {
      'login' => loggedIn ? Icons.refresh : Icons.login,
      'logout' => Icons.logout,
      _ => switch (setting['icon']) {
        'refresh' => Icons.refresh,
        'check' => Icons.check,
        'login' => Icons.login,
        'logout' => Icons.logout,
        'play' => Icons.play_arrow_rounded,
        _ => Icons.chevron_right,
      },
    };
    final actionLabel = setting['actionLabel'] as String?;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      enabled: onPressed != null,
      onTap: onPressed,
      title: Text(label, style: Theme.of(context).textTheme.bodyLarge),
      subtitle: role == 'login' && loggedIn ? const Text('点击此处如果登录已过期') : null,
      trailing: actionLabel != null
          ? FilledButton.tonal(onPressed: onPressed, child: Text(actionLabel))
          : IconButton(tooltip: label, onPressed: onPressed, icon: Icon(icon)),
    );
  }
}
