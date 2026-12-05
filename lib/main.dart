import 'package:flutter/material.dart';

import 'ui/editor_page.dart';

void main() => runApp(const FrameStudioApp());

class FrameStudioApp extends StatelessWidget {
  const FrameStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Frame Studio',
      theme: ThemeData(colorSchemeSeed: Colors.blueGrey, useMaterial3: true),
      home: const EditorPage(),
    );
  }
}
