import 'package:flutter/material.dart';

import 'ui/editor_page.dart';

void main() => runApp(const FrameStudioApp());

class FrameStudioApp extends StatelessWidget {
  const FrameStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Frame Studio',
      debugShowCheckedModeBanner: false,
      // 深色界面：白色印框在深色背景上更清楚。
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFFE0A050),
        useMaterial3: true,
      ),
      theme: ThemeData(colorSchemeSeed: const Color(0xFFE0A050), useMaterial3: true),
      home: const EditorPage(),
    );
  }
}
