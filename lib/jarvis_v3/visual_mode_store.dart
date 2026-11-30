import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../brain/visual_bus.dart';
import '../widgets/jarvis_visual_mode_host.dart';

/// The selected assistant model (NEO original gallery, JARVIS Core HUD,
/// Office, APEX, MIRA). AIRA and Serpent are excluded (see
/// [JarvisVisualMode.excluded]). Factory default is the NEO renderer, whose
/// own factory core is the Intelligence Reactor 3D.
/// Shares the storage key of the previous host so the owner's choice carries
/// over to V3.
class VisualModeStore extends ValueNotifier<JarvisVisualMode> {
  VisualModeStore._() : super(JarvisVisualMode.core) {
    // Voice and brain commands ("switch to apex") arrive on the visual bus;
    // requestVisual() has already persisted them.
    visualBus.addListener(_onBus);
  }
  static final VisualModeStore instance = VisualModeStore._();

  // Separate renderer-family preference; native mode storage stays intact.
  static const neoKey = 'gs_one_neo_selected_v1';
  bool _neo = false;
  bool get useNeo => _neo;
  int _revision = 0;
  Future<void> _writes = Future<void>.value();

  void _apply(JarvisVisualMode m, bool neo) {
    final changedFamily = _neo != neo;
    final changedMode = value != m;
    _neo = neo;
    value = m;
    if (changedFamily && !changedMode) notifyListeners();
  }

  Future<void> _persist(JarvisVisualMode m, bool neo, {bool native = true}) {
    final next = _writes.then((_) async {
      final p = await SharedPreferences.getInstance();
      if (native) await p.setString(JarvisVisualModeHostState.storageKey, m.name);
      await p.setBool(neoKey, neo);
    });
    _writes = next.catchError((Object _) {});
    return next;
  }

  Future<void> selectNeo() async {
    ++_revision;
    _apply(value, true);
    await _persist(value, true, native: false);
  }

  void _onBus() {
    final m = visualBus.value?.mode;
    if (m == null) return;
    final v = JarvisVisualMode.tryParse(m);
    if (v == null) return;
    ++_revision;
    _apply(v, false);
    _persist(v, false, native: false).catchError((Object _) {});
  }

  bool _loaded = false;

  /// Restores the saved mode once per process.
  Future<void> ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    await load();
  }

  Future<void> load() async {
    final revision = _revision;
    final p = await SharedPreferences.getInstance();
    if (revision != _revision) return;
    final saved = p.getString(JarvisVisualModeHostState.storageKey);
    final native = JarvisVisualMode.parseOrCore(saved);
    // Fresh install (no family and no native model ever saved): factory is the
    // NEO Reactor. An owner who saved a native model keeps it (recovered 1.5.1).
    _apply(native, p.getBool(neoKey) ?? saved == null);
  }

  /// Puts the singleton into a known state for widget tests.
  @visibleForTesting
  void resetForTest({bool neo = false, JarvisVisualMode mode = JarvisVisualMode.core}) {
    ++_revision;
    _loaded = true;
    _apply(mode, neo);
  }

  Future<void> select(JarvisVisualMode m) async {
    if (!m.isSelectable) m = JarvisVisualMode.core;
    ++_revision;
    _apply(m, false);
    await _persist(m, false);
  }
}
