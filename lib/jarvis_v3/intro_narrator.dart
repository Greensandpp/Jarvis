import 'dart:async';

import '../services/voice_service.dart';

/// Speaks the original cinematic intro lines with the device voice, one at a
/// time, in the order the original intro sequencer announces them.
///
/// The script is the owner-approved wording recovered from GreenSoil Command
/// Center 1.0.41 (versionCode 141). The embedded page only sends a field key;
/// the text spoken always comes from here, never from the page.
class IntroNarrator {
  IntroNarrator({required this.language, Future<void> Function(String text, String languageTag)? speak,
      Future<void> Function()? stop})
      : _speak = speak ?? _deviceSpeak,
        _stop = stop ?? VoiceService.instance.stopSpeaking;

  /// en, ta or tanglish.
  final String language;
  final Future<void> Function(String text, String languageTag) _speak;
  final Future<void> Function() _stop;
  Future<void> _queue = Future<void>.value();
  bool _cancelled = false;
  final spoken = <String>[];

  static const script = <String, Map<String, String>>{
    'en': {
      'greeting': 'GreenSoil Command Center initializing.',
      'activation': 'Neural Core activated.',
      'connecting': 'Connecting agents.',
      'allInit': 'All agent initialization complete. Neural network ready.',
      'unverified': 'GreenSoil Command Center interface ready.',
      'welcome': "Welcome back, Boss. I'm ready to assist you.",
      'operational': 'Now GreenSoil Command Center fully operational.',
      'warning': 'Warning. Some agents report problems. Please check notifications.',
    },
    'ta': {
      'greeting': 'கிரீன் சாயில் கமாண்ட் சென்டர் தொடங்குகிறது.',
      'activation': 'நியூரல் கோர் செயல்பாட்டில் உள்ளது.',
      'connecting': 'ஏஜென்ட்கள் இணைக்கப்படுகின்றன.',
      'allInit': 'அனைத்து ஏஜென்ட்களும் தயார். நியூரல் நெட்வொர்க் தயார்.',
      'unverified': 'கிரீன் சாயில் கமாண்ட் சென்டர் இடைமுகம் தயார்.',
      'welcome': 'மீண்டும் வருக பாஸ். உதவ நான் தயார்.',
      'operational': 'கிரீன் சாயில் கமாண்ட் சென்டர் முழுமையாக இயங்குகிறது.',
      'warning': 'எச்சரிக்கை. சில ஏஜென்ட்களில் பிரச்சனை உள்ளது.',
    },
    'tanglish': {
      'greeting': 'GreenSoil Command Center start aagudhu.',
      'activation': 'Neural Core activate aayiduchu.',
      'connecting': 'Agents connect panrom.',
      'allInit': 'Ella agents-um ready. Neural network ready.',
      'unverified': 'GreenSoil Command Center interface ready.',
      'welcome': 'Welcome back Boss. Unakku help panna naan ready.',
      'operational': 'GreenSoil Command Center ippo fully operational.',
      'warning': 'Warning. Sila agents-la problem irukku. Notifications paaru.',
    },
  };

  /// Maps the owner's reply-language setting to an intro language.
  static String languageFor(String replyLanguage) => switch (replyLanguage) {
        'tamil' => 'ta',
        'tanglish' => 'tanglish',
        _ => 'en',
      };

  String get languageTag => language == 'ta' ? 'ta-IN' : 'en-IN';
  bool get welcomed => spoken.contains('welcome');

  static Future<void> _deviceSpeak(String text, String tag) => VoiceService.instance.speakIn(
      text, languageTag: tag, neuralVoice: '', female: true);

  /// Queues the line; lines never overlap and are never cut by the next one.
  void line(String field) {
    final text = script[language]?[field];
    if (text == null || _cancelled) return;
    spoken.add(field);
    _queue = _queue.then((_) async {
      if (_cancelled) return;
      try {
        await _speak(text, languageTag);
      } catch (_) {
        // A missing voice leaves the captions, which the page always shows.
      }
    });
  }

  /// Skip / leave: stop at once and drop anything queued.
  Future<void> cancel() async {
    _cancelled = true;
    await _stop();
  }

  /// Completes when every queued line has been spoken.
  Future<void> get drained => _queue;
}
