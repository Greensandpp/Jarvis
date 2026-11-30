import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:private_agent/screens/architecture_demo/architecture_demo_screen.dart';
import 'package:private_agent/screens/architecture_demo/architecture_script.dart';

class _Voice {
  final said = <(String tag, String text)>[];
  var active = 0, maxActive = 0, stops = 0;
  final lineTime = const Duration(milliseconds: 500);
  Future<void> speak(String text, String tag) async {
    active++;
    if (active > maxActive) maxActive = active;
    said.add((tag, text));
    await Future<void>.delayed(lineTime);
    active--;
  }

  Future<void> stop() async => stops++;
}

Future<ArchitectureDemoScreenState> _pump(WidgetTester t, _Voice v,
    {Size size = const Size(412, 915), bool reduced = false, bool autoPlay = true}) async {
  t.view.physicalSize = size * 3;
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(size: size, disableAnimations: reduced,
          padding: const EdgeInsets.only(top: 24, bottom: 48)),
      child: ArchitectureDemoScreen(speak: v.speak, stop: v.stop, autoPlay: autoPlay,
          minStage: const Duration(milliseconds: 800), animation: const Duration(milliseconds: 600)),
    ),
  ));
  await t.pump();
  return t.state<ArchitectureDemoScreenState>(find.byType(ArchitectureDemoScreen));
}

Future<void> _advance(WidgetTester t, Duration d) async {
  final steps = d.inMilliseconds ~/ 50;
  for (var i = 0; i < steps; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('all nine original agents, banner and honest NOT VERIFIED status', (t) async {
    final v = _Voice();
    await _pump(t, v, autoPlay: false);
    expect(find.text('ILLUSTRATIVE DEMO · not live status'), findsOneWidget);
    expect(demoAgents.map((a) => a.code),
        ['ORACLE', 'VECTOR', 'RELAY', 'LEDGER', 'PULSE', 'PILOT', 'SENTINEL', 'NEXUS', 'AEGIS']);
    final list = find.byKey(const ValueKey('arch-steps'));
    for (final a in demoAgents) {
      final row = find.byKey(ValueKey('arch-status-${a.code}'));
      await t.scrollUntilVisible(row, 120, scrollable: find.descendant(of: list, matching: find.byType(Scrollable)));
      expect(find.descendant(of: row, matching: find.text(a.name)), findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('NOT VERIFIED')), findsOneWidget);
      final dot = t.widget<Icon>(find.descendant(of: row, matching: find.byType(Icon)));
      expect(dot.color, Colors.grey, reason: 'never a green status in the demo');
    }
    final note = find.byKey(const ValueKey('arch-status-note'));
    await t.scrollUntilVisible(note, -120, scrollable: find.descendant(of: list, matching: find.byType(Scrollable)));
    expect(find.textContaining('Real connection checks live in Command Center'), findsOneWidget);
    for (final s in ['CONNECTED', 'ONLINE', 'HEALTHY', 'VERIFIED ✓']) {
      expect(find.text(s), findsNothing, reason: s);
    }
  });

  testWidgets('narration runs the eight stages in order with no overlapping lines', (t) async {
    final v = _Voice();
    final s = await _pump(t, v);
    await _advance(t, const Duration(seconds: 12));
    expect(s.done, isTrue);
    expect(s.stage, 7);
    expect(v.said.map((e) => e.$2), demoStages.map((e) => e.en));
    expect(v.said.every((e) => e.$1 == 'en-IN'), isTrue);
    expect(v.maxActive, 1);
    for (var i = 0; i < demoStages.length; i++) {
      expect(s.progressOf(i), 1.0);
    }
  });

  testWidgets('pause stops progress and speech; resume continues', (t) async {
    final v = _Voice();
    final s = await _pump(t, v);
    await _advance(t, const Duration(milliseconds: 1200));
    final stage = s.stage;
    await t.tap(find.byKey(const ValueKey('arch-pause')));
    await t.pump();
    expect(s.paused, isTrue);
    expect(v.stops, greaterThanOrEqualTo(1));
    final frozen = [for (var i = 0; i < demoStages.length; i++) s.progressOf(i)];
    await _advance(t, const Duration(seconds: 3));
    expect(s.stage, stage);
    expect([for (var i = 0; i < demoStages.length; i++) s.progressOf(i)], frozen);
    await t.tap(find.byKey(const ValueKey('arch-resume')));
    await t.pump();
    await _advance(t, const Duration(seconds: 3));
    expect(s.stage, greaterThan(stage));
    await _advance(t, const Duration(seconds: 12));
    expect(s.done, isTrue);
  });

  testWidgets('skip jumps to the output stage and stops speech', (t) async {
    final v = _Voice();
    final s = await _pump(t, v);
    await _advance(t, const Duration(milliseconds: 400));
    await t.tap(find.byKey(const ValueKey('arch-skip')));
    await t.pump();
    expect(s.stage, 7);
    expect(s.done, isTrue);
    expect(v.stops, 1);
    expect(s.progressOf(7), 1.0);
    final before = v.said.length;
    await _advance(t, const Duration(seconds: 3));
    expect(v.said.length, before, reason: 'no narration after skip');
  });

  testWidgets('Tamil toggle narrates in ta-IN', (t) async {
    final v = _Voice();
    await _pump(t, v, autoPlay: false);
    await t.tap(find.byKey(const ValueKey('arch-lang')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('arch-replay')));
    await _advance(t, const Duration(seconds: 2));
    expect(v.said.first, ('ta-IN', demoStages.first.ta));
    await t.tap(find.byKey(const ValueKey('arch-skip')));
    await _advance(t, const Duration(seconds: 1));
  });

  testWidgets('reduced motion shows final frames without running animation', (t) async {
    final v = _Voice();
    final s = await _pump(t, v, reduced: true);
    await t.pump(const Duration(milliseconds: 10));
    expect(s.progressOf(0), 1.0, reason: 'jumped to the final frame');
    await _advance(t, const Duration(seconds: 12));
    expect(s.done, isTrue);
    expect(v.said.length, 8);
  });

  for (final size in [const Size(360, 640), const Size(412, 915), const Size(915, 412), const Size(640, 360)]) {
    testWidgets('no overflow at ${size.width.toInt()}x${size.height.toInt()}', (t) async {
      final v = _Voice();
      final s = await _pump(t, v, size: size);
      await _advance(t, const Duration(seconds: 3));
      expect(t.takeException(), isNull);
      s.skip();
      await t.pump(const Duration(milliseconds: 400));
      expect(t.takeException(), isNull);
    });
  }
}
