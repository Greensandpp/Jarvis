import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../brain/memory_backup.dart';

/// One project: a goal and running notes the owner can come back to.
@immutable
class Project {
  const Project({
    required this.id,
    required this.name,
    required this.goal,
    required this.notes,
    required this.createdAt,
    required this.updatedAt,
    this.lastOpenedAt,
  });

  final String id;
  final String name;
  final String goal;
  final String notes;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? lastOpenedAt;

  Project copyWith({String? name, String? goal, String? notes, DateTime? updatedAt, DateTime? lastOpenedAt}) => Project(
        id: id,
        name: name ?? this.name,
        goal: goal ?? this.goal,
        notes: notes ?? this.notes,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'goal': goal,
        'notes': notes,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'lastOpenedAt': lastOpenedAt?.toIso8601String(),
      };

  static Project? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], name = raw['name'];
    final created = DateTime.tryParse('${raw['createdAt']}');
    final updated = DateTime.tryParse('${raw['updatedAt']}');
    if (id is! String || id.isEmpty || name is! String || created == null || updated == null) return null;
    return Project(
      id: id,
      name: name,
      goal: raw['goal'] is String ? raw['goal'] as String : '',
      notes: raw['notes'] is String ? raw['notes'] as String : '',
      createdAt: created,
      updatedAt: updated,
      lastOpenedAt: DateTime.tryParse('${raw['lastOpenedAt']}'),
    );
  }

  /// When the owner last worked on it: opened or edited, whichever is later.
  DateTime get lastActivity =>
      lastOpenedAt != null && lastOpenedAt!.isAfter(updatedAt) ? lastOpenedAt! : updatedAt;
}

/// Projects are stored on this phone (SharedPreferences). Android removes app
/// data on uninstall, so an encrypted backup kept elsewhere is the only way to
/// bring projects back after a reinstall.
class ProjectStore extends ChangeNotifier {
  ProjectStore({DateTime Function()? clock, Random? random})
      : _clock = clock ?? DateTime.now,
        _random = random ?? Random.secure();
  static final ProjectStore instance = ProjectStore();

  static const storageKey = 'gs_project_center_v1';
  static const backupKind = 'gs-project-center';

  final DateTime Function() _clock;
  final Random _random;
  final List<Project> _projects = [];
  bool _loaded = false;
  bool get loaded => _loaded;

  /// Most recently worked on first.
  List<Project> get projects => List.unmodifiable(
      [..._projects]..sort((a, b) => b.lastActivity.compareTo(a.lastActivity)));

  Project? byId(String id) {
    for (final p in _projects) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _projects
      ..clear()
      ..addAll(_decodeList(p.getString(storageKey)));
    _loaded = true;
    notifyListeners();
  }

  Future<void> ensureLoaded() async {
    if (!_loaded) await load();
  }

  List<Project> _decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final d = jsonDecode(raw);
      if (d is! List) return const [];
      return d.map(Project.fromJson).whereType<Project>().toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(storageKey, jsonEncode(_projects.map((e) => e.toJson()).toList()));
    notifyListeners();
  }

  String _newId() =>
      '${_clock().millisecondsSinceEpoch.toRadixString(36)}-${_random.nextInt(1 << 32).toRadixString(36)}';

  Future<Project> create(String name, {String goal = ''}) async {
    await ensureLoaded();
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError('A project needs a name.');
    final now = _clock();
    final p = Project(id: _newId(), name: clean, goal: goal.trim(), notes: '', createdAt: now, updatedAt: now);
    _projects.add(p);
    await _save();
    return p;
  }

  Future<void> update(String id, {String? name, String? goal, String? notes}) async {
    final i = _projects.indexWhere((p) => p.id == id);
    if (i < 0) return;
    _projects[i] = _projects[i].copyWith(
        name: (name?.trim().isEmpty ?? true) ? null : name!.trim(),
        goal: goal, notes: notes, updatedAt: _clock());
    await _save();
  }

  /// Resume: records that the owner reopened it, so it rises to the top.
  Future<Project?> open(String id) async {
    final i = _projects.indexWhere((p) => p.id == id);
    if (i < 0) return null;
    _projects[i] = _projects[i].copyWith(lastOpenedAt: _clock());
    await _save();
    return _projects[i];
  }

  Future<void> delete(String id) async {
    _projects.removeWhere((p) => p.id == id);
    await _save();
  }

  /// Passphrase-encrypted backup (same PBKDF2 + HMAC format as memory backups).
  String exportEncrypted(String passphrase, {int iterations = 60000}) => encryptBackup(
        jsonEncode({'kind': backupKind, 'v': 1, 'projects': _projects.map((e) => e.toJson()).toList()}),
        passphrase,
        iterations: iterations,
      );

  /// Restores a backup. Projects are merged by id; for one present on both
  /// sides the newer edit wins. Returns how many were added or updated.
  Future<int> importEncrypted(String backup, String passphrase) async {
    await ensureLoaded();
    final plain = decryptBackup(backup, passphrase);
    Object? d;
    try {
      d = jsonDecode(plain);
    } catch (_) {
      throw const BackupException('This backup does not contain projects.');
    }
    if (d is! Map || d['kind'] != backupKind || d['projects'] is! List) {
      throw const BackupException('This backup does not contain projects (it may be a memory backup).');
    }
    var changed = 0;
    for (final p in (d['projects'] as List).map(Project.fromJson).whereType<Project>()) {
      final i = _projects.indexWhere((x) => x.id == p.id);
      if (i < 0) {
        _projects.add(p);
        changed++;
      } else if (p.updatedAt.isAfter(_projects[i].updatedAt)) {
        _projects[i] = p;
        changed++;
      }
    }
    if (changed > 0) await _save();
    return changed;
  }

  @visibleForTesting
  void resetForTest() {
    _projects.clear();
    _loaded = false;
  }
}
