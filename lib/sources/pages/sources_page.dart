import 'package:flutter/material.dart';

class SourcesPage extends StatelessWidget {
  const SourcesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('书源')),
      body: const Center(child: Text('书源页面')),
    );
  }
}
