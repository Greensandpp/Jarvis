import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../jarvis_v3/one_neo_renderer.dart';
import '../services/settings_service.dart';
import '../services/voice_service.dart';
import '../screens/brain/one_read_only_workspace.dart';
import 'local_debate.dart';
import 'system_check.dart';

const providers = [
  'ChatGPT',
  'Claude',
  'Codex',
  'Gemini',
  'Grok',
  'Android local AI',
  'PC Ollama',
];
const agents = <String, String>{
  'AI Analyst': 'Research and reasoning',
  'Indicator Agent': 'Read-only signal and missed-setup audit',
  'Bot Agent': 'Read-only PAPER monitoring',
  'Telegram Agent': 'Observed ENTRY and EXIT delivery',
  'Market Agent': 'Recorded index data and market analysis',
  'Ledger Agent': 'Capital and net P&L reconciliation',
  'Risk Agent': 'Risk assessment and veto',
  'Data Agent': 'Freshness, consistency and provenance',
  'Security Agent': 'Owner permissions and security veto',
  'News Agent': 'Current sources and provenance',
  'Memory Agent': 'Approved recall and context',
  'Voice Agent': 'Multilingual speech recognition and playback',
  'Device Agent': 'Authorized device actions',
  'QA Agent': 'Independent testing',
  'Repair Agent': 'Permitted fixes and revalidation',
  'Backup Agent': 'Backup and restore integrity',
};
const _paperNodes = {
  'Bot Agent': 'status',
  'Market Agent': 'market',
  'Ledger Agent': 'ledger',
  'Risk Agent': 'risk',
};
const debateRoles = [
  'Bull Agent',
  'Bear Agent',
  'No Trade Agent',
  'Market Agent',
  'Indicator Agent',
  'Data Agent',
  'Risk Agent',
  'AI Analyst',
];
final _stages = <(String, String, List<String>)>[
  ('Owner request', 'YOU', ['JARVIS']),
  ('Intent and language', 'JARVIS', ['Central Intelligence Core']),
  (
    'Provider selection and approved recall',
    'Central Intelligence Core',
    ['Mission Control', 'ONE Master Memory'],
  ),
  ('Provider shortlist', 'Mission Control', ['Android local AI', 'PC Ollama']),
  (
    'Task split',
    'Task router',
    [
      'AI Analyst',
      'Indicator Agent',
      'Data Agent',
      'Market Agent',
      'Risk Agent',
    ],
  ),
  (
    'Debate · ${debateRoles.length} example participants',
    'Debate',
    debateRoles,
  ),
  ('Quality check', 'Debate', ['Validation']),
  ('Example fault and bounded repair', 'Validation', ['Repair Agent']),
  ('Return for validation', 'Repair Agent', ['Validation']),
  ('Independent arbitration', 'Validation', ['Independent Arbiter']),
  (
    'Approved output and handoff',
    'Independent Arbiter',
    ['Final output', 'ONE Master Memory'],
  ),
  ('Return to owner', 'Final output', ['YOU']),
];

/// Short spoken titles for the 12 stages (English, Tamil), in stage order.
const stageNarration = <(String, String)>[
  ('Your request.', 'உங்கள் கோரிக்கை.'),
  ('JARVIS reads intent and language.', 'ஜார்விஸ் நோக்கத்தையும் மொழியையும் புரிந்துகொள்கிறது.'),
  ('Core selects a provider and recalls approved memory.', 'கோர் வழங்குநரைத் தேர்ந்து அனுமதித்த நினைவை எடுக்கிறது.'),
  ('Mission Control shortlists providers.', 'மிஷன் கண்ட்ரோல் வழங்குநர்களைத் தேர்கிறது.'),
  ('The task is split across agents.', 'பணி ஏஜென்ட்களுக்குப் பிரிக்கப்படுகிறது.'),
  ('Specialists debate.', 'நிபுணர்கள் விவாதிக்கிறார்கள்.'),
  ('Quality check.', 'தரச் சோதனை.'),
  ('A fault is found and repaired.', 'பிழை கண்டறிந்து சரிசெய்யப்படுகிறது.'),
  ('Returned for validation.', 'மீண்டும் சரிபார்ப்புக்கு அனுப்பப்படுகிறது.'),
  ('Independent arbitration.', 'சுயாதீன நடுவர் முடிவு.'),
  ('Approved output is saved.', 'அனுமதிக்கப்பட்ட முடிவு சேமிக்கப்படுகிறது.'),
  ('Back to you.', 'மீண்டும் உங்களிடம்.'),
];

