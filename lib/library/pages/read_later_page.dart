import 'package:flutter/material.dart';

class ReadLaterPage extends StatelessWidget {
  const ReadLaterPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('稍后阅读')),
      body: const Center(child: Text('稍后阅读页面')),
    );
  }
}
