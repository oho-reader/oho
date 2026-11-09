import 'package:material_ui/material_ui.dart';
import 'package:oho/ui/theme.dart';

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
    final label = switch (role) {
      'login' => '登录',
      'logout' => '注销',
      _ => setting['label']! as String,
    };
    final icon = switch (role) {
      'login' => Icons.login,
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
    final destructive = role == 'logout';
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      enabled: onPressed != null,
      onTap: onPressed,
      title: Text(
        label,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
          color: destructive && onPressed != null
              ? Theme.of(context).colorScheme.error
              : null,
        ),
      ),
      trailing: actionLabel != null
          ? FilledButton.tonal(
              style: destructive
                  ? destructiveButtonStyle(context, filled: true)
                  : null,
              onPressed: onPressed,
              child: Text(actionLabel),
            )
          : IconButton(
              style: destructive ? destructiveButtonStyle(context) : null,
              tooltip: label,
              onPressed: onPressed,
              icon: Icon(icon),
            ),
    );
  }
}
