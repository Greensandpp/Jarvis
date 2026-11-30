import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../brain/visual_bus.dart';
import '../../core/build_profile.dart';
import '../../jarvis_v3/chat_interface_settings.dart';
import '../../jarvis_v3/intro_narrator.dart';
import '../../jarvis_v3/one_neo_renderer.dart';
import '../../jarvis_v3/visual_mode_store.dart';
import '../../one/system_check.dart';
import '../../services/bug_hunter/audit_export.dart';
import '../../trading/paper_read_only_client.dart';
import '../../services/bug_hunter/system_audit.dart';
import '../../widgets/jarvis_visual_mode_host.dart';
import '../command_menu.dart';

const _buildName = String.fromEnvironment('FLUTTER_BUILD_NAME');
const _buildNumber = String.fromEnvironment('FLUTTER_BUILD_NUMBER');
String get auditAppVersion =>
    _buildName.isEmpty ? 'version not embedded' : '$_buildName ($_buildNumber)';

/// Production readers. Each one only reads: permission STATUS (never a
/// request), a preferences snapshot, bundled assets and a TTS language query.
Future<AuditInputs> liveAuditInputs(MediaQueryData? media) async {
  final chat = ChatInterfaceSettings.instance;
  if (!chat.loaded) await chat.load();
  final modes = VisualModeStore.instance;
  await modes.ensureLoaded();
  FlutterTts? tts;
  final check = OneSystemCheck.instance;
  final paper = [
    for (final endpoint in PaperReadOnlyClient.endpoints)
      (() { final r = check.paperResult(endpoint);
            return (endpoint: endpoint, state: r.state.label, detail: r.detail); })(),
  ];
  return AuditInputs(
    paperEvidence: paper,
    loadAsset: rootBundle.load,
    readPrefs: () async {
      final p = await SharedPreferences.getInstance();
      return {for (final k in p.getKeys()) k: p.get(k)};
    },
    permissionStatus: (name) async {
      final perm = switch (name) {
        'microphone' => Permission.microphone,
        'notification' => Permission.notification,
        'ignoreBatteryOptimizations' => Permission.ignoreBatteryOptimizations,
        _ => null,
      };
      if (perm == null) return PermissionState.unknown;
      final s = await perm.status;
      return switch (s) {
        PermissionStatus.granted => PermissionState.granted,
        PermissionStatus.denied => PermissionState.denied,
        PermissionStatus.permanentlyDenied => PermissionState.permanentlyDenied,
        PermissionStatus.restricted => PermissionState.restricted,
        PermissionStatus.limited => PermissionState.limited,
        PermissionStatus.provisional => PermissionState.provisional,
      };
    },
    ttsLanguageAvailable: (tag) async {
      tts ??= FlutterTts();
      final r = await tts!.isLanguageAvailable(tag);
      return r is bool ? r : null;
    },
    selectableModes: JarvisVisualMode.selectable.map((m) => m.name).toList(),
    visualBusModes: List.of(visualModes),
    currentModel: (neo: modes.useNeo, mode: modes.value.name),
    introScript: IntroNarrator.script,
    introFields: OneNeoRenderer.introFields,
    chatSettings: (loaded: chat.loaded, introEnabled: chat.introEnabled,
        introSound: chat.introSound, reduceMotion: chat.reduceMotion),
    menu: [for (final e in commandMenuEntries) (id: e.id, title: e.title)],
    media: media,
    appVersion: auditAppVersion,
    buildLabel: BuildProfile.label,
  );
}

/// Top-right menu -> AI Bug Hunter -> Run Full System Audit.
class BugHunterScreen extends StatefulWidget {
  const BugHunterScreen({super.key, this.inputs});

  /// Tests inject inputs; production reads the live device state.
  final Future<AuditInputs> Function(MediaQueryData? media)? inputs;

  @override
  State<BugHunterScreen> createState() => _BugHunterScreenState();
}

class _BugHunterScreenState extends State<BugHunterScreen> {
  List<AuditFinding>? _findings;
  DateTime? _at;
  String _version = '';
  String _build = '';
  bool _running = false;