class ArchitectureScreen extends StatefulWidget {
  const ArchitectureScreen({super.key, this.speak, this.stopSpeech});

  /// Narration hooks (tests inject fakes; production uses the one voice queue).
  final Future<void> Function(String text, String languageTag)? speak;
  final Future<void> Function()? stopSpeech;

  @override
  State<ArchitectureScreen> createState() => _ArchitectureScreenState();
}

class _ArchitectureScreenState extends State<ArchitectureScreen>
    with SingleTickerProviderStateMixin {
  static const _seenKey = 'one_architecture_intro_seen_v1';
  static const _durationKey = 'one_architecture_intro_duration_v1';
  late final AnimationController _clock;
  Timer? _expiry;
  int _seconds = 19;
  bool _preview = false;
  bool _paused = false;
  bool _fullscreen = false;
  static const _muteKey = 'one_architecture_narration_muted_v1';
  bool _muted = false;
  bool _speaking = false;
  int _spokenStage = -1;

  bool get _tamil => SettingsService.instance.replyLanguage == 'tamil';

  Future<void> _say(String text) => (widget.speak ??
      (t, tag) => VoiceService.instance.speakIn(t, languageTag: tag, neuralVoice: '', female: true))(
      text, _tamil ? 'ta-IN' : 'en-IN');

  Future<void> _stopSpeech() => (widget.stopSpeech ?? VoiceService.instance.stopSpeaking)();

  /// One line per stage, never overlapping: if the previous line is still
  /// playing, this stage's line is skipped rather than queued or cut.
  void _narrate() {
    if (!_preview || _muted || _paused) return;
    final index = (_clock.value * _stages.length).floor().clamp(0, _stages.length - 1);
    if (index == _spokenStage) return;
    _spokenStage = index;
    if (_speaking || index >= stageNarration.length) return;
    final (en, ta) = stageNarration[index];
    _speaking = true;
    _say(_tamil ? ta : en).whenComplete(() => _speaking = false);
  }

  @override
  void initState() {
    super.initState();
    _clock =
        AnimationController(vsync: this, duration: const Duration(seconds: 19))
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed) _finish();
          })
          ..addListener(_narrate);
    _expiry = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted && !_preview) setState(() {});
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _seconds = (prefs.getInt(_durationKey) ?? 19).clamp(12, 30);
      _muted = prefs.getBool(_muteKey) ?? false;
    });
    if (prefs.getBool(_seenKey) != true &&
        !MediaQuery.disableAnimationsOf(context))
      _replay();
  }

  void _replay() {
    final reduced = MediaQuery.disableAnimationsOf(context);
    _clock.duration = Duration(seconds: _seconds);
    _clock.value = 0;
    _spokenStage = -1;
    setState(() {
      _preview = true;
      _paused = reduced;
    });
    if (!reduced) _clock.forward();
  }

  void _finish() {
    _clock.stop();
    unawaited(_stopSpeech());
    setState(() => _preview = false);
    unawaited(
      SharedPreferences.getInstance()
          .then((p) => p.setBool(_seenKey, true))
          .then<void>((_) {}),
    );
  }

  @override
  void dispose() {
    if (_preview) unawaited(_stopSpeech());
    _expiry?.cancel();
    _clock.dispose();
    super.dispose();
  }

  CheckResult? _evidence(String name) => _paperNodes[name] == null
      ? null
      : OneSystemCheck.instance.paperResult(_paperNodes[name]!);

  void _details(String name, bool demo) {
    final evidence = demo ? null : _evidence(name);
    final description =
        agents[name] ??
        (providers.contains(name)
            ? 'Provider connection unverified. Availability depends on configuration.'
            : 'Select a confirmed source to verify this connection.');
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: Theme.of(context).textTheme.headlineSmall),
              Text(description),
              const SizedBox(height: 12),
              Text(demo ? 'DEMO' : evidence?.state.label ?? 'UNKNOWN'),
              if (evidence != null) Text(evidence.detail),
              if (evidence?.at != null)
                Text(evidence!.at!.toUtc().toIso8601String()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _node(String name, bool demo) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(0, 47),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      side: BorderSide(
        color: demo
            ? Colors.cyanAccent
            : switch (_evidence(name)?.state) {
                CheckState.pass => Colors.tealAccent,
                CheckState.fail => Colors.redAccent,
                _ => Colors.blueGrey,
              },
      ),
    ),
    onPressed: () => _details(name, demo),
    child: Text(
      name,
      maxLines: 2,
      textAlign: TextAlign.center,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 12),
    ),
  );

  Widget _map(
    String from,
    List<String> to, {
    double? progress,
    bool demo = false,
  }) {
    final height = (to.length * 54 + 24).clamp(155, 460).toDouble();
    return SizedBox(
      height: height,
      child: InteractiveViewer(
        minScale: .75,
        maxScale: 2.5,
        boundaryMargin: const EdgeInsets.all(20),
        constrained: false,
        child: SizedBox(
          width: 326,
          height: height,
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(painter: _Routes(to.length, demo, progress)),
              ),
              Positioned(
                left: 0,
                top: height / 2 - 24,
                width: 126,
                child: _node(from, demo),
              ),
              for (var i = 0; i < to.length; i++)
                Positioned(
                  left: 168,
                  width: 158,
                  top: height * (i + .5) / to.length - 24,
                  child: _node(to[i], demo),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _demo() => AnimatedBuilder(
    animation: _clock,
    builder: (context, _) {
      final position = _clock.value * _stages.length;
      final index = position.floor().clamp(0, _stages.length - 1);
      final (label, from, to) = _stages[index];
      final reduced = MediaQuery.disableAnimationsOf(context);
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'DEMO · ${index + 1} / ${_stages.length}',
            style: const TextStyle(color: Colors.amber),
          ),
          Text(label, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: _clock.value,
            semanticsLabel: 'Demo progress',
          ),
          _map(
            from,
            to,
            progress: reduced ? null : position - index,
            demo: true,
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!reduced)
                OutlinedButton(
                  onPressed: () {
                    setState(() => _paused = !_paused);
                    if (_paused) {
                      unawaited(_stopSpeech());
                      _clock.stop();
                    } else {
                      _clock.forward();
                    }
                  },
                  child: Text(_paused ? 'Resume' : 'Pause'),
                ),
              if (_paused && index + 1 < _stages.length)
                OutlinedButton(
                  onPressed: () =>
                      _clock.value = (index + 1.01) / _stages.length,
                  child: const Text('Next stage'),
                ),
              OutlinedButton.icon(
                key: const ValueKey('architecture-mute'),
                onPressed: () {
                  setState(() => _muted = !_muted);
                  if (_muted) unawaited(_stopSpeech());
                  unawaited(SharedPreferences.getInstance().then((p) => p.setBool(_muteKey, _muted)));
                },
                icon: Icon(_muted ? Icons.volume_off : Icons.volume_up),
                label: Text(_muted ? 'Voice off' : 'Voice on'),
              ),
              FilledButton(onPressed: _finish, child: const Text('Skip')),
            ],
          ),
        ],
      );
    },
  );

  Widget _live() => ListenableBuilder(
    listenable: OneSystemCheck.instance,
    builder: (context, _) => ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Connection map',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const Text(
          'Tap a node for evidence. Recorded PAPER checks expire after 75 seconds.',
        ),
        _map('Central Intelligence Core', [
          'JARVIS',
          'Mission Control',
          'ONE Master Memory',
          'Task router',
          'Final output',
        ]),
        for (final (label, names) in [
          ('AI providers', providers),
          ('Functional agents', agents.keys.toList()),
          (
            'Debate and validation',
            [
              ...debateRoles,
              'Validation',
              'Repair and retry',
              'Independent Arbiter',
            ],
          ),
        ])
          ExpansionTile(
            title: Text(label),
            children: [
              for (final name in names)
                ListTile(
                  title: Text(name),
                  subtitle: Text(_evidence(name)?.state.label ?? 'UNKNOWN'),
                  onTap: () => _details(name, false),
                ),
            ],
          ),
        OutlinedButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const LocalDebateScreen()),
          ),
          child: const Text('Local design debate'),
        ),
        OutlinedButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const OneReadOnlyWorkspace(),
            ),
          ),
          child: const Text('Recorded agent evidence'),
        ),
        OutlinedButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                appBar: AppBar(title: const Text('Original Command Center')),
                body: const OneNeoRenderer(command: true),
              ),
            ),
          ),
          child: const Text('Original animated Command Center'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: _fullscreen
        ? null
        : AppBar(title: const Text('JARVIS Architecture')),
    body: SafeArea(
      child: Column(
        children: [
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!_preview)
                TextButton(
                  onPressed: _replay,
                  child: const Text('Replay intro'),
                ),
              if (!_preview)
                PopupMenuButton<int>(
                  tooltip: 'Intro duration',
                  onSelected: (duration) async {
                    setState(() => _seconds = duration);
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setInt(_durationKey, duration);
                  },
                  initialValue: _seconds,
                  itemBuilder: (_) => [
                    for (final n in [12, 19, 30])
                      PopupMenuItem(value: n, child: Text('$n seconds')),
                  ],
                  child: const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text('Intro duration'),
                  ),
                ),
              IconButton(
                tooltip: _fullscreen ? 'Exit fullscreen' : 'Fullscreen',
                onPressed: () => setState(() => _fullscreen = !_fullscreen),
                icon: Icon(
                  _fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
                ),
              ),
            ],
          ),
          Expanded(child: _preview ? _demo() : _live()),
        ],
      ),
    ),
  );
}

