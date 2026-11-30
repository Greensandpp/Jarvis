import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';

/// Result of one audit check.
enum AuditStatus { pass, fail, notTested }

extension AuditStatusLabel on AuditStatus {
  String get label => switch (this) {
        AuditStatus.pass => 'PASS',
        AuditStatus.fail => 'FAIL',
        AuditStatus.notTested => 'NOT TESTED',
      };
}

@immutable
class AuditFinding {
  const AuditFinding({
    required this.id,
    required this.area,
    required this.title,
    required this.status,
    required this.evidence,
  });

  final String id;
  final String area;
  final String title;
  final AuditStatus status;
  final String evidence;
}

/// A permission's current state as reported by Android. Read-only.
enum PermissionState { granted, denied, permanentlyDenied, restricted, limited, provisional, unknown }

/// Everything the audit reads, injected so tests can run without a device.
/// Every reader is read-only: no reader may request a permission, write
/// storage, speak, send a message, place an order or reach the network.
class AuditInputs {
  AuditInputs({
    required this.loadAsset,
    required this.readPrefs,
    required this.permissionStatus,
    required this.ttsLanguageAvailable,
    required this.selectableModes,
    required this.visualBusModes,
    required this.currentModel,
    required this.introScript,
    required this.introFields,
    required this.chatSettings,
    required this.menu,
    required this.media,
    required this.appVersion,
    required this.buildLabel,
    this.paperEvidence = const [],
  });

  /// Loads a bundled asset (rootBundle.load in production).
  final Future<ByteData> Function(String key) loadAsset;

  /// Snapshot of stored preferences (key -> value), read-only.
  final Future<Map<String, Object?>> Function() readPrefs;

  /// Current status of a named permission. MUST NOT request it.
  final Future<PermissionState> Function(String name) permissionStatus;

  /// Whether the device TTS reports the language (query only, never speaks).
  final Future<bool?> Function(String languageTag) ttsLanguageAvailable;

  final List<String> selectableModes;
  final List<String> visualBusModes;

  /// e.g. ('neo', null) or ('native', 'apex').
  final ({bool neo, String mode}) currentModel;

  final Map<String, Map<String, String>> introScript;
  final Set<String> introFields;

  /// Loaded flag plus the visible intro/motion values.
  final ({bool loaded, bool introEnabled, bool introSound, bool reduceMotion}) chatSettings;

  /// (id, title) of every entry in the top-right menu registry.
  final List<({String id, String title})> menu;

  /// MediaQuery at audit time (insets, gesture insets, keyboard).
  final MediaQueryData? media;

  final String appVersion;
  final String buildLabel;

  /// PAPER read-only evidence already recorded by the Trading Center check
  /// (state PASS / FAIL / UNKNOWN / NOT CONFIGURED). Read only; the audit never
  /// refreshes it, because that would be a network call.
  final List<({String endpoint, String state, String detail})> paperEvidence;
}

typedef AuditProbe = Future<AuditFinding> Function(AuditCheck c, AuditInputs i);

/// One check plus whether it can be proven by software alone. A check that
/// cannot be proven without a person looking, listening or touching is
/// [verifiable] = false and can never report PASS.
class AuditCheck {
  const AuditCheck(this.id, this.area, this.title, this.run, {this.verifiable = true});
  final String id;
  final String area;
  final String title;
  final bool verifiable;
  final AuditProbe run;
}

AuditFinding _f(AuditCheck c, AuditStatus s, String evidence) =>
    AuditFinding(id: c.id, area: c.area, title: c.title, status: s, evidence: evidence);

const _excludedModels = {'aira', 'serpent'};

/// The Full System Audit. Read-only by construction: see [AuditInputs].
class SystemAudit {
  SystemAudit(this.inputs, {List<AuditCheck>? checks}) : checks = checks ?? defaultChecks;
  final AuditInputs inputs;
  final List<AuditCheck> checks;

  Future<List<AuditFinding>> run() async {
    final out = <AuditFinding>[];
    for (final c in checks) {
      AuditFinding r;
      try {
        r = await c.run(c, inputs);
      } catch (e) {
        r = AuditFinding(id: c.id, area: c.area, title: c.title,
            status: AuditStatus.notTested,
            evidence: 'Check could not run on this device (${e.runtimeType}).');
      }
      if (!c.verifiable && r.status == AuditStatus.pass) {
        r = AuditFinding(id: r.id, area: r.area, title: r.title,
            status: AuditStatus.notTested,
            evidence: '${r.evidence} Needs a person to confirm on the phone.');
      }
      out.add(r);
    }
    return out;
  }