  Future<void> _run() async {
    setState(() => _running = true);
    final media = MediaQuery.maybeOf(context);
    try {
      final inputs = await (widget.inputs ?? liveAuditInputs)(media);
      final findings = await SystemAudit(inputs).run();
      if (!mounted) return;
      setState(() {
        _findings = findings;
        _at = DateTime.now();
        _version = inputs.appVersion;
        _build = inputs.buildLabel;
      });
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  String get _report => auditReport(_findings ?? const [], at: _at ?? DateTime.now(),
      appVersion: _version, buildLabel: _build);

  /// QA-Summary.txt, Bug-Report.json, Missing-Features.txt, Duplicate-Options.txt,
  /// Error-Logs.txt and Recommended-Fixes.txt in one ZIP, shared only on tap.
  Future<void> _exportBundle() async {
    final at = _at ?? DateTime.now();
    final files = auditBundleFiles(_findings ?? const [], at: at, appVersion: _version, buildLabel: _build);
    try {
      final dir = await getTemporaryDirectory();
      final stamp = at.toIso8601String().replaceAll(RegExp(r'[^0-9T]'), '').substring(0, 15);
      final file = File('${dir.path}/JARVIS-QA-$stamp.zip');
      await file.writeAsBytes(auditBundleZip(files), flush: true);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'application/zip')],
          subject: 'JARVIS Full System Audit'));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(content: Text('The QA bundle could not be saved. Use Copy report instead.')));
      }
    }
  }

  Color _color(AuditStatus s) => switch (s) {
        AuditStatus.pass => const Color(0xFF34D399),
        AuditStatus.fail => const Color(0xFFF87171),
        AuditStatus.notTested => const Color(0xFFFBBF24),
      };

  @override
  Widget build(BuildContext context) {
    final f = _findings;
    int n(AuditStatus s) => f?.where((x) => x.status == s).length ?? 0;
    final areas = <String, List<AuditFinding>>{};
    for (final x in f ?? const <AuditFinding>[]) {
      areas.putIfAbsent(x.area, () => []).add(x);
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Bug Hunter'),
        actions: [
          if (f != null) ...[
            IconButton(
              key: const ValueKey('bug-hunter-copy'),
              tooltip: 'Copy report',
              icon: const Icon(Icons.copy_all_outlined),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _report));
                if (context.mounted) {
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      const SnackBar(content: Text('Audit report copied.')));
                }
              },
            ),
            IconButton(
              key: const ValueKey('bug-hunter-share'),
              tooltip: 'Share report',
              icon: const Icon(Icons.share_outlined),
              onPressed: () => SharePlus.instance.share(ShareParams(text: _report)),
            ),
            IconButton(
              key: const ValueKey('bug-hunter-export'),
              tooltip: 'Export QA bundle (ZIP)',
              icon: const Icon(Icons.folder_zip_outlined),
              onPressed: _exportBundle,
            ),
          ],
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            const Text(
              'Read-only checks of models, renderer files, intro, menus, settings, permissions and voice. '
              'Nothing is requested, bought, traded, sent or changed. Checks that need a person to look '
              'or listen are marked NOT TESTED, never PASS.',
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              key: const ValueKey('bug-hunter-run'),
              onPressed: _running ? null : _run,
              icon: _running
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.play_arrow),
              label: Text(_running ? 'Running audit...' : 'Run Full System Audit'),
            ),
            if (f != null) ...[
              const SizedBox(height: 16),
              Text(
                'PASS ${n(AuditStatus.pass)}   FAIL ${n(AuditStatus.fail)}   NOT TESTED ${n(AuditStatus.notTested)}',
                key: const ValueKey('bug-hunter-summary'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text('${_at!.toLocal()} · $_version · $_build',
                  style: Theme.of(context).textTheme.bodySmall),
              for (final a in areas.entries) ...[
                const SizedBox(height: 14),
                Text(a.key.toUpperCase(), style: Theme.of(context).textTheme.labelLarge),
                for (final x in a.value)
                  ListTile(
                    key: ValueKey('bug-hunter-${x.id}'),
                    contentPadding: EdgeInsets.zero,
                    leading: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      decoration: BoxDecoration(
                        border: Border.all(color: _color(x.status)),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(x.status.label,
                          style: TextStyle(color: _color(x.status), fontSize: 11, fontWeight: FontWeight.w700)),
                    ),
                    title: Text(x.title),
                    subtitle: Text(x.evidence),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
