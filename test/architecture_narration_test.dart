import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:private_agent/one/architecture.dart';

void main() {
  testWidgets('original architecture intro narrates in stage order, never overlaps, Skip stops speech',
      (tester) async {
    SharedPreferences.setMockInitialValues({'one_architecture_intro_duration_v1': 12});
    final said = <String>[];
    var active = 0, maxActive = 0, stops = 0;
    await tester.pumpWidget(MaterialApp(home: ArchitectureScreen(
      speak: (text, tag) async {
        active++;
        maxActive = active > maxActive ? active : maxActive;
        said.add('$tag|$text');
        await Future<void>.delayed(const Duration(milliseconds: 600));
        active--;
      },
      stopSpeech: () async => stops++,
    )));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
    expect(said, isNotEmpty);
    expect(said.first, 'en-IN|Your request.');
    expect(maxActive, 1, reason: 'one line at a time');
    final order = said.map((s) => stageNarration.indexWhere((n) => s.endsWith(n.$1))).toList();
    expect(order, orderedEquals([...order]..sort()), reason: 'stage order');
    await tester.scrollUntilVisible(find.text('Skip'), 200);
    await tester.tap(find.text('Skip'));
    await tester.pump();
    expect(stops, greaterThanOrEqualTo(1));
    final before = said.length;
    await tester.pump(const Duration(seconds: 3));
    expect(said.length, before, reason: 'no narration after Skip');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  test('every original stage has English and Tamil narration', () {
    expect(stageNarration.length, 12);
    for (final (en, ta) in stageNarration) {
      expect(en.trim(), isNotEmpty);
      expect(RegExp(r'[஀-௿]').hasMatch(ta), isTrue, reason: ta);
    }
  });
}
