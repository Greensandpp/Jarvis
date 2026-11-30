import 'dart:async';

import 'package:flutter/material.dart';

import '../../jarvis_v3/neon_theme.dart';
import '../../services/voice_service.dart';
import 'architecture_painter.dart';
import 'architecture_script.dart';

typedef DemoSpeak = Future<void> Function(String text, String languageTag);
typedef DemoStop = Future<void> Function();

/// Illustrative animation of how JARVIS works: user, Central Intelligence
/// Core, branching connections, sequential specialist deployment, routing,
/// debate and rebuttal, neutral arbiter and output. It performs no checks and
/// never shows a live status; real connection checks live in Command Center.
class ArchitectureDemoScreen extends StatefulWidget {
  const ArchitectureDemoScreen({super.key, this.speak, this.stop, this.autoPlay = true,
      this.minStage = const Duration(milliseconds: 2600),
      this.animation = const Duration(milliseconds: 2200)});

  /// Narration; defaults to the device voice through [VoiceService].
  final DemoSpeak? speak;
  final DemoStop? stop;
  final bool autoPlay;

  /// Each stage lasts at least this long, or as long as its line.
  final Duration minStage;
  final Duration animation;

  @override
  State<ArchitectureDemoScreen> createState() => ArchitectureDemoScreenState();
}

class ArchitectureDemoScreenState extends State<ArchitectureDemoScreen> with TickerProviderStateMixin {
  late final List<AnimationController> _c = [
    for (var i = 0; i < demoStages.length; i++) AnimationController(vsync: this, duration: widget.animation),
  ];
  late final Listenable _repaint = Listenable.merge(_c);
  final _stepKeys = [for (var i = 0; i < demoStages.length; i++) GlobalKey()];
  final _scroll = ScrollController();

  int _stage = 0;
  int _gen = 0;
  bool _paused = false;
  bool _running = false;
  bool _done = false;
  bool _tamil = false;
  bool _muted = false;
  bool _reduced = false;
  Completer<void>? _resume;
  final _timers = <Timer, Completer<void>>{};

  Future<void> _delay(Duration d) {
    final done = Completer<void>();
    late final Timer t;
    t = Timer(d, () {
      _timers.remove(t);
      done.complete();
    });
    _timers[t] = done;
    return done.future;
  }

  void _cancelTimers() {
    for (final e in _timers.entries.toList()) {
      e.key.cancel();
      if (!e.value.isCompleted) e.value.complete();
    }
    _timers.clear();
  }

  @visibleForTesting
  int get stage => _stage;
  @visibleForTesting
  bool get done => _done;
  @visibleForTesting
  bool get paused => _paused;
  @visibleForTesting
  double progressOf(int i) => _c[i].value;

  DemoSpeak get _speak => widget.speak ??
      (text, tag) => VoiceService.instance.speakIn(text, languageTag: tag, neuralVoice: '', female: true);
  DemoStop get _stopSpeech => widget.stop ?? VoiceService.instance.stopSpeaking;

  @override
  void initState() {
    super.initState();
    if (widget.autoPlay) WidgetsBinding.instance.addPostFrameCallback((_) => play());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  }

  /// Starts (or restarts) from the first stage.
  void play() {
    if (!mounted) return;
    _gen++;
    _cancelTimers();
    for (final c in _c) {
      c.stop();
      c.value = 0;
    }
    setState(() {
      _stage = 0;
      _paused = false;
      _done = false;
    });
    _resume?.complete();
    _resume = null;
    unawaited(_run(_gen));
  }

  Future<void> _run(int gen) async {
    _running = true;
    try {
      for (var i = 0; i < demoStages.length; i++) {
        if (gen != _gen || !mounted) return;
        setState(() => _stage = i);
        _scrollTo(i);
        await _playStage(i, gen);
      }
      if (gen == _gen && mounted) setState(() => _done = true);
    } finally {
      if (gen == _gen) _running = false;
    }
  }

  Future<void> _playStage(int i, int gen) async {
    final c = _c[i];
    var spoke = false;
    var first = true;
    while (true) {
      if (gen != _gen || !mounted) return;
      if (_paused) {
        await (_resume ??= Completer<void>()).future;
        continue;
      }
      final waits = <Future<void>>[];
      if (!spoke) {
        spoke = true;
        if (!_muted) {
          final s = demoStages[i];
          waits.add(_speak(_tamil ? s.ta : s.en, _tamil ? 'ta-IN' : 'en-IN').catchError((Object _) {}));
        }
      }
      if (_reduced) {
        c.value = 1; // final frame of this stage, no running animation
      } else {
        waits.add(c.forward().orCancel.catchError((Object _) {}));
      }
      if (first) {
        first = false;
        waits.add(_delay(widget.minStage));
      }
      await Future.wait(waits);
      if (gen != _gen || !mounted) return;
      if (_paused) continue;
      if (c.value >= 1) return;
    }
  }

