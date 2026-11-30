import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../brain/memory_backup.dart';
import '../../models/task_history_entry.dart';
import '../../services/project_center/project_store.dart';
import '../../services/task_executor.dart';
import '../sessions/session_detail_screen.dart';

String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}

/// Projects you can come back to, recent JARVIS sessions, and an encrypted
/// backup for moving them to another install.
class ProjectCenterScreen extends StatefulWidget {
  const ProjectCenterScreen({super.key, this.store, this.recentSessions});

  final ProjectStore? store;

  /// Defaults to the persisted JARVIS task history.
  final List<TaskHistoryEntry> Function()? recentSessions;

  @override
  State<ProjectCenterScreen> createState() => _ProjectCenterScreenState();
}

class _ProjectCenterScreenState extends State<ProjectCenterScreen> {
  late final ProjectStore store = widget.store ?? ProjectStore.instance;

  @override
  void initState() {
    super.initState();
    store.addListener(_changed);
    store.ensureLoaded();
  }

  @override
  void dispose() {
    store.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  List<TaskHistoryEntry> get _sessions =>
      (widget.recentSessions ?? () => TaskExecutor.instance.historyEntries)().take(5).toList();

  Future<String?> _ask(String title, {String hint = '', bool secret = false, int lines = 1, String initial = ''}) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          key: const ValueKey('project-dialog-field'),
          controller: c,
          autofocus: true,
          obscureText: secret,
          maxLines: secret ? 1 : lines,
          decoration: InputDecoration(hintText: hint),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
              key: const ValueKey('project-dialog-ok'),
              onPressed: () => Navigator.pop(ctx, c.text),
              child: const Text('OK')),
        ],
      ),
    );
  }

  void _toast(String m) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m)));

  Future<void> _create() async {
    final name = await _ask('New project', hint: 'e.g. Gold price alerts');
    if (name == null || name.trim().isEmpty || !mounted) return;
    final p = await store.create(name);
    if (mounted) await _resume(p.id);
  }

  Future<void> _resume(String id) async {
    await store.open(id);
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => ProjectDetailScreen(store: store, projectId: id)));
  }

  static Future<File> backupFile() async =>
      File('${(await getApplicationDocumentsDirectory()).path}/project_center_backup.json');

  Future<void> _backup() async {
    final pass = await _ask('Backup passphrase (min 6 characters)', secret: true);
    if (pass == null || !mounted) return;
    try {
      final data = store.exportEncrypted(pass);
      final f = await backupFile();
      await f.writeAsString(data, flush: true);
      try {
        await Clipboard.setData(ClipboardData(text: data));
      } catch (_) {}
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: const Text('Encrypted backup saved and copied. Share it to keep a copy outside this phone: '
            'uninstalling the app deletes the copy kept here.'),
        action: SnackBarAction(label: 'Share', onPressed: () => SharePlus.instance.share(ShareParams(files: [XFile(f.path)]))),
      ));
    } on BackupException catch (e) {
      _toast(e.message);
    } catch (_) {
      _toast('Backup could not be saved on this phone.');
    }
  }

  Future<void> _restore() async {
    var initial = '';
    try {
      final clip = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
      if (clip.contains('jarvis-memory-backup')) initial = clip;
    } catch (_) {}
    if (initial.isEmpty) {
      try {
        final f = await backupFile();
        if (await f.exists()) initial = await f.readAsString();
      } catch (_) {}
    }
    if (!mounted) return;
    final data = await _ask('Encrypted project backup (filled from the last backup on this phone, or paste one)',
        initial: initial, lines: 4);
    if (data == null || data.trim().isEmpty || !mounted) return;
    final pass = await _ask('Backup passphrase', secret: true);
    if (pass == null || !mounted) return;
    try {
      final n = await store.importEncrypted(data.trim(), pass);
      _toast(n == 0 ? 'Nothing new: your projects are already up to date.' : 'Restored $n project${n == 1 ? '' : 's'}.');
    } on BackupException catch (e) {
      _toast(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final projects = store.projects;
    final sessions = _sessions;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Project Center'),
        actions: [
          PopupMenuButton<String>(
            key: const ValueKey('project-center-backup-menu'),
            onSelected: (v) => v == 'backup' ? _backup() : _restore(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'backup', child: Text('Back up projects (encrypted)')),
              PopupMenuItem(value: 'restore', child: Text('Restore from backup')),
            ],
          ),
        ],
      ),
      floatingActionButton: projects.isEmpty
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey('project-center-new'),
              onPressed: _create,
              icon: const Icon(Icons.add),
              label: const Text('New project'),
            ),
      body: SafeArea(
        child: !store.loaded
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                children: [
                  if (projects.isEmpty)
                    Padding(
                      key: const ValueKey('project-center-empty'),
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Column(children: [
                        const Icon(Icons.folder_open_outlined, size: 48),
                        const SizedBox(height: 12),
                        const Text('No projects yet', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 6),
                        const Text(
                          'A project keeps a goal and your notes on this phone, so you can pick up where you left off. '
                          'Restore from a backup if you had projects on another install.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          key: const ValueKey('project-center-create-first'),
                          onPressed: _create,
                          icon: const Icon(Icons.add),
                          label: const Text('Create your first project'),
                        ),
                      ]),
                    )
                  else
                    for (final p in projects)
                      Card(
                        child: ListTile(
                          key: ValueKey('project-${p.id}'),
                          title: Text(p.name),
                          subtitle: Text([
                            if (p.goal.isNotEmpty) p.goal,
                            'Last worked on ${_ago(p.lastActivity)}',
                          ].join('\n')),
                          isThreeLine: p.goal.isNotEmpty,
                          trailing: const Text('Resume'),
                          onTap: () => _resume(p.id),
                        ),
                      ),
                  const SizedBox(height: 20),
                  Text('RECENT JARVIS SESSIONS', style: Theme.of(context).textTheme.labelLarge),
                  if (sessions.isEmpty)
                    const Padding(
                      key: ValueKey('project-center-no-sessions'),
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text('No finished JARVIS tasks yet. Completed tasks appear here and can be reopened.'),
                    )
                  else
                    for (final s in sessions)
                      ListTile(
                        key: ValueKey('session-${s.id}'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.goal, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${s.status.name} · ${s.steps} steps · ${_ago(s.startedAt)}'),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                            builder: (_) => SessionDetailScreen(entryId: s.id))),
                      ),
                ],
              ),
      ),
    );
  }
}

