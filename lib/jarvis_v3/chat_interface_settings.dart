import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Appearance -> Chat Interface, plus the introduction preferences.
/// Stored on the device only.
class ChatInterfaceSettings extends ChangeNotifier {
  ChatInterfaceSettings._();
  static final ChatInterfaceSettings instance = ChatInterfaceSettings._();

  /// Allowed auto-hide delays, in seconds.
  static const delays = [3, 5, 8, 15, 30];
  static const defaultDelaySeconds = 3;

  static const _kAutoHide = 'v3_chat_auto_hide';
  static const _kDelay = 'v3_chat_auto_hide_delay_s';
  static const _kGlow = 'v3_chat_glow';
  static const _kFont = 'v3_chat_font_scale';
  static const _kOpacity = 'v3_chat_opacity';
  static const _kShowSpeaking = 'v3_chat_show_while_speaking';
  static const _kSave = 'v3_chat_save_history';
  static const _kIntro = 'v3_intro_enabled';
  // v2 key: owner decision (30 Nov 2026) is voice and boot sound ON by
  // default; the old key was saved as false by every settings save.
  static const _kIntroSound = 'v3_intro_voice_sound_v2';
  static const _kReduce = 'v3_reduce_motion';

  static const qualities = ['ultra', 'high', 'balanced', 'battery'];
  String quality = 'balanced';
  bool autoHide = true;
  int delaySeconds = defaultDelaySeconds;
  double glow = 0.6; // 0..1
  double fontScale = 1.0; // 0.85..1.4
  double opacity = 0.55; // bubble fill opacity 0.2..0.9
  bool showWhileSpeaking = true;
  bool saveHistory = true;
  bool introEnabled = true;
  bool introSound = true;
  bool reduceMotion = false;
  bool _loaded = false;
  bool get loaded => _loaded;

  Duration get delay => Duration(seconds: delaySeconds);

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final q = p.getString('v3_render_quality');
    quality = qualities.contains(q) ? q! : 'balanced';
    autoHide = p.getBool(_kAutoHide) ?? true;
    final d = p.getInt(_kDelay) ?? defaultDelaySeconds;
    delaySeconds = delays.contains(d) ? d : defaultDelaySeconds;
    glow = (p.getDouble(_kGlow) ?? 0.6).clamp(0.0, 1.0);
    fontScale = (p.getDouble(_kFont) ?? 1.0).clamp(0.85, 1.4);
    opacity = (p.getDouble(_kOpacity) ?? 0.55).clamp(0.2, 0.9);
    showWhileSpeaking = p.getBool(_kShowSpeaking) ?? true;
    saveHistory = p.getBool(_kSave) ?? true;
    introEnabled = p.getBool(_kIntro) ?? true;
    introSound = p.getBool(_kIntroSound) ?? true;
    reduceMotion = p.getBool(_kReduce) ?? false;
    _loaded = true;
    notifyListeners();
  }

  Future<void> update({
    String? quality,
    bool? autoHide,
    int? delaySeconds,
    double? glow,
    double? fontScale,
    double? opacity,
    bool? showWhileSpeaking,
    bool? saveHistory,
    bool? introEnabled,
    bool? introSound,
    bool? reduceMotion,
  }) async {
    if (quality != null && qualities.contains(quality)) this.quality = quality;
    if (autoHide != null) this.autoHide = autoHide;
    if (delaySeconds != null && delays.contains(delaySeconds))
      this.delaySeconds = delaySeconds;
    if (glow != null) this.glow = glow.clamp(0.0, 1.0);
    if (fontScale != null) this.fontScale = fontScale.clamp(0.85, 1.4);
    if (opacity != null) this.opacity = opacity.clamp(0.2, 0.9);
    if (showWhileSpeaking != null) this.showWhileSpeaking = showWhileSpeaking;
    if (saveHistory != null) this.saveHistory = saveHistory;
    if (introEnabled != null) this.introEnabled = introEnabled;
    if (introSound != null) this.introSound = introSound;
    if (reduceMotion != null) this.reduceMotion = reduceMotion;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString('v3_render_quality', this.quality);
    await p.setBool(_kAutoHide, this.autoHide);
    await p.setInt(_kDelay, this.delaySeconds);
    await p.setDouble(_kGlow, this.glow);
    await p.setDouble(_kFont, this.fontScale);
    await p.setDouble(_kOpacity, this.opacity);
    await p.setBool(_kShowSpeaking, this.showWhileSpeaking);
    await p.setBool(_kSave, this.saveHistory);
    await p.setBool(_kIntro, this.introEnabled);
    await p.setBool(_kIntroSound, this.introSound);
    await p.setBool(_kReduce, this.reduceMotion);
  }

  @visibleForTesting
  void resetForTest() {
    quality = 'balanced';
    autoHide = true;
    delaySeconds = defaultDelaySeconds;
    glow = 0.6;
    fontScale = 1.0;
    opacity = 0.55;
    showWhileSpeaking = true;
    saveHistory = true;
    introEnabled = true;
    introSound = true;
    reduceMotion = false;
    _loaded = true;
  }
}