  void _scrollTo(int i) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _stepKeys[i].currentContext;
      if (ctx != null && mounted) {
        Scrollable.ensureVisible(ctx, duration: _reduced ? Duration.zero : const Duration(milliseconds: 350),
            alignment: .3);
      }
    });
  }

  void pause() {
    if (_paused || _done) return;
    for (final c in _c) {
      c.stop(canceled: false);
    }
    unawaited(_stopSpeech());
    setState(() => _paused = true);
  }

  void resume() {
    if (!_paused) return;
    setState(() => _paused = false);
    final r = _resume;
    _resume = null;
    r?.complete();
    if (!_running && !_done) unawaited(_run(++_gen));
  }

  void skip() {
    _gen++;
    _cancelTimers();
    unawaited(_stopSpeech());
    for (final c in _c) {
      c.stop();
      c.value = 1;
    }
    final r = _resume;
    _resume = null;
    r?.complete();
    setState(() {
      _paused = false;
      _stage = demoStages.length - 1;
      _done = true;
    });
    _scrollTo(_stage);
  }

  @override
  void dispose() {
    _gen++;
    _cancelTimers();
    unawaited(_stopSpeech().catchError((Object _) {}));
    final r = _resume;
    _resume = null;
    r?.complete();
    for (final c in _c) {
      c.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  Widget _controls() => Wrap(
        spacing: 6,
        runSpacing: 4,
        alignment: WrapAlignment.center,
        children: [
          if (_paused)
            FilledButton.tonalIcon(key: const ValueKey('arch-resume'), onPressed: resume,
                icon: const Icon(Icons.play_arrow), label: const Text('Resume'))
          else
            FilledButton.tonalIcon(key: const ValueKey('arch-pause'), onPressed: _done ? null : pause,
                icon: const Icon(Icons.pause), label: const Text('Pause')),
          OutlinedButton.icon(key: const ValueKey('arch-skip'), onPressed: _done ? null : skip,
              icon: const Icon(Icons.skip_next), label: const Text('Skip')),
          OutlinedButton.icon(key: const ValueKey('arch-replay'), onPressed: play,
              icon: const Icon(Icons.replay), label: const Text('Replay')),
          OutlinedButton(key: const ValueKey('arch-lang'),
              onPressed: () => setState(() => _tamil = !_tamil),
              child: Text(_tamil ? 'தமிழ் → English' : 'English → தமிழ்')),
          IconButton(key: const ValueKey('arch-mute'), tooltip: _muted ? 'Unmute narration' : 'Mute narration',
              onPressed: () {
                setState(() => _muted = !_muted);
                if (_muted) unawaited(_stopSpeech());
              },
              icon: Icon(_muted ? Icons.volume_off : Icons.volume_up)),
        ],
      );

  List<Widget> _steps() => [
        for (var i = 0; i < demoStages.length; i++)
          Container(
            key: _stepKeys[i],
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
            decoration: BoxDecoration(
              color: i == _stage ? const Color(0xFF07343B) : const Color(0xFF06161B),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: i == _stage ? NeonColors.cyan : const Color(0xFF1C3A40)),
            ),
            child: ListTile(
              key: ValueKey('arch-step-$i'),
              dense: true,
              selected: i == _stage,
              leading: CircleAvatar(radius: 13, backgroundColor: i <= _stage ? NeonColors.cyan : const Color(0xFF1C3A40),
                  child: Text('${i + 1}', style: const TextStyle(fontSize: 12, color: Colors.black))),
              title: Text(_tamil ? demoStages[i].titleTa : demoStages[i].title,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              subtitle: Text(_tamil ? demoStages[i].ta : demoStages[i].en, style: const TextStyle(color: Colors.white70)),
            ),
          ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 2),
          child: Text('Actual status', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Text('This demo performs no checks. Real connection checks live in Command Center.',
              key: ValueKey('arch-status-note'), style: TextStyle(color: Colors.white70)),
        ),
        for (final a in demoAgents)
          ListTile(
            key: ValueKey('arch-status-${a.code}'),
            dense: true,
            leading: const Icon(Icons.circle, size: 12, color: Colors.grey),
            title: Text(a.name, style: const TextStyle(color: Colors.white)),
            subtitle: Text(a.code, style: const TextStyle(color: Colors.white54)),
            trailing: const Text('NOT VERIFIED', style: TextStyle(color: Colors.grey, fontWeight: FontWeight.w700)),
          ),
        const SizedBox(height: 16),
      ];

  @override
  Widget build(BuildContext context) {
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    final canvas = RepaintBoundary(
      child: CustomPaint(
        key: const ValueKey('arch-canvas'),
        painter: ArchitecturePainter(
          progress: () => [for (final c in _c) c.value],
          landscape: landscape,
          repaint: _repaint,
        ),
        size: Size.infinite,
      ),
    );
    final list = ListView(controller: _scroll, key: const ValueKey('arch-steps'), children: _steps());
    return Scaffold(
      backgroundColor: NeonColors.background,
      appBar: AppBar(title: const Text('Agent architecture'), backgroundColor: Colors.black, foregroundColor: Colors.white),
      body: SafeArea(
        child: Column(children: [
          Container(
            key: const ValueKey('arch-banner'),
            width: double.infinity,
            color: const Color(0xFF3A2A00),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: const Text('ILLUSTRATIVE DEMO · not live status', textAlign: TextAlign.center,
                style: TextStyle(color: NeonColors.gold, fontWeight: FontWeight.w800, letterSpacing: 1)),
          ),
          Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: _controls()),
          Expanded(
            child: landscape
                ? Row(children: [Expanded(flex: 3, child: canvas), Expanded(flex: 2, child: list)])
                : Column(children: [Expanded(flex: 5, child: canvas), Expanded(flex: 4, child: list)]),
          ),
        ]),
      ),
    );
  }
}
