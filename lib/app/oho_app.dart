import 'package:flutter/material.dart';

import 'app_shell.dart';

class OhoApp extends StatelessWidget {
  const OhoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: AppShell(),
    );
  }
}