  static final List<AuditCheck> defaultChecks = [
    // ---- Models and switchers ----
    AuditCheck('models.excluded', 'Models', 'Excluded models are not selectable', (c, i) async {
      final leaked = i.selectableModes.where(_excludedModels.contains).toList();
      final busLeaked = i.visualBusModes.where(_excludedModels.contains).toList();
      final ok = leaked.isEmpty && busLeaked.isEmpty;
      return _f(c, ok ? AuditStatus.pass : AuditStatus.fail,
          'Switcher: ${i.selectableModes.join(", ")}. Voice/brain: ${i.visualBusModes.join(", ")}.'
          '${ok ? "" : " Still reachable: ${{...leaked, ...busLeaked}.join(", ")}."}');
    }),
    AuditCheck('models.current', 'Models', 'Current model is an approved one', (c, i) async {
      final m = i.currentModel;
      if (m.neo) return _f(c, AuditStatus.pass, 'NEO original gallery is selected.');
      final ok = i.selectableModes.contains(m.mode);
      return _f(c, ok ? AuditStatus.pass : AuditStatus.fail, 'Native model "${m.mode}" is selected.');
    }),
    AuditCheck('models.stored', 'Settings', 'Saved model preference', (c, i) async {
      final p = await i.readPrefs();
      final stored = p['jarvis_visual_mode_v1'];
      final neo = p['gs_one_neo_selected_v1'];
      if (stored == null && neo == null) {
        return _f(c, AuditStatus.pass, 'Nothing saved yet: factory default (NEO, Intelligence Reactor 3D) applies.');
      }
      final legacy = stored is String && _excludedModels.contains(stored);
      return _f(c, AuditStatus.pass,
          'Saved native model: ${stored ?? "none"}; NEO family: ${neo ?? "not saved"}.'
          '${legacy ? " The saved value is a removed model and opens as JARVIS Core." : ""}');
    }),
    AuditCheck('models.render', 'Models', 'Model renders and animates on this phone', (c, i) async {
      return _f(c, AuditStatus.notTested, 'WebGL drawing and animation can only be judged by looking at the screen.');
    }, verifiable: false),

    // ---- Original renderer bundle ----
    AuditCheck('renderer.manifest', 'Renderer', 'Original renderer bundle is staged', (c, i) async {
      final raw = await i.loadAsset('assets/one_web/build-manifest.json');
      final m = jsonDecode(utf8.decode(raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes)));
      if (m is! Map) return _f(c, AuditStatus.fail, 'Manifest is not a JSON object.');
      final problems = <String>[
        if (m['schema'] != 'gs.one.native.assets.v1') 'unexpected schema',
        if (m['ready'] != true) 'not marked ready',
        if (m['models'] != 42) 'models=${m['models']} (expected 42)',
        if (m['factoryCore'] != 'hero-reactor') 'factory core ${m['factoryCore']}',
        if (m['views'] is! List || !(m['views'] as List).contains('intro')) 'intro view missing',
      ];
      return _f(c, problems.isEmpty ? AuditStatus.pass : AuditStatus.fail,
          problems.isEmpty
              ? 'Ready. 42 models, factory Intelligence Reactor 3D, views ${(m['views'] as List).join("/")}. Source ${m['sourceCommit'] ?? "unknown"}.'
              : 'Problems: ${problems.join("; ")}.');
    }),
    AuditCheck('renderer.integrity', 'Renderer', 'Renderer files match their recorded hashes', (c, i) async {
      final raw = await i.loadAsset('assets/one_web/build-manifest.json');
      final m = jsonDecode(utf8.decode(raw.buffer.asUint8List(raw.offsetInBytes, raw.lengthInBytes))) as Map;
      final files = (m['files'] as Map?)?.cast<String, Object?>() ?? const {};
      if (files.isEmpty) return _f(c, AuditStatus.fail, 'Manifest lists no files.');
      final bad = <String>[];
      for (final e in files.entries) {
        final key = 'assets/one_web/${e.key}';
        try {
          final b = await i.loadAsset(key);
          final h = sha256.convert(b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes)).toString();
          if (h != e.value) bad.add('${e.key} (changed)');
        } catch (_) {
          bad.add('${e.key} (missing)');
        }
      }
      return _f(c, bad.isEmpty ? AuditStatus.pass : AuditStatus.fail,
          bad.isEmpty ? 'All ${files.length} files verified by SHA-256.' : '${bad.length} of ${files.length} failed: ${bad.take(5).join(", ")}.');
    }),

    // ---- Intro ----
    AuditCheck('intro.script', 'Intro', 'Intro script in English, Tamil and Tanglish', (c, i) async {
      final problems = <String>[];
      for (final lang in const ['en', 'ta', 'tanglish']) {
        final s = i.introScript[lang];
        if (s == null) {
          problems.add('$lang missing');
          continue;
        }
        if (!(s['welcome'] ?? '').contains(RegExp('Boss|பாஸ்'))) problems.add('$lang welcome wording');
        final unknown = s.keys.toSet().difference(i.introFields);
        if (unknown.isNotEmpty) problems.add('$lang unknown lines ${unknown.join(",")}');
      }
      return _f(c, problems.isEmpty ? AuditStatus.pass : AuditStatus.fail,
          problems.isEmpty ? 'Three languages; welcome line: "${i.introScript['en']!['welcome']}"' : problems.join('; '));
    }),
    AuditCheck('intro.settings', 'Intro', 'Intro settings loaded', (c, i) async {
      final s = i.chatSettings;
      if (!s.loaded) return _f(c, AuditStatus.fail, 'Appearance settings were not loaded.');
      return _f(c, AuditStatus.pass,
          'Play on launch: ${s.introEnabled ? "on" : "off"}; voice and boot sound: ${s.introSound ? "on" : "off"}; reduce motion: ${s.reduceMotion ? "on" : "off"}.'
          '${s.reduceMotion ? " Reduce motion skips the intro." : ""}');
    }),
    AuditCheck('intro.playback', 'Intro', 'Intro plays with voice, no overlap, Skip works', (c, i) async {
      return _f(c, AuditStatus.notTested, 'Use Appearance > Replay intro and listen: voice, boot sound, captions, Skip.');
    }, verifiable: false),

    // ---- Menus and duplicates ----
    AuditCheck('menu.duplicates', 'Navigation', 'Top-right menu has no duplicate entries', (c, i) async {
      final ids = i.menu.map((e) => e.id).toList();
      final titles = i.menu.map((e) => e.title.toLowerCase()).toList();
      final dupIds = ids.where((x) => ids.where((y) => y == x).length > 1).toSet();
      final dupTitles = titles.where((x) => titles.where((y) => y == x).length > 1).toSet();
      int count(String t) => titles.where((x) => x == t).length;
      final problems = <String>[
        if (dupIds.isNotEmpty) 'duplicate routes ${dupIds.join(",")}',
        if (dupTitles.isNotEmpty) 'duplicate titles ${dupTitles.join(",")}',
        if (count('ai bug hunter') != 1) 'AI Bug Hunter appears ${count('ai bug hunter')} times',
        if (count('project center') != 1) 'Project Center appears ${count('project center')} times',
      ];
      return _f(c, problems.isEmpty ? AuditStatus.pass : AuditStatus.fail,
          problems.isEmpty ? '${i.menu.length} entries: ${i.menu.map((e) => e.title).join(", ")}.' : problems.join('; '));
    }),
    AuditCheck('ui.walk', 'Screens', 'Every screen, button and scroll area', (c, i) async {
      return _f(c, AuditStatus.notTested,
          'Dead, hidden or overlapping controls need a walk through each screen on the phone. The build runs automated widget tests for Home, menus and settings before release.');
    }, verifiable: false),
    AuditCheck('ui.insets', 'Screens', 'System bars and cutouts do not cover controls', (c, i) async {
      final m = i.media;
      if (m == null) return _f(c, AuditStatus.notTested, 'Screen measurements unavailable.');
      final bottom = m.viewPadding.bottom, gesture = m.systemGestureInsets.bottom;
      final mode = bottom >= 40
          ? '3-button navigation'
          : gesture > 0
              ? 'gesture navigation'
              : 'navigation mode unknown';
      return _f(c, AuditStatus.notTested,
          '$mode; top inset ${m.viewPadding.top.toStringAsFixed(0)} dp, bottom inset ${bottom.toStringAsFixed(0)} dp, gesture inset ${gesture.toStringAsFixed(0)} dp, screen ${m.size.width.toStringAsFixed(0)}x${m.size.height.toStringAsFixed(0)} dp. Check the dock and the bottom of each settings page by eye.');
    }, verifiable: false),
    AuditCheck('ui.keyboard', 'Screens', 'Keyboard does not cover the input', (c, i) async {
      final kb = i.media?.viewInsets.bottom ?? 0;
      return _f(c, AuditStatus.notTested,
          'Keyboard height now: ${kb.toStringAsFixed(0)} dp. Open the Home input and confirm the text box stays above the keyboard.');
    }, verifiable: false),

    // ---- Settings and persistence ----
    AuditCheck('settings.readable', 'Settings', 'Saved settings can be read', (c, i) async {
      final p = await i.readPrefs();
      final known = const ['v3_intro_enabled', 'v3_intro_voice_sound_v2', 'v3_reduce_motion', 'jarvis_visual_mode_v1', 'gs_one_neo_selected_v1'];
      final present = known.where(p.containsKey).toList();
      return _f(c, AuditStatus.pass,
          '${p.length} saved values readable. Saved so far: ${present.isEmpty ? "none of the appearance keys (defaults in use)" : present.join(", ")}.');
    }),
    AuditCheck('settings.survive_restart', 'Settings', 'Settings survive app restart and reinstall', (c, i) async {
      return _f(c, AuditStatus.notTested,
          'Restart: close and reopen the app and confirm your model and intro choices remain. Reinstall: Android deletes app data on uninstall; keep an encrypted backup from Project Center first.');
    }, verifiable: false),

    // ---- Permissions (status only) ----
    for (final p in const [
      ('microphone', 'Microphone', 'Voice input'),
      ('notification', 'Notifications', 'Alerts and voice notifications'),
    ])
      AuditCheck('permission.${p.$1}', 'Permissions', '${p.$2} permission', (c, i) async {
        final s = await i.permissionStatus(p.$1);
        return switch (s) {
          PermissionState.granted || PermissionState.limited || PermissionState.provisional =>
            _f(c, AuditStatus.pass, '${p.$2}: allowed. ${p.$3} can work.'),
          PermissionState.denied => _f(c, AuditStatus.fail, '${p.$2}: not allowed yet. ${p.$3} will not work until you allow it when asked.'),
          PermissionState.permanentlyDenied => _f(c, AuditStatus.fail, '${p.$2}: blocked. Allow it in Android Settings > Apps > JARVIS > Permissions.'),
          PermissionState.restricted => _f(c, AuditStatus.fail, '${p.$2}: restricted by the phone (parental or work policy).'),
          PermissionState.unknown => _f(c, AuditStatus.notTested, '${p.$2}: status not reported by Android.'),
        };
      }),
    AuditCheck('permission.background', 'Permissions', 'Background operation (battery optimisation)', (c, i) async {
      final s = await i.permissionStatus('ignoreBatteryOptimizations');
      return _f(c, AuditStatus.notTested,
          s == PermissionState.granted
              ? 'Battery optimisation is off for JARVIS. Background listening still needs a locked-phone test.'
              : 'Battery optimisation is on (Android default). Always Listen in the background is opt-in; test it with the phone locked.');
    }, verifiable: false),

    // ---- Trading (PAPER, read-only evidence) ----
    AuditCheck('paper.evidence', 'Trading (PAPER)', 'Recorded PAPER read-only evidence', (c, i) async {
      final e = i.paperEvidence;
      if (e.isEmpty) return _f(c, AuditStatus.notTested, 'No PAPER endpoints reported.');
      final lines = e.map((x) => '${x.endpoint}: ${x.state} (${x.detail})').join('; ');
      if (e.any((x) => x.state == 'FAIL')) return _f(c, AuditStatus.fail, lines);
      if (e.every((x) => x.state == 'PASS')) return _f(c, AuditStatus.pass, lines);
      return _f(c, AuditStatus.notTested,
          '$lines. Run the check in Trading Center to record fresh evidence (expires after 75 s).');
    }),

    // ---- Voice ----
    for (final v in const [('en-IN', 'English (India)'), ('ta-IN', 'Tamil')])
      AuditCheck('voice.tts.${v.$1}', 'Voice', '${v.$2} offline voice installed', (c, i) async {
        final ok = await i.ttsLanguageAvailable(v.$1);
        if (ok == null) return _f(c, AuditStatus.notTested, 'The phone did not answer the voice query.');
        return _f(c, ok ? AuditStatus.pass : AuditStatus.fail,
            ok ? '${v.$2} voice reported by the phone speech engine.' : '${v.$2} voice not installed. Install it in Android Settings > Text-to-speech output.');
      }),
    AuditCheck('voice.live', 'Voice', 'Speech recognition, no overlapping speech', (c, i) async {
      return _f(c, AuditStatus.notTested, 'Say a Tamil, English and Tanglish sentence and confirm one reply plays at a time.');
    }, verifiable: false),
  ];
}

/// Plain-text report for copy and share.
String auditReport(List<AuditFinding> findings, {required DateTime at, required String appVersion, required String buildLabel}) {
  int n(AuditStatus s) => findings.where((f) => f.status == s).length;
  final b = StringBuffer()
    ..writeln('JARVIS Full System Audit')
    ..writeln('Time: ${at.toIso8601String()}')
    ..writeln('App: $appVersion ($buildLabel)')
    ..writeln('PASS ${n(AuditStatus.pass)} | FAIL ${n(AuditStatus.fail)} | NOT TESTED ${n(AuditStatus.notTested)}')
    ..writeln('Read-only audit: no permission requests, purchases, trades, messages or network calls.');
  String? area;
  for (final f in findings) {
    if (f.area != area) {
      area = f.area;
      b
        ..writeln()
        ..writeln('[$area]');
    }
    b.writeln('${f.status.label.padRight(10)} ${f.title}: ${f.evidence}');
  }
  return b.toString();
}
