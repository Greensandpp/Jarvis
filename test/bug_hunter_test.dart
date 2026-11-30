import 'dart:io';
import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:private_agent/jarvis_v3/intro_narrator.dart';
import 'package:private_agent/jarvis_v3/one_neo_renderer.dart';
import 'package:private_agent/screens/bug_hunter/bug_hunter_screen.dart';
import 'package:private_agent/screens/command_menu.dart';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:private_agent/services/bug_hunter/audit_export.dart';
import 'package:private_agent/services/bug_hunter/system_audit.dart';

Future<ByteData> _fileAsset(String key) async {
  final f = File(key);
  if (!f.existsSync()) throw StateError('missing $key');
  return ByteData.sublistView(Uint8List.fromList(f.readAsBytesSync()));
}

AuditInputs fakeInputs({
  List<String> selectable = const ['core', 'office', 'apex', 'mira'],
  List<String> bus = const ['core', 'office', 'apex', 'mira'],
  PermissionState mic = PermissionState.granted,
  PermissionState notif = PermissionState.granted,
  bool? tts = true,
  Future<ByteData> Function(String key)? loadAsset,
  List<String>? permissionLog,
  List<({String id, String title})>? menu,
}) =>
    AuditInputs(
      loadAsset: loadAsset ?? _fileAsset,
      readPrefs: () async => {'v3_intro_enabled': true},
      permissionStatus: (n) async {
        permissionLog?.add(n);
        return switch (n) {
          'microphone' => mic,
          'notification' => notif,
          _ => PermissionState.denied,
        };
      },
      ttsLanguageAvailable: (_) async => tts,
      selectableModes: selectable,
      visualBusModes: bus,
      currentModel: (neo: true, mode: 'core'),
      introScript: IntroNarrator.script,
      introFields: OneNeoRenderer.introFields,
      chatSettings: (loaded: true, introEnabled: true, introSound: true, reduceMotion: false),
      menu: menu ?? [for (final e in commandMenuEntries) (id: e.id, title: e.title)],
      media: const MediaQueryData(size: Size(412, 915), viewPadding: EdgeInsets.only(top: 36, bottom: 48)),
      appVersion: 'test',
      buildLabel: 'STANDARD BUILD',
    );

Map<String, AuditFinding> byId(List<AuditFinding> f) => {for (final x in f) x.id: x};

