import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../trading/paper_read_only_client.dart';

enum CheckState {
  pass('PASS'),
  fail('FAIL'),
  unknown('UNKNOWN'),
  notConfigured('NOT CONFIGURED');

  const CheckState(this.label);
  final String label;
}

typedef CheckResult = ({CheckState state, String detail, DateTime? at});

class OneSystemCheck extends ChangeNotifier {
  static final instance = OneSystemCheck();
  final _paper = <String, CheckResult>{};
  CheckResult renderer = (
    state: CheckState.unknown,
    detail: 'Waiting for asset verification.',
    at: null,
  );

  CheckResult paperResult(String endpoint, {DateTime? now}) {
    final result = _paper[endpoint];
    if (result == null)
      return (
        state: CheckState.unknown,
        detail: 'No verified response.',
        at: null,
      );
    final age = result.at == null
        ? null
        : (now ?? DateTime.now()).difference(result.at!);
    if (result.state == CheckState.pass &&
        (age == null || age.isNegative || age > const Duration(seconds: 75))) {
      return (
        state: CheckState.unknown,
        detail: 'Recorded evidence expired.',
        at: result.at,
      );
    }
    return result;
  }

  void recordPaper(
    bool paired,
    Map<String, PaperSnapshot> snapshots,
    Set<String> errors,
    bool sourceChanged,
  ) {
    for (final endpoint in PaperReadOnlyClient.endpoints) {
      final snapshot = snapshots[endpoint];
      _paper[endpoint] = sourceChanged
          ? (
              state: CheckState.fail,
              detail: 'Session or source changed during refresh.',
              at: DateTime.now(),
            )
          : !paired
          ? (
              state: CheckState.notConfigured,
              detail: 'Owner pairing required.',
              at: null,
            )
          : snapshot != null
          ? (
              state: CheckState.pass,
              detail: 'Authenticated PAPER response from the read-only API.',
              at: snapshot.generatedAt,
            )
          : errors.contains(endpoint)
          ? (
              state: CheckState.fail,
              detail:
                  'Authentication, connection or response verification failed.',
              at: DateTime.now(),
            )
          : (
              state: CheckState.unknown,
              detail: 'No verified response.',
              at: null,
            );
    }
    notifyListeners();
  }

  void clearPaper() {
    _paper.clear();
    notifyListeners();
  }

  Future<void> checkAssets({AssetBundle? assets}) async {
    final bundle = assets ?? rootBundle;
    final at = DateTime.now();
    try {
      final manifest = jsonDecode(
        await bundle.loadString('assets/one_web/build-manifest.json'),
      ) as Map<String, dynamic>;
      final files = manifest['files'] as Map<String, dynamic>;
      if (manifest['schema'] != 'gs.one.native.assets.v1' ||
          manifest['ready'] != true ||
          !files.containsKey('native.html')) {
        throw const FormatException('Invalid renderer manifest');
      }
      for (final entry in files.entries) {
        final data = await bundle.load('assets/one_web/${entry.key}');
        if (sha256
                .convert(
                  data.buffer.asUint8List(
                    data.offsetInBytes,
                    data.lengthInBytes,
                  ),
                )
                .toString() !=
            entry.value) {
          throw const FormatException('Asset checksum mismatch');
        }
      }
      renderer = (
        state: CheckState.pass,
        detail:
            '${files.length} asset checksums verified. Android GPU rendering requires device QA.',
        at: at,
      );
    } catch (_) {
      renderer = (
        state: CheckState.fail,
        detail: 'A manifest or asset checksum check failed.',
        at: at,
      );
    }
    notifyListeners();
  }
}

class SmartSystemCheckScreen extends StatefulWidget {
  const SmartSystemCheckScreen({super.key, this.runTrading});
  final Future<void> Function()? runTrading;

  @override
  State<SmartSystemCheckScreen> createState() => _SmartSystemCheckScreenState();
}

class _SmartSystemCheckScreenState extends State<SmartSystemCheckScreen> {
  final _checks = OneSystemCheck.instance;
  Timer? _expiry;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _expiry = Timer.periodic(
      const Duration(seconds: 5),
      (_) => setState(() {}),
    );
    unawaited(_run());
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  Future<void> _run() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await (widget.runTrading?.call() ?? _checks.checkAssets());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Smart System Check')),
    body: ListenableBuilder(
      listenable: _checks,
      builder: (context, _) {
        final checks = {
          if (widget.runTrading == null)
            'Bundled renderer assets': _checks.renderer,
          for (final endpoint in PaperReadOnlyClient.endpoints)
            'Groww PAPER · $endpoint': _checks.paperResult(endpoint),
        };
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  onPressed: _busy ? null : _run,
                  child: Text(_busy ? 'Checking…' : 'Retest'),
                ),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () async {
                          await SharePlus.instance.share(
                            ShareParams(
                              title: 'GreenSoil ONE Smart System Check',
                              text: checks.entries
                                  .map((entry) {
                                    final r = entry.value;
                                    return '${entry.key} · ${r.state.label}\n${r.detail}\n${r.at?.toUtc().toIso8601String() ?? 'Awaiting check'}';
                                  })
                                  .join('\n\n'),
                            ),
                          );
                        },
                  child: const Text('Share report'),
                ),
              ],
            ),
            if (widget.runTrading == null)
              const Text(
                'To refresh authenticated PAPER evidence, open this check from Trading Center. Physical voice, wake word and backup acceptance are pending.',
              ),
            for (final entry in checks.entries)
              ListTile(
                title: Text(entry.key),
                trailing: Text(entry.value.state.label),
                subtitle: Text(
                  '${entry.value.detail}\n${entry.value.at?.toUtc().toIso8601String() ?? 'Awaiting check'}',
                ),
              ),
          ],
        );
      },
    ),
  );
}