class _Routes extends CustomPainter {
  const _Routes(this.count, this.demo, this.progress);
  final int count;
  final bool demo;
  final double? progress;

  @override
  void paint(Canvas canvas, Size size) {
    final color = demo ? Colors.cyanAccent : Colors.blueGrey;
    final start = Offset(126, size.height / 2);
    for (var i = 0; i < count; i++) {
      final end = Offset(168, size.height * (i + .5) / count);
      final edge = Path()
        ..moveTo(start.dx, start.dy)
        ..cubicTo(149, start.dy, 148, end.dy, end.dx, end.dy);
      canvas.drawPath(
        edge,
        Paint()
          ..color = color.withValues(alpha: .7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
      canvas.drawLine(end - const Offset(5, 4), end, Paint()..color = color);
      canvas.drawLine(end - const Offset(5, -4), end, Paint()..color = color);
      if (progress case final p?) {
        final metric = edge.computeMetrics().first;
        final point = metric.getTangentForOffset(metric.length * p)?.position;
        if (point != null) {
          canvas.drawCircle(
            point,
            7,
            Paint()
              ..color = color
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
          );
          canvas.drawCircle(point, 2.5, Paint()..color = Colors.white);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_Routes oldDelegate) =>
      count != oldDelegate.count ||
      demo != oldDelegate.demo ||
      progress != oldDelegate.progress;
}
