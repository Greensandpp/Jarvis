import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'architecture.dart' show providers;

const _schema = 'greensoil.one.handoff.v1';
const _limits = <String, int>{
  'taskId': 36,
  'provider': 30,
  'status': 12,
  'task': 2000,
  'checkpoint': 120,
  'evidence': 2000,
  'resume': 2000,
  'createdAt': 30,
};

Map<String, String> _validate(Map<String, dynamic> data) {
  final clean = <String, String>{};
  if (data.length != _limits.length)
    throw const FormatException('Unexpected handoff fields.');
  for (final field in _limits.entries) {
    final value = data[field.key];
    if (value is! String || value.length > field.value) {
      throw const FormatException('A handoff field is missing or too long.');
    }
    clean[field.key] = value.trim();
  }
  if (!providers.contains(clean['provider']) ||
      clean['task']!.isEmpty ||
      ![
        'REQUESTED',
        'COMPLETE',
        'PARTIAL',
        'BLOCKED',
      ].contains(clean['status']) ||
      DateTime.tryParse(clean['createdAt']!)?.isUtc != true ||
      !RegExp(r'^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$')
          .hasMatch(clean['taskId']!)) {
    throw const FormatException('Invalid task, provider, status or timestamp.');
  }
  final credential = RegExp(
    r'(-----BEGIN [A-Z ]*PRIVATE KEY-----|\b(?:gscc_|ghp_|sk-(?:proj-)?)\S{12,}|\b(?:bearer\s+|(?:api[_ -]?key|password|token|otp)\s*[:=]\s*)\S{4,})',
    caseSensitive: false,
  );
  if (clean.values.any(credential.hasMatch))
    throw const FormatException('Remove credentials before sharing.');
  return clean;
}

String encodeHandoff(Map<String, dynamic> fields) {
  final payload = jsonEncode(_validate(fields));
  return const JsonEncoder.withIndent('  ').convert({
    'schema': _schema,
    'packet': payload,
    'sha256': sha256.convert(utf8.encode(payload)).toString(),
  });
}

Map<String, String> decodeHandoff(String document) {
  if (document.length > 16000)
    throw const FormatException('Packet is too large.');
  final envelope = jsonDecode(document);
  if (envelope is! Map ||
      envelope['schema'] != _schema ||
      envelope['packet'] is! String) {
    throw const FormatException('Unsupported handoff format.');
  }
  final payload = envelope['packet'] as String;
  if (sha256.convert(utf8.encode(payload)).toString() != envelope['sha256']) {
    throw const FormatException('Packet checksum mismatch.');
  }
  final fields = jsonDecode(payload);
  if (fields is! Map<String, dynamic>)
    throw const FormatException('Invalid packet data.');
  return _validate(fields);
}

class MemoryHandoffScreen extends StatefulWidget {
  const MemoryHandoffScreen({super.key});
  @override
  State<MemoryHandoffScreen> createState() => _MemoryHandoffScreenState();
}

class _MemoryHandoffScreenState extends State<MemoryHandoffScreen> {
  static const _key = 'one_owner_handoffs_v1';
  final _task = TextEditingController();
  final _checkpoint = TextEditingController();
  final _incoming = TextEditingController();
  String _provider = providers.first;
  String? _status;
  List<Map<String, String>> _history = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final entries = (prefs.getStringList(_key) ?? [])
          .map(decodeHandoff)
          .toList();
      if (mounted) setState(() => _history = entries);
    } catch (_) {
      if (mounted)
        setState(() => _status = 'Saved handoff history could not be read.');
    }
  }

  @override
  void dispose() {
    _task.dispose();
    _checkpoint.dispose();
    _incoming.dispose();
    super.dispose();
  }

  Future<bool> _review(String title, Map<String, String> packet) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Text(
              packet.entries.map((e) => '${e.key}  ${e.value}').join('\n\n'),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Approve'),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> _copy() async {
    try {
      final packet = _validate({
        'taskId': const Uuid().v4(),
        'provider': _provider,
        'status': 'REQUESTED',
        'task': _task.text,
        'checkpoint': _checkpoint.text,
        'evidence': '',
        'resume': '',
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      });
      if (!await _review('Copy this task packet?', packet) || !mounted) return;
      await Clipboard.setData(ClipboardData(text: encodeHandoff(packet)));
      if (mounted)
        setState(
          () =>
              _status = 'Packet copied. Paste it into the selected AI session.',
        );
    } on FormatException catch (e) {
      if (mounted) setState(() => _status = e.message);
    } on PlatformException {
      if (mounted) setState(() => _status = 'Clipboard unavailable.');
    }
  }

  Future<void> _import() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final packet = decodeHandoff(_incoming.text);
      if (!await _review('Save this imported packet?', packet) || !mounted)
        return;
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_key) ?? [];
      for (final value in saved) {
        // Verify existing records before changing history.
        decodeHandoff(value);
      }
      final encoded = encodeHandoff(packet);
      if (saved.contains(encoded))
        throw const FormatException('This packet version is already saved.');
      if (saved.length >= 30)
        throw const FormatException('Handoff history is full.');
      if (!await prefs.setStringList(_key, [...saved, encoded])) {
        throw const FormatException('Could not save the local packet.');
      }
      if (mounted) {
        _incoming.clear();
        setState(
          () => _status =
              'Saved locally. Imported evidence remains an external claim.',
        );
      }
      await _load();
    } on FormatException catch (e) {
      if (mounted) setState(() => _status = e.message);
    } on PlatformException {
      if (mounted) setState(() => _status = 'Local storage unavailable.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Cross-AI handoff')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Add only project context you approve for sharing. Paste the packet into the selected AI session.',
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: _provider,
          decoration: const InputDecoration(labelText: 'AI provider'),
          items: [
            for (final p in providers)
              DropdownMenuItem(value: p, child: Text(p)),
          ],
          onChanged: (p) => setState(() => _provider = p ?? providers.first),
        ),
        TextField(
          controller: _task,
          maxLength: 2000,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Task and approved context',
          ),
        ),
        TextField(
          controller: _checkpoint,
          maxLength: 120,
          decoration: const InputDecoration(labelText: 'Source checkpoint'),
        ),
        OutlinedButton(
          onPressed: _copy,
          child: const Text('Review and copy task packet'),
        ),
        const Divider(),
        TextField(
          controller: _incoming,
          maxLines: 4,
          maxLength: 16000,
          decoration: const InputDecoration(labelText: 'Paste returned packet'),
        ),
        FilledButton(
          onPressed: _busy ? null : _import,
          child: const Text('Validate and review'),
        ),
        if (_status != null) Text(_status!),
        for (final item in _history.reversed)
          ExpansionTile(
            title: Text('${item['provider']} · ${item['status']}'),
            subtitle: Text(item['taskId']!),
            children: [
              for (final field in [
                'task',
                'checkpoint',
                'evidence',
                'resume',
                'createdAt',
              ])
                if (item[field]!.isNotEmpty)
                  ListTile(
                    title: Text(field),
                    subtitle: SelectableText(item[field]!),
                  ),
            ],
          ),
      ],
    ),
  );
}