/// Resume a project: edit its goal and notes; changes save as you type.
class ProjectDetailScreen extends StatefulWidget {
  const ProjectDetailScreen({super.key, required this.store, required this.projectId});
  final ProjectStore store;
  final String projectId;

  @override
  State<ProjectDetailScreen> createState() => _ProjectDetailScreenState();
}

class _ProjectDetailScreenState extends State<ProjectDetailScreen> {
  late final Project? _initial = widget.store.byId(widget.projectId);
  late final _name = TextEditingController(text: _initial?.name ?? '');
  late final _goal = TextEditingController(text: _initial?.goal ?? '');
  late final _notes = TextEditingController(text: _initial?.notes ?? '');

  Future<void> _save() => widget.store.update(widget.projectId,
      name: _name.text, goal: _goal.text, notes: _notes.text);

  @override
  void dispose() {
    _save();
    _name.dispose();
    _goal.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_initial == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('This project no longer exists.')));
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Project'),
        actions: [
          IconButton(
            key: const ValueKey('project-delete'),
            tooltip: 'Delete project',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('Delete this project?'),
                  content: const Text('Its goal and notes are removed from this phone. A backup made earlier still has them.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
                  ],
                ),
              );
              if (ok != true) return;
              await widget.store.delete(widget.projectId);
              if (context.mounted) Navigator.of(context).pop();
            },
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(key: const ValueKey('project-name'), controller: _name,
                decoration: const InputDecoration(labelText: 'Name'), onChanged: (_) => _save()),
            const SizedBox(height: 12),
            TextField(key: const ValueKey('project-goal'), controller: _goal, maxLines: 2,
                decoration: const InputDecoration(labelText: 'Goal'), onChanged: (_) => _save()),
            const SizedBox(height: 12),
            TextField(key: const ValueKey('project-notes'), controller: _notes, minLines: 6, maxLines: null,
                decoration: const InputDecoration(labelText: 'Notes', alignLabelWithHint: true),
                onChanged: (_) => _save()),
            const SizedBox(height: 8),
            const Text('Saved on this phone as you type.'),
          ],
        ),
      ),
    );
  }
}
