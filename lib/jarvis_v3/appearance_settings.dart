import 'package:flutter/material.dart';

import '../services/jarvis_service.dart';
import '../widgets/jarvis_visual_mode_host.dart';
import 'assistant_activity.dart';
import 'chat_interface_settings.dart';
import 'neon_theme.dart';
import 'reference_avatar_stage.dart';
import 'hologram_theme_store.dart';
import 'jarvis_v3_home.dart';
import 'visual_mode_store.dart';

/// Model selection changes the actual renderer; themes stay in Appearance.
Future<void> showAssistantModeSheet(BuildContext context) async {
  final store = VisualModeStore.instance;
  await store.ensureLoaded();
  if (!context.mounted) return;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(child: ValueListenableBuilder<JarvisVisualMode>(
      valueListenable: store,
      builder: (ctx, current, _) => ListView(
        shrinkWrap: true,
        children: [
          const ListTile(title: Text('ASSISTANT MODEL'), subtitle: Text('Actual renderer · theme is separate')),
          for (final mode in JarvisVisualMode.selectable)
            ListTile(
              key: ValueKey('v3-model-${mode.name}'),
              leading: Icon(mode.icon),
              title: Text(mode.label),
              trailing: !store.useNeo && current == mode ? const Icon(Icons.check) : null,
              onTap: () async {
                await store.select(mode);
                if (ctx.mounted) Navigator.pop(ctx);
              },
            ),
          ListTile(
            key: const ValueKey('v3-model-neo'),
            leading: const Icon(Icons.auto_awesome),
            title: const Text('NEO · 42 original models'),
            subtitle: const Text('Factory: Intelligence Reactor 3D · model studio and saved default'),
            trailing: store.useNeo ? const Icon(Icons.check) : null,
            onTap: () async {
              await store.selectNeo();
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
        ],
      ),
    )),
  );
}

/// Appearance: chat interface, introduction and animation presets.
class AppearanceSettingsScreen extends StatefulWidget {
  const AppearanceSettingsScreen({super.key, this.settings});
  final ChatInterfaceSettings? settings;

  @override
  State<AppearanceSettingsScreen> createState() =>
      _AppearanceSettingsScreenState();
}

class _AppearanceSettingsScreenState extends State<AppearanceSettingsScreen> {
  late final ChatInterfaceSettings s =
      widget.settings ?? ChatInterfaceSettings.instance;
  @override
  void initState() {
    super.initState();
    if (!s.loaded) s.load();
  }

  Widget _section(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
    child: Text(
      t.toUpperCase(),
      style: const TextStyle(
        color: NeonColors.gold,
        letterSpacing: 1.6,
        fontWeight: FontWeight.w700,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Appearance')),
      body: ListenableBuilder(
        listenable: s,
        builder: (context, _) => ListView(
          children: [
            _section('3D hologram theme'),
            ValueListenableBuilder<String>(
              valueListenable: HologramThemeStore.instance,
              builder: (context, current, _) => Wrap(
                children: [
                  for (final theme in HologramThemeStore.themes)
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: ChoiceChip(
                        label: Text(theme.toUpperCase()),
                        selected: current == theme,
                        onSelected: (_) =>
                            HologramThemeStore.instance.select(theme),
                      ),
                    ),
                ],
              ),
            ),
            _section('Rendering quality'),
            ListTile(
              title: const Text('3D quality'),
              subtitle: const Text(
                'Balanced / Battery saver: 30 FPS target. High / Ultra: 60 FPS target.',
              ),
              trailing: DropdownButton<String>(
                value: s.quality,
                items: [
                  for (final q in ChatInterfaceSettings.qualities)
                    DropdownMenuItem(
                      value: q,
                      child: Text(
                        q == 'battery' ? 'BATTERY SAVER' : q.toUpperCase(),
                      ),
                    ),
                ],
                onChanged: (v) => s.update(quality: v),
              ),
            ),
            _section('Chat interface'),
            SwitchListTile(
              key: const ValueKey('set-autohide'),
              title: const Text('Auto-hide conversation'),
              subtitle: const Text(
                'Fades the chat when you are inactive. History is kept.',
              ),
              value: s.autoHide,
              onChanged: (v) => s.update(autoHide: v),
            ),
            ListTile(
              title: const Text('Hide after'),
              trailing: DropdownButton<int>(
                key: const ValueKey('set-delay'),
                value: s.delaySeconds,
                items: [
                  for (final d in ChatInterfaceSettings.delays)
                    DropdownMenuItem(value: d, child: Text('$d seconds')),
                ],
                onChanged: s.autoHide ? (v) => s.update(delaySeconds: v) : null,
              ),
            ),
            SwitchListTile(
              title: const Text('Show chat while speaking'),
              value: s.showWhileSpeaking,
              onChanged: (v) => s.update(showWhileSpeaking: v),
            ),
            ListTile(
              title: const Text('Glow intensity'),
              subtitle: Slider(
                value: s.glow,
                onChanged: (v) => s.update(glow: v),
              ),
            ),
            ListTile(
              title: const Text('Font size'),
              subtitle: Slider(
                value: s.fontScale,
                min: 0.85,
                max: 1.4,
                divisions: 11,
                label: '${(s.fontScale * 100).round()}%',
                onChanged: (v) => s.update(fontScale: v),
              ),
            ),
            ListTile(
              title: const Text('Chat transparency'),
              subtitle: Slider(
                value: 1.1 - s.opacity,
                min: 0.2,
                max: 0.9,
                onChanged: (v) => s.update(opacity: 1.1 - v),
              ),
            ),
            SwitchListTile(
              title: const Text('Save JARVIS conversation on this device'),
              subtitle: const Text(
                'Off keeps the conversation for this session only.',
              ),
              value: s.saveHistory,
              onChanged: (v) => s.update(saveHistory: v),
            ),
            _section('Introduction and motion'),
            SwitchListTile(
              key: const ValueKey('set-intro'),
              title: const Text('Play introduction on launch'),
              value: s.introEnabled,
              onChanged: (v) => s.update(introEnabled: v),
            ),
            SwitchListTile(
              key: const ValueKey('set-intro-sound'),
              title: const Text('Intro voice and boot sound'),
              subtitle: const Text('Spoken welcome in your reply language and the original stage sounds. Off = captions only.'),
              value: s.introSound,
              onChanged: s.introEnabled ? (v) => s.update(introSound: v) : null,
            ),
            ListTile(
              key: const ValueKey('set-replay-intro'),
              leading: const Icon(Icons.replay),
              title: const Text('Replay intro'),
              subtitle: const Text('Returns to Home and plays the original intro now'),
              onTap: () {
                Navigator.of(context).popUntil((r) => r.isFirst);
                JarvisV3Home.replayIntro.value++;
              },
            ),
            SwitchListTile(
              key: const ValueKey('set-reduce-motion'),
              title: const Text('Reduce motion'),
              subtitle: const Text(
                'Still 3D pose, no intro. The system setting is also respected.',
              ),
              value: s.reduceMotion,
              onChanged: (v) => s.update(reduceMotion: v),
            ),
            _section('Assistant mode'),
            ListTile(
              leading: const Icon(Icons.blur_circular),
              title: const Text('Choose assistant mode'),
              subtitle: ValueListenableBuilder<JarvisVisualMode>(
                valueListenable: VisualModeStore.instance,
                builder: (c, m, _) => Text(VisualModeStore.instance.useNeo ? 'NEO · 42 models' : m.label),
              ),
              onTap: () => showAssistantModeSheet(context),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

/// Developer Diagnostics only: renders each production visual in a chosen
/// state so animations can be reviewed. Never connected to the main screen.
class AnimationPreviewScreen extends StatefulWidget {
  const AnimationPreviewScreen({super.key});
  @override
  State<AnimationPreviewScreen> createState() => _AnimationPreviewScreenState();
}

class _AnimationPreviewScreenState extends State<AnimationPreviewScreen> {
  final _state = ValueNotifier(AssistantActivity.idle);
  final _phase = ValueNotifier(JarvisPhase.idle);
  // Serpent, the Serpent prototype and AIRA are excluded from diagnostics by
  // owner decision (30 Nov 2026); only the JARVIS humanoid reference remains.
  final int _which = 0;
  double _level = 0.5;
  int _introKey = 0;

  static JarvisPhase _toPhase(AssistantActivity a) => switch (a) {
    AssistantActivity.listening => JarvisPhase.listening,
    AssistantActivity.thinking ||
    AssistantActivity.processing => JarvisPhase.thinking,
    AssistantActivity.executing => JarvisPhase.executing,
    AssistantActivity.speaking => JarvisPhase.speaking,
    _ => JarvisPhase.idle,
  };

  @override
  void dispose() {
    _state.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Widget view = ReferenceAvatarStage(
        key: ValueKey('preview-$_which-$_introKey'),
        reference: AvatarReference.jarvis,
        activity: _state,
        soundLevel: () => _level,
        playIntro: _introKey > 0,
      );
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: const Text('Animation preview (diagnostics)')),
      body: Column(
        children: [
          Expanded(child: view),
          Wrap(
            spacing: 6,
            children: [
              const ChoiceChip(label: Text('JARVIS'), selected: true),
            ],
          ),
          Wrap(
            spacing: 6,
            children: [
              for (final a in AssistantActivity.values)
                ChoiceChip(
                  key: ValueKey('preview-${a.name}'),
                  label: Text(a.label),
                  selected: _state.value == a,
                  onSelected: (_) => setState(() {
                    _state.value = a;
                    _phase.value = _toPhase(a);
                  }),
                ),
            ],
          ),
          Row(
            children: [
              const SizedBox(width: 16),
              const Text('Level'),
              Expanded(
                child: Slider(
                  value: _level,
                  onChanged: (v) => setState(() => _level = v),
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _introKey++),
                child: const Text('Replay intro'),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }
}
