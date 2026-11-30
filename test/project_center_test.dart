// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:private_agent/brain/memory_backup.dart';
import 'package:private_agent/models/task_history_entry.dart';
import 'package:private_agent/screens/project_center/project_center_screen.dart';
import 'package:private_agent/services/project_center/project_store.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('ProjectStore', () {
    test('create persists and survives a restart (fresh store, same storage)', () async {
      final a = ProjectStore();
      await a.load();
      final p = await a.create('  Gold alerts ', goal: 'Morning 9:45 voice brief');
      await a.update(p.id, notes: 'Check MCX first');
      final b = ProjectStore();
      await b.load();
      expect(b.projects.single.name, 'Gold alerts');
      expect(b.projects.single.goal, 'Morning 9:45 voice brief');
      expect(b.projects.single.notes, 'Check MCX first');
      expect(() => b.create('   '), throwsArgumentError);
    });

    test('resume brings the reopened project to the top', () async {
      var now = DateTime(2026, 11, 30, 9);
      final s = ProjectStore(clock: () => now);
      await s.load();
      final first = await s.create('First');
      now = now.add(const Duration(minutes: 1));
      await s.create('Second');
      expect(s.projects.first.name, 'Second');
      now = now.add(const Duration(minutes: 1));
      await s.open(first.id);
      expect(s.projects.first.name, 'First');
      expect(s.projects.first.lastOpenedAt, now);
    });

    test('encrypted backup restores into a clean install; wrong passphrase and memory backups are refused', () async {
      final a = ProjectStore();
      await a.load();
      await a.create('Silver tracker', goal: 'Weekly');
      final backup = a.exportEncrypted('correct horse', iterations: 1000);
      expect(backup, isNot(contains('Silver tracker')), reason: 'project text is encrypted');

      SharedPreferences.setMockInitialValues({});
      final b = ProjectStore();
      await b.load();
      expect(b.projects, isEmpty);
      await expectLater(b.importEncrypted(backup, 'wrong pass'), throwsA(isA<BackupException>()));
      expect(await b.importEncrypted(backup, 'correct horse'), 1);
      expect(b.projects.single.name, 'Silver tracker');
      expect(await b.importEncrypted(backup, 'correct horse'), 0, reason: 'restoring twice adds nothing');

      final memory = encryptBackup('{"facts":[]}', 'correct horse', iterations: 1000);
      await expectLater(b.importEncrypted(memory, 'correct horse'), throwsA(isA<BackupException>()));
    });
  });

  group('Project Center screen', () {
    Future<void> pump(WidgetTester t, ProjectStore s, {List<TaskHistoryEntry> sessions = const []}) async {
      await t.pumpWidget(MaterialApp(home: ProjectCenterScreen(store: s, recentSessions: () => sessions)));
      await t.runAsync(() => s.ensureLoaded());
      await t.pumpAndSettle();
    }

    testWidgets('empty state explains and creates; project persists after rebuild and resumes', (tester) async {
      final store = ProjectStore();
      await pump(tester, store);
      expect(find.byKey(const ValueKey('project-center-empty')), findsOneWidget);
      expect(find.text('No projects yet'), findsOneWidget);
      expect(find.byKey(const ValueKey('project-center-no-sessions')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('project-center-create-first')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('project-dialog-field')), 'Tamil news brief');
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('project-dialog-ok')));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      // Creating opens the project straight away (resume).
      expect(find.byKey(const ValueKey('project-notes')), findsOneWidget);
      await tester.runAsync(() async {
        await tester.enterText(find.byKey(const ValueKey('project-notes')), 'Sources: Dinamalar, BBC Tamil');
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Tamil news brief'), findsOneWidget);

      // Cold restart: new widget tree and a fresh store reading the same storage.
      await tester.pumpWidget(const SizedBox());
      final reloaded = ProjectStore();
      await pump(tester, reloaded);
      expect(find.byKey(const ValueKey('project-center-empty')), findsNothing);
      expect(find.text('Tamil news brief'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.text('Tamil news brief'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      final notes = tester.widget<TextField>(find.byKey(const ValueKey('project-notes')));
      expect(notes.controller!.text, 'Sources: Dinamalar, BBC Tamil');
    });

    testWidgets('recent JARVIS sessions are listed for reopening', (tester) async {
      final s = ProjectStore();
      await pump(tester, s, sessions: [
        TaskHistoryEntry(id: 's1', goal: 'Set alarm 5 AM', status: TaskStatus.success, steps: 2,
            startedAt: DateTime.now().subtract(const Duration(hours: 2))),
      ]);
      expect(find.byKey(const ValueKey('session-s1')), findsOneWidget);
      expect(find.textContaining('success · 2 steps'), findsOneWidget);
    });
  });
}
