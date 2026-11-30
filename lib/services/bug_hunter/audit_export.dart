import 'dart:convert';

import 'package:archive/archive.dart';

import 'system_audit.dart';

/// Removes secrets and personal data that could appear in evidence text.
String redact(String text) => text
    .replaceAll(RegExp(r'AIza[0-9A-Za-z_\-]{20,}'), '[redacted key]')
    .replaceAll(RegExp(r'\bsk-[A-Za-z0-9_\-]{16,}\b'), '[redacted key]')
    .replaceAll(RegExp(r'\bgh[pousr]_[A-Za-z0-9]{20,}\b'), '[redacted token]')
    .replaceAll(RegExp(r'Bearer\s+[A-Za-z0-9._\-]+', caseSensitive: false), 'Bearer [redacted]')
    .replaceAll(RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+'), '[redacted email]')
    .replaceAll(RegExp(r'\+?\d[\d \-]{8,}\d'), '[redacted number]');

String _severity(AuditFinding f) => switch (f.status) {
      AuditStatus.fail => f.area == 'Permissions' || f.area == 'Renderer' || f.area == 'Models' ? 'high' : 'medium',
      AuditStatus.notTested => 'info',
      AuditStatus.pass => 'none',
    };

/// The owner's QA bundle: readable TXT for people, JSON for tools. Every line
/// comes from an audit result; nothing is inferred or marked PASS by default.
Map<String, String> auditBundleFiles(List<AuditFinding> findings,
    {required DateTime at, required String appVersion, required String buildLabel}) {
  final fails = findings.where((f) => f.status == AuditStatus.fail).toList();
  final untested = findings.where((f) => f.status == AuditStatus.notTested).toList();
  final header = 'Build: $appVersion ($buildLabel) · Time: ${at.toIso8601String()}';
  String list(Iterable<AuditFinding> l, String Function(AuditFinding) line) =>
      l.isEmpty ? '' : l.map(line).join('\n');

  final missing = fails.where((f) => f.area != 'Navigation' && f.area != 'Permissions');
  final duplicates = findings.where((f) => f.id.contains('duplicate'));
  return {
    'QA-Summary.txt': redact(auditReport(findings, at: at, appVersion: appVersion, buildLabel: buildLabel)),
    'Bug-Report.json': const JsonEncoder.withIndent('  ').convert({
      'schema': 'greensoil.one.audit.v1',
      'build': {'version': appVersion, 'label': buildLabel},
      'time': at.toIso8601String(),
      'kind': 'in-app read-only self test (not emulator or device UI automation)',
      'counts': {for (final s in AuditStatus.values) s.label: findings.where((f) => f.status == s).length},
      'findings': [
        for (final f in findings)
          {
            'test_id': f.id,
            'area': f.area,
            'title': f.title,
            'result': f.status.label,
            'severity': _severity(f),
            'evidence': redact(f.evidence),
          },
      ],
    }),
    'Missing-Features.txt': [
      header,
      'Features this audit found missing or broken (FAIL):',
      missing.isEmpty ? 'None detected by this audit.' : list(missing, (f) => '- [${f.id}] ${f.title}: ${redact(f.evidence)}'),
      '',
      'Not verified by this audit (NOT TESTED), check on the phone:',
      untested.isEmpty ? 'None.' : list(untested, (f) => '- [${f.id}] ${f.title}'),
    ].join('\n'),
    'Duplicate-Options.txt': [
      header,
      duplicates.isEmpty
          ? 'No duplicate check ran.'
          : list(duplicates, (f) => '${f.status.label} [${f.id}] ${f.title}: ${redact(f.evidence)}'),
      'Scope: the registered top-right menu. Screens built inline cannot be enumerated at runtime.',
    ].join('\n'),
    'Error-Logs.txt': [
      header,
      fails.isEmpty ? 'No failing checks.' : list(fails, (f) => '[${f.id}] ${f.area} · ${f.title}\n  ${redact(f.evidence)}'),
    ].join('\n'),
    'Recommended-Fixes.txt': [
      header,
      'Each item names what failed and the evidence; the cause is not guessed.',
      fails.isEmpty ? 'No failing checks to fix.' : list(fails, (f) => '- Fix [${f.id}] ${f.title}. Evidence: ${redact(f.evidence)}'),
      '',
      'Manual checks still needed:',
      untested.isEmpty ? 'None.' : list(untested, (f) => '- ${f.title}: ${redact(f.evidence)}'),
    ].join('\n'),
  };
}

/// One ZIP with every file, for sharing from the app.
List<int> auditBundleZip(Map<String, String> files) {
  final archive = Archive();
  for (final e in files.entries) {
    final bytes = utf8.encode(e.value);
    archive.addFile(ArchiveFile(e.key, bytes.length, bytes));
  }
  return ZipEncoder().encode(archive);
}
