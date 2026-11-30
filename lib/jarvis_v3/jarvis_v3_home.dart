import '../one/brief_location.dart';
import 'dart:async';
import 'package:flutter/material.dart';

import '../services/jarvis_service.dart';
import '../services/settings_service.dart';
import '../services/task_executor.dart';
import '../services/voice_service.dart';
import '../services/local_brain/local_brain_service.dart';
import '../widgets/jarvis_visual_mode_host.dart';
import '../widgets/jarvis_hud_widget.dart';
import '../widgets/jarvis_local_visuals.dart';
import '../widgets/agent_office_view.dart';
import '../services/agent_office/agent_office.dart';
import 'assistant_activity.dart';
import 'chat_auto_hide.dart';
import 'chat_interface_settings.dart';
import 'conversation_store.dart';
import 'neon_conversation.dart';
import 'neon_dock.dart';
import 'neon_theme.dart';
import 'visual_mode_store.dart';
import 'intro_narrator.dart';
import 'one_neo_renderer.dart';
import 'reference_avatar_stage.dart';

/// Everything the main screen reads from, or sends to, the real services.
/// Tests pass doubles; production uses [JarvisV3Bindings.live].
class JarvisV3Bindings {
  JarvisV3Bindings({
    required this.source,
    required this.activitySignals,
    required this.conversationSignals,
    required this.soundLevel,
    required this.toggleMic,
    required this.onCommand,
    required this.aiVerified,
    required this.aiErrorKind,
    required this.standbyMic,
    this.localAiReady,
    this.cancelThinking,
  });

  factory JarvisV3Bindings.live({required ValueChanged<String> onCommand}) {
    final j = JarvisService.instance;
    final v = VoiceService.instance;
    final e = TaskExecutor.instance;
    final s = SettingsService.instance;
    final live = JarvisVisualModeHostState.sharedLive();
    final local = LocalBrainService.instance;
    unawaited(local.initialize());
    JarvisPhase voicePhase() => live.active
        ? (live.modelSpeaking ? JarvisPhase.speaking : JarvisPhase.listening)
        : j.phase;
    bool micTransitioning = false;
    return JarvisV3Bindings(
      source: Listenable.merge([j, v.listeningNotifier, v.isSpeaking, v.completedSpeech, e, s, live, local]),
      activitySignals: () => ActivitySignals(
        phase: voicePhase(),
        completedSerial: v.completedSpeech.value,
        micCapturing: live.active ? !live.muted : v.listeningNotifier.value,
        executorRunning: e.isBusy,
        chatBusy: e.isChatBusy,
        aiConfigured: local.ready || s.apiKey.isNotEmpty || s.provider == 'ollama',
        errorStatus: j.statusMessage.startsWith('AI ERROR'),
      ),
      conversationSignals: () => ConversationSignals(
        phase: voicePhase(),
        userText: live.active ? live.lastHeard : j.lastUserSpeech,
        jarvisText: live.active ? live.lastSaid : j.lastJarvisSpeech,
        status: live.active ? 'LIVE · FREE-ONLY · ₹0' : j.statusMessage,
        awaitingConfirmation: j.isAwaitingProactiveConfirmation,
      ),
      soundLevel: () => live.active ? live.level : j.soundLevel.clamp(0.0, 1.0),
      toggleMic: () async {
        if (micTransitioning) return;
        micTransitioning = true;
        try {
          // A tap on an active Live session stops it; it must not start a
          // second manual recognizer as part of the same tap.
          if (live.active) {
            await live.stop();
            return;
          }
          if (e.isChatBusy) return;
          await live.stop();
          await j.toggleListening();
        } finally {
          micTransitioning = false;
        }
      },
      cancelThinking: j.abortTask,
      onCommand: (text) async { await live.stop(); onCommand(text); },
      aiVerified: () => local.ready || s.aiVerified,
      localAiReady: () => local.ready,
      aiErrorKind: () => local.ready ? '' : s.aiLastErrorKind,
      standbyMic: () =>
          v.listeningNotifier.value && j.phase == JarvisPhase.idle,
    );
  }

