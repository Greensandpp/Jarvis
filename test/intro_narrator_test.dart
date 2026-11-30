import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:private_agent/jarvis_v3/intro_narrator.dart';
import 'package:private_agent/jarvis_v3/one_neo_renderer.dart';

void main() {
  test('speaks the owner-approved 1.0.41 lines in order, one at a time, in the reply language', () async {
    final said = <String>[];
    var active = 0, maxActive = 0;
    final n = IntroNarrator(language: 'en', speak: (text, tag) async {
      active++;
      maxActive = active > maxActive ? active : maxActive;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      said.add('$tag|$text');
      active--;
    }, stop: () async {});
    for (final f in ['greeting', 'activation', 'allInit', 'unverified', 'welcome']) {
      n.line(f);
    }
    await n.drained;
    expect(maxActive, 1, reason: 'lines never overlap');
    expect(said.first, 'en-IN|GreenSoil Command Center initializing.');
    expect(said.last, "en-IN|Welcome back, Boss. I'm ready to assist you.");
    expect(n.welcomed, isTrue);
  });

  test('Tamil uses ta-IN; Tanglish uses its own words; unknown fields are ignored', () async {
    final said = <String>[];
    final ta = IntroNarrator(language: 'ta', speak: (t, tag) async => said.add('$tag|$t'), stop: () async {});
    ta.line('welcome');
    ta.line('<script>');
    await ta.drained;
    expect(said, ['ta-IN|மீண்டும் வருக பாஸ். உதவ நான் தயார்.']);
    expect(IntroNarrator.languageFor('tamil'), 'ta');
    expect(IntroNarrator.languageFor('tanglish'), 'tanglish');
    expect(IntroNarrator.languageFor('english'), 'en');
    expect(IntroNarrator.script['tanglish']!['welcome'], 'Welcome back Boss. Unakku help panna naan ready.');
    for (final l in IntroNarrator.script.values) {
      expect(l.keys.toSet().difference(OneNeoRenderer.introFields), isEmpty);
    }
  });

  test('skip cancels: speech is stopped and queued lines are dropped', () async {
    final said = <String>[];
    var stopped = 0;
    final gate = Completer<void>();
    final n = IntroNarrator(language: 'en', speak: (t, _) async {
      await gate.future;
      said.add(t);
    }, stop: () async => stopped++);
    n.line('greeting');
    n.line('activation');
    await n.cancel();
    gate.complete();
    await n.drained;
    n.line('welcome');
    await n.drained;
    expect(stopped, 1);
    expect(said.length, lessThanOrEqualTo(1), reason: 'only the line already playing may complete');
    expect(said, isNot(contains("Welcome back, Boss. I'm ready to assist you.")));
  });
}
