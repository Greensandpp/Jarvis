import 'package:flutter/material.dart';

import '../jarvis_v3/appearance_settings.dart';
import '../jarvis_v3/one_neo_renderer.dart';
import '../jarvis_v3/visual_mode_store.dart';

class OneCustomizationStudio extends StatelessWidget {
  const OneCustomizationStudio({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Customization Studio'),
      actions: [
        PopupMenuButton<String>(
          tooltip: 'More customization',
          onSelected: (choice) {
            if (choice == 'native') {
              showAssistantModeSheet(context);
            } else {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const AppearanceSettingsScreen(),
                ),
              );
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(
              value: 'native',
              child: Text('Assistant model family'),
            ),
            PopupMenuItem(
              value: 'appearance',
              child: Text('Chat, intro and animation settings'),
            ),
          ],
        ),
      ],
    ),
    body: const OneNeoRenderer(studio: true),
    bottomNavigationBar: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: FilledButton(
          onPressed: () async {
            await VisualModeStore.instance.selectNeo();
            if (context.mounted) Navigator.of(context).pop();
          },
          child: const Text('Use NEO on Home'),
        ),
      ),
    ),
  );
}