  final Listenable source;
  final ActivitySignals Function() activitySignals;
  final ConversationSignals Function() conversationSignals;
  final double Function() soundLevel;
  final Future<void> Function() toggleMic;
  final ValueChanged<String> onCommand;
  final Future<void> Function()? cancelThinking;
  final bool Function() aiVerified;
  final bool Function()? localAiReady;
  final String Function() aiErrorKind;

  /// The recogniser is on in wake-word standby although nothing is shown as
  /// LISTENING; the header says so rather than hiding an open microphone.
  final bool Function() standbyMic;
}

/// Small status shown in the header, derived only from real state.
({String label, Color color}) headerStatus({
  required AssistantActivity activity,
  required bool aiVerified,
  required String aiErrorKind,
  required bool standbyMic,
  bool localAi = false,
}) {
  switch (activity) {
    case AssistantActivity.disconnected:
      return (label: 'CONFIGURATION MISSING', color: NeonColors.amber);
    case AssistantActivity.error:
      return (label: 'ERROR', color: NeonColors.error);
    case AssistantActivity.idle:
      if (aiErrorKind.isNotEmpty) {
        final label = switch (aiErrorKind) {
          'auth' => 'AUTH REQUIRED',
          'noKey' => 'CONFIGURATION MISSING',
          'dns' || 'connect' || 'timeout' => 'OFFLINE',
          _ => 'ERROR · ${aiErrorKind.toUpperCase()}',
        };
        return (label: label, color: NeonColors.error);
      }
      final base = localAi ? 'LOCAL AI · OFFLINE' : aiVerified ? 'CONNECTED' : 'NOT VERIFIED';
      return (
        label: standbyMic ? '$base · MIC STANDBY' : base,
        color: aiVerified ? const Color(0xFF5CFF9D) : NeonColors.amber,
      );
    case AssistantActivity.listening:
      return (label: 'LISTENING', color: NeonColors.cyan);
    default:
      return (label: activity.label, color: NeonColors.gold);
  }
}

class JarvisV3Home extends StatefulWidget {
  const JarvisV3Home({
    super.key,
    required this.bindings,
    required this.onOpenMenu,
    required this.onOpenSettings,
    this.onLongPressTitle,
    this.settings,
    this.playIntro,
    this.modeStore,
  });

  final JarvisV3Bindings bindings;
  final VoidCallback onOpenMenu;
  final VoidCallback onOpenSettings;
  final VoidCallback? onLongPressTitle;
  final ChatInterfaceSettings? settings;

  /// Defaults to "once per app launch, when enabled".
  final bool? playIntro;
  final VisualModeStore? modeStore;

  static bool _introPlayedThisLaunch = false;

  /// Bumped by Appearance -> Replay intro; Home plays the intro again.
  static final replayIntro = ValueNotifier<int>(0);

  @override
  State<JarvisV3Home> createState() => JarvisV3HomeState();
}