void main() {
  test('healthy device: every software-provable check passes, nothing unverifiable passes', () async {
    final f = byId(await SystemAudit(fakeInputs()).run());
    for (final id in ['models.excluded', 'models.current', 'models.stored', 'renderer.manifest',
        'renderer.integrity', 'intro.script', 'intro.settings', 'menu.duplicates', 'settings.readable',
        'permission.microphone', 'permission.notification', 'voice.tts.en-IN', 'voice.tts.ta-IN']) {
      expect(f[id]!.status, AuditStatus.pass, reason: '$id: ${f[id]!.evidence}');
    }
    final unverifiable = SystemAudit.defaultChecks.where((c) => !c.verifiable).map((c) => c.id).toList();
    expect(unverifiable, containsAll(['models.render', 'intro.playback', 'ui.walk', 'ui.insets',
        'ui.keyboard', 'settings.survive_restart', 'permission.background', 'voice.live']));
    for (final id in unverifiable) {
      expect(f[id]!.status, AuditStatus.notTested, reason: id);
    }
    expect(f['ui.insets']!.evidence, contains('3-button navigation'));
  });

  test('a check that cannot be proven by software is downgraded even if it claims PASS', () async {
    final liar = AuditCheck('x.liar', 'Test', 'Claims pass', (c, i) async =>
        AuditFinding(id: c.id, area: c.area, title: c.title, status: AuditStatus.pass, evidence: 'looks fine'),
        verifiable: false);
    final crash = AuditCheck('x.crash', 'Test', 'Throws', (c, i) async => throw StateError('boom'));
    final r = await SystemAudit(fakeInputs(), checks: [liar, crash]).run();
    expect(r[0].status, AuditStatus.notTested);
    expect(r[1].status, AuditStatus.notTested, reason: 'a check that could not run is never a pass');
  });

  test('real failures are reported as FAIL with evidence', () async {
    final f = byId(await SystemAudit(fakeInputs(
      selectable: const ['core', 'aira'],
      bus: const ['core', 'serpent'],
      mic: PermissionState.permanentlyDenied,
      notif: PermissionState.denied,
      tts: false,
      menu: const [(id: 'a', title: 'AI Bug Hunter'), (id: 'a', title: 'AI Bug Hunter')],
    )).run());
    expect(f['models.excluded']!.status, AuditStatus.fail);
    expect(f['models.excluded']!.evidence, contains('aira'));
    expect(f['permission.microphone']!.status, AuditStatus.fail);
    expect(f['permission.microphone']!.evidence, contains('Android Settings'));
    expect(f['permission.notification']!.status, AuditStatus.fail);
    expect(f['voice.tts.ta-IN']!.status, AuditStatus.fail);
    expect(f['menu.duplicates']!.status, AuditStatus.fail);
    expect(f['menu.duplicates']!.evidence, contains('Project Center appears 0 times'));
  });

  test('tampered or missing renderer files fail integrity', () async {
    Future<ByteData> tampered(String key) async =>
        key.endsWith('native.html') ? ByteData(4) : _fileAsset(key);
    final f = byId(await SystemAudit(fakeInputs(loadAsset: tampered)).run());
    expect(f['renderer.integrity']!.status, AuditStatus.fail);
    expect(f['renderer.integrity']!.evidence, contains('native.html (changed)'));
    expect(f['renderer.manifest']!.status, AuditStatus.pass);
  });

  test('audit only reads permission status and has no side-effect calls in its source', () async {
    final log = <String>[];
    await SystemAudit(fakeInputs(permissionLog: log)).run();
    expect(log.toSet(), {'microphone', 'notification', 'ignoreBatteryOptimizations'});
    for (final path in ['lib/services/bug_hunter/system_audit.dart', 'lib/screens/bug_hunter/bug_hunter_screen.dart']) {
      final src = File(path).readAsStringSync();
      for (final banned in ['.request(', 'openAppSettings', 'http.', 'HttpClient', '.speak(',
          'placeOrder', 'sendMessage', 'launchUrl', '.setString(', '.setBool(', '.remove(']) {
        expect(src.contains(banned), isFalse, reason: '$path must not call $banned');
      }
    }
  });

  test('report text has counts, areas and the read-only statement', () async {
    final f = await SystemAudit(fakeInputs()).run();
    final r = auditReport(f, at: DateTime(2026, 11, 30, 9), appVersion: '1.1.0', buildLabel: 'STANDARD BUILD');
    expect(r, contains('PASS '));
    expect(r, contains('NOT TESTED'));
    expect(r, contains('[Renderer]'));
    expect(r, contains('no permission requests, purchases, trades, messages or network calls'));
  });

  test('one Command Center menu: original 1.5.1 routes plus Customization Studio and AI Bug Hunter', () {
    expect(commandMenuEntries.map((e) => e.title), [
      'Home', 'AI Intelligence & Mission Control', 'JARVIS Architecture', 'Trading Center',
      'Personal Assistant', 'ONE Memory & History', 'Project Center', 'Customization Studio',
      'AI Bug Hunter', 'System Settings',
    ]);
    // Entries without a screen are host actions, never dead items.
    expect(commandMenuEntries.where((e) => e.builder == null).map((e) => e.id).toSet(),
        {'home', 'personal-assistant'});
  });

  test('top-right menu registry has exactly one AI Bug Hunter and one Project Center', () {
    final titles = commandMenuEntries.map((e) => e.title).toList();
    expect(titles.where((t) => t == 'AI Bug Hunter').length, 1);
    expect(titles.where((t) => t == 'Project Center').length, 1);
    expect(commandMenuEntries.map((e) => e.id).toSet().length, commandMenuEntries.length);
  });

  testWidgets('menu opens AI Bug Hunter and one tap runs the audit', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final entries = [
      for (final e in commandMenuEntries)
        e.id == 'bug-hunter'
            ? CommandMenuEntry(id: e.id, title: e.title, subtitle: e.subtitle, icon: e.icon,
                builder: (_) => BugHunterScreen(inputs: (_) async => fakeInputs()))
            : e,
    ];
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (ctx) => Scaffold(
      body: ListView(children: commandMenuTiles(ctx, actions: const {}, entries: entries)),
    ))));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('command-menu-bug-hunter')), findsOneWidget);
    expect(find.byKey(const ValueKey('command-menu-project-center')), findsOneWidget);
    expect(find.text('AI Bug Hunter'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('command-menu-bug-hunter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('command-menu-bug-hunter')));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('bug-hunter-run')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bug-hunter-summary')), findsOneWidget);
    expect(find.textContaining('FAIL 0'), findsOneWidget);
    expect(find.byKey(const ValueKey('bug-hunter-share')), findsOneWidget);
  });

  test('QA bundle: six files from real results, redacted, NOT TESTED never becomes PASS', () {
    final findings = [
      const AuditFinding(id: 'models.excluded', area: 'Models', title: 'Excluded models', status: AuditStatus.pass, evidence: 'ok'),
      const AuditFinding(id: 'renderer.integrity', area: 'Renderer', title: 'Renderer hashes', status: AuditStatus.fail,
          evidence: 'native.html mismatch; owner a.b@example.com key AIzaSyA1234567890123456789012345'),
      const AuditFinding(id: 'menu.duplicates', area: 'Navigation', title: 'Menu duplicates', status: AuditStatus.pass, evidence: 'none'),
      const AuditFinding(id: 'ui.walk', area: 'Screens', title: 'Every screen', status: AuditStatus.notTested, evidence: 'needs a person'),
    ];
    final files = auditBundleFiles(findings, at: DateTime.utc(2026, 11, 30, 12), appVersion: '1.1.0', buildLabel: 'qa');
    expect(files.keys.toSet(), {'QA-Summary.txt', 'Bug-Report.json', 'Missing-Features.txt',
        'Duplicate-Options.txt', 'Error-Logs.txt', 'Recommended-Fixes.txt'});
    final all = files.values.join('\n');
    expect(all, isNot(contains('example.com')));
    expect(all, isNot(contains('AIzaSy')));
    final json = jsonDecode(files['Bug-Report.json']!) as Map;
    final byId = {for (final f in json['findings'] as List) f['test_id']: f};
    expect(byId['ui.walk']['result'], 'NOT TESTED');
    expect(byId['renderer.integrity']['severity'], 'high');
    expect(files['Missing-Features.txt'], contains('renderer.integrity'));
    expect(files['Missing-Features.txt'], contains('ui.walk'));
    expect(files['Duplicate-Options.txt'], contains('PASS [menu.duplicates]'));
    final zip = ZipDecoder().decodeBytes(auditBundleZip(files));
    expect(zip.files.map((f) => f.name).toSet(), files.keys.toSet());
  });

  test('PAPER evidence: recorded results only; unknown is NOT TESTED, a failure is FAIL', () async {
    Future<AuditStatus> run(List<({String endpoint, String state, String detail})> e) async {
      final base = fakeInputs();
      final inputs = AuditInputs(loadAsset: base.loadAsset, readPrefs: base.readPrefs,
          permissionStatus: base.permissionStatus, ttsLanguageAvailable: base.ttsLanguageAvailable,
          selectableModes: base.selectableModes, visualBusModes: base.visualBusModes,
          currentModel: base.currentModel, introScript: base.introScript, introFields: base.introFields,
          chatSettings: base.chatSettings, menu: base.menu, media: base.media,
          appVersion: base.appVersion, buildLabel: base.buildLabel, paperEvidence: e);
      final f = await SystemAudit(inputs).run();
      return f.firstWhere((x) => x.id == 'paper.evidence').status;
    }
    expect(await run(const []), AuditStatus.notTested);
    expect(await run([(endpoint: 'status', state: 'UNKNOWN', detail: 'No verified response.')]), AuditStatus.notTested);
    expect(await run([(endpoint: 'status', state: 'PASS', detail: 'ok'), (endpoint: 'ledger', state: 'FAIL', detail: 'auth')]),
        AuditStatus.fail);
    expect(await run([(endpoint: 'status', state: 'PASS', detail: 'ok')]), AuditStatus.pass);
  });
}