class JarvisV3HomeState extends State<JarvisV3Home>
    with WidgetsBindingObserver {
  late final ChatInterfaceSettings _settings;
  late final VisualModeStore _modes;
  late final AssistantActivityEngine activity;
  late final ConversationStore conversation;
  late final ChatAutoHideController autoHide;
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  late bool _introRunning;
  IntroNarrator? _narrator;
  Timer? _introGuard;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_refreshBriefLocation());
    });
    _settings = widget.settings ?? ChatInterfaceSettings.instance;
    _modes = widget.modeStore ?? VisualModeStore.instance;
    final b = widget.bindings;
    activity = AssistantActivityEngine(
      source: b.source,
      read: b.activitySignals,
    );
    conversation = ConversationStore(
      source: b.source,
      read: b.conversationSignals,
      persist: () => _settings.saveHistory,
    );
    autoHide = ChatAutoHideController(
      enabled: _settings.autoHide,
      delay: _settings.delay,
      showWhileSpeaking: _settings.showWhileSpeaking,
    );
    activity.addListener(_onActivity);
    conversation.addListener(_onConversation);
    _settings.addListener(_onSettings);
    _introRunning =
        widget.playIntro ??
        (_settings.introEnabled &&
            !_settings.reduceMotion &&
            !JarvisV3Home._introPlayedThisLaunch);
    JarvisV3Home._introPlayedThisLaunch = true;
    if (!_settings.loaded) _settings.load();
    conversation.load();
    _modes.ensureLoaded();
    JarvisV3Home.replayIntro.addListener(_replayIntro);
    if (_introRunning) _beginIntro();
    autoHide.setActivity(activity.value);
    didChangeMetrics();
    autoHide.reveal();
  }

  void _onActivity() => autoHide.setActivity(activity.value);

  // The original cinematic intro (Command Center Intro sequencer, 1.0.41
  // script) runs in the embedded renderer over every model; this host speaks
  // its lines in one native queue.
  void _beginIntro() {
    _narrator?.cancel();
    _narrator = IntroNarrator(
        language: IntroNarrator.languageFor(SettingsService.instance.replyLanguage));
    _introGuard?.cancel();
    // Never hold the owner on a renderer that stalls without reporting.
    _introGuard = Timer(const Duration(seconds: 40), skipIntro);
  }

  void _replayIntro() {
    if (!mounted) return;
    _beginIntro();
    setState(() => _introRunning = true);
  }

  void _onIntroLine(String field) {
    if (_settings.introSound) _narrator?.line(field);
  }

  /// Natural end lets the welcome line finish; a skip before it stops speech.
  void _onIntroDone() {
    final n = _narrator;
    if (n != null && !n.welcomed) unawaited(n.cancel());
    _introGuard?.cancel();
    if (mounted && _introRunning) setState(() => _introRunning = false);
  }

  int _seen = 0;
  void _onConversation() {
    if (conversation.hasPendingNotice) {
      autoHide.hold(ChatHold.pendingNotice);
    } else {
      autoHide.release(ChatHold.pendingNotice);
    }
    final n = conversation.entries.length;
    if (n != _seen || conversation.liveTranscript.isNotEmpty) {
      _seen = n;
      autoHide.reveal();
    }
  }

  void _onSettings() => autoHide.configure(
    enabled: _settings.autoHide,
    delay: _settings.delay,
    showWhileSpeaking: _settings.showWhileSpeaking,
  );

  bool _keyboardWasOpen = false;

  @override
  void didChangeMetrics() {
    // The keyboard is visible while the bottom view inset is non-zero.
    final views = WidgetsBinding.instance.platformDispatcher.views;
    if (views.isEmpty) return;
    final open = views.first.viewInsets.bottom > 0;
    if (open) {
      autoHide.hold(ChatHold.keyboard);
    } else {
      autoHide.release(ChatHold.keyboard);
      if (_keyboardWasOpen && _focus.hasFocus) _focus.unfocus();
    }
    _keyboardWasOpen = open;
  }

  void _send() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _input.clear();
    _focus.unfocus();
    autoHide.reveal();
    widget.bindings.onCommand(text);
  }

  Future<void> openHistory() async {
    autoHide.hold(ChatHold.historyOpen);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            ConversationHistoryScreen(store: conversation, settings: _settings),
      ),
    );
    if (mounted) autoHide.release(ChatHold.historyOpen);
  }

  void skipIntro() {
    unawaited(VoiceService.instance.stopEffect());
    unawaited(_narrator?.cancel());
    _introGuard?.cancel();
    if (mounted) setState(() => _introRunning = false);
  }

  @override
  void dispose() {
    unawaited(VoiceService.instance.stopEffect());
    WidgetsBinding.instance.removeObserver(this);
    activity.removeListener(_onActivity);
    conversation.removeListener(_onConversation);
    _settings.removeListener(_onSettings);
    JarvisV3Home.replayIntro.removeListener(_replayIntro);
    _introGuard?.cancel();
    unawaited(_narrator?.cancel());
    activity.dispose();
    conversation.dispose();
    autoHide.dispose();
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _refreshBriefLocation() async {
    try {
      await BriefLocationService.instance.refresh();
    } catch (_) {
      // The Daily Brief exposes the location status and manual controls.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshBriefLocation());
    } else {
      unawaited(VoiceService.instance.stopEffect());
    }
  }

  bool get _reduceMotion =>
      _settings.reduceMotion ||
      (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  // Mount only the selected original visual, never a second input dock.
  // JARVIS Core is the original HUD (cyan/golden energy core and humanoid
  // hologram). Excluded values (AIRA, Serpent) can never be selected; they
  // resolve to the same HUD if an old preference ever reaches here.
  Widget _visual(JarvisVisualMode mode) => switch (mode) {
    JarvisVisualMode.core ||
    JarvisVisualMode.aira ||
    JarvisVisualMode.serpent =>
      // The original HUD has no reduced-motion switch of its own; stopping
      // its tickers honours the owner's Reduce Motion setting.
      TickerMode(enabled: !_reduceMotion, child: const JarvisHudWidget()),
    JarvisVisualMode.goldenCore => TickerMode(enabled: !_reduceMotion,
        child: const JarvisHudWidget(sphere: true, lockGold: true)),
    JarvisVisualMode.multicolourCore => TickerMode(enabled: !_reduceMotion,
        child: const JarvisHudWidget(sphere: true)),
    JarvisVisualMode.goldenHumanoid => ReferenceAvatarStage(
        reference: AvatarReference.jarvis, activity: activity,
        soundLevel: widget.bindings.soundLevel, reduceMotion: _reduceMotion),
    JarvisVisualMode.office => AgentOfficeView(
      controller: AgentOfficeController.instance,
      localTask: () {
        final e = TaskExecutor.instance;
        return (goal: e.currentGoal ?? '', state: e.state.name, step: e.step);
      },
      localTaskListenable: TaskExecutor.instance),
    JarvisVisualMode.apex => const JarvisLocalVisual(apex: true),
    JarvisVisualMode.mira => const JarvisLocalVisual(apex: false),
  };

  @override
  Widget build(BuildContext context) {
    final b = widget.bindings;
    return Material(
      color: NeonColors.background,
      child: ValueListenableBuilder<JarvisVisualMode>(
        valueListenable: _modes,
        builder: (context, mode, _) => Stack(
          fit: StackFit.expand,
          children: [
            // Centre: the selected assistant model, fullscreen.
            Positioned.fill(
              top: _modes.useNeo ? MediaQuery.paddingOf(context).top + 56 : 0,
              bottom: _modes.useNeo ? MediaQuery.paddingOf(context).bottom + 62 : 0,
              child: KeyedSubtree(
                key: ValueKey(_modes.useNeo ? 'neo' : mode.name),
                child: _modes.useNeo
                    ? OneNeoRenderer(activity: activity)
                    : _visual(mode),
              ),
            ),
            // Soft vignette so the header and dock read cleanly over the scene.
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0xCC000000),
                      Color(0x00000000),
                      Color(0x00000000),
                      Color(0xE6000000),
                    ],
                    stops: [0, 0.16, 0.6, 1],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: Column(
                children: [
                  SafeArea(bottom: false, child: _header()),
                  Expanded(
                    child: ListenableBuilder(
                      listenable: Listenable.merge([
                        conversation,
                        autoHide,
                        _settings,
                      ]),
                      builder: (context, _) => Align(
                        alignment: Alignment.bottomCenter,
                        child: FractionallySizedBox(
                          widthFactor: 1,
                          heightFactor: 0.32,
                          child: Column(
                            children: [
                              if (conversation.hasPendingNotice)
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton(
                                    key: const ValueKey('v3-ack-notice'),
                                    onPressed: () {
                                      conversation.acknowledgeAll();
                                      activity.acknowledgeError();
                                    },
                                    child: const Text(
                                      'Dismiss',
                                      style: TextStyle(color: NeonColors.gold),
                                    ),
                                  ),
                                ),
                              Expanded(
                                child: NeonConversationPanel(
                                  entries: conversation.entries,
                                  liveTranscript: conversation.liveTranscript,
                                  visible: autoHide.visible,
                                  settings: _settings,
                                  scrollController: _scroll,
                                  reduceMotion: _reduceMotion,
                                  onScrollActive: (on) => on
                                      ? autoHide.hold(ChatHold.scrolling)
                                      : autoHide.release(ChatHold.scrolling),
                                  onTap: autoHide.reveal,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  ValueListenableBuilder<AssistantActivity>(
                    valueListenable: activity,
                    builder: (context, a, _) =>
                      b.cancelThinking != null &&
                        (a == AssistantActivity.thinking || a == AssistantActivity.processing)
                      ? TextButton.icon(
                          onPressed: b.cancelThinking,
                          icon: const Icon(Icons.close),
                          label: const Text('Cancel thinking'),
                        )
                      : const SizedBox.shrink(),
                  ),
                  SafeArea(
                    top: false,
                    child: ValueListenableBuilder<AssistantActivity>(
                      valueListenable: activity,
                      builder: (context, a, _) => NeonInputDock(
                        controller: _input,
                        focusNode: _focus,
                        activity: a,
                        micActive: a == AssistantActivity.listening,
                        glow: _settings.glow,
                        onSend: _send,
                        onMicrophone: () {
                          autoHide.reveal();
                          b.toggleMic();
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Full-screen original intro above header and dock; its own
            // original Skip control is the only Skip.
            if (_introRunning)
              Positioned.fill(
                child: ColoredBox(
                  key: const ValueKey('v3-intro'),
                  color: Colors.black,
                  child: OneNeoRenderer(
                    intro: IntroNarrator.languageFor(SettingsService.instance.replyLanguage),
                    introSound: _settings.introSound,
                    onIntroLine: _onIntroLine,
                    onIntroDone: _onIntroDone,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final b = widget.bindings;
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('v3-menu'),
            tooltip: 'Menu',
            icon: const Icon(Icons.menu_rounded, color: NeonColors.gold),
            onPressed: widget.onOpenMenu,
          ),
          Expanded(
            child: GestureDetector(
              onLongPress: widget.onLongPressTitle,
              onTap: openHistory,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const JarvisWordmark(size: 21),
                  const SizedBox(height: 2),
                  ListenableBuilder(
                    listenable: Listenable.merge([activity, b.source]),
                    builder: (context, _) {
                      final st = headerStatus(
                        activity: activity.value,
                        aiVerified: b.aiVerified(),
                        aiErrorKind: b.aiErrorKind(),
                        standbyMic: b.standbyMic(),
                        localAi: b.localAiReady?.call() ?? false,
                      );
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: st.color,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(color: st.color, blurRadius: 6),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              st.label,
                              key: const ValueKey('v3-status'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: st.color.withValues(alpha: 0.9),
                                fontSize: 10,
                                letterSpacing: 1.4,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('v3-settings'),
            tooltip: 'Customization Studio',
            icon: const Icon(Icons.tune, color: NeonColors.gold),
            onPressed: widget.onOpenSettings,
          ),
        ],
      ),
    );
  }
}

/// Full conversation history (opened from the title or the menu).
class ConversationHistoryScreen extends StatelessWidget {
  const ConversationHistoryScreen({
    super.key,
    required this.store,
    required this.settings,
  });
  final ConversationStore store;
  final ChatInterfaceSettings settings;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: NeonColors.background,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: NeonColors.gold,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Conversation'),
          // The same model line as Settings, Diagnostics and Control Center.
          ListenableBuilder(
            listenable: SettingsService.instance,
            builder: (c, _) => Text(
              'AI model: ${SettingsService.instance.modelLabel}',
              key: const ValueKey('chat-model'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Clear conversation',
          icon: const Icon(Icons.delete_outline),
          onPressed: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Clear the conversation?'),
                content: const Text(
                  'This removes the saved JARVIS conversation from this device.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('Clear'),
                  ),
                ],
              ),
            );
            if (ok == true) await store.clear();
          },
        ),
      ],
    ),
    body: ListenableBuilder(
      listenable: store,
      builder: (context, _) => store.entries.isEmpty
          ? const Center(
              child: Text(
                'No conversation yet.',
                style: TextStyle(color: Colors.white60),
              ),
            )
          : ListView.builder(
              key: const ValueKey('v3-history-list'),
              padding: const EdgeInsets.all(14),
              itemCount: store.entries.length,
              itemBuilder: (c, i) {
                final e = store.entries[i];
                return NeonMessageBubble(
                  role: e.role,
                  text: e.text,
                  kind: e.kind,
                  settings: settings,
                );
              },
            ),
    ),
  );
}
