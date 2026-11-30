import '../widgets/jarvis_visual_mode_host.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/settings_service.dart';
import 'language.dart';
import 'visual_bus.dart';

/// Offline shortcuts: answered on the phone with no AI and no internet.
/// Everything else goes to the tool-calling brain.
class LocalIntents {
  LocalIntents._();


  static String _t(ReplyLanguage l, String en, String ta, String tg) =>
      switch (l) { ReplyLanguage.tamil => ta, ReplyLanguage.tanglish => tg, ReplyLanguage.english => en };

  static String offlineHelp(ReplyLanguage l) => _t(l,
      'Offline I can still tell the time and date, switch visuals (say "switch to APEX"), and change reply language or voice.',
      'இணையம் இல்லாமலும் நேரம், தேதி, காட்சி மாற்றம், மொழி மற்றும் குரல் மாற்றம் செய்ய முடியும்.',
      'Offline-la kooda time, date sollalam, visual maathalam ("APEX-ku maathu"), language and voice maathalam.');

  /// Returns a reply, or null when the brain should handle it.
  static Future<String?> handle(String text, ReplyLanguage lang) async {
    final t = text.toLowerCase().trim();
    final s = SettingsService.instance;
    final now = DateTime.now();

    final handoff = RegExp(r'^(open|launch|use) (chatgpt|gemini)( app)?$').firstMatch(t);
    if (handoff != null) {
      final app = handoff.group(2)!;
      final ok = await launchUrl(Uri.parse(app == 'chatgpt' ? 'https://chatgpt.com/' : 'https://gemini.google.com/'),
          mode: LaunchMode.externalApplication);
      return ok ? 'Opened $app through its official app or website. Continue there using your account; API credits are separate.'
          : 'Could not open $app. Open its official app manually.';
    }

    // Time / date (EN, Tamil script, Tanglish)
    if (RegExp(r"^(what('s)?( is)?( the)? )?time( now| is it| please)?\??$|^time enna|^mani enna|^இப்போ மணி|^நேரம் என்ன|^என்ன நேரம்").hasMatch(t)) {
      final hm = DateFormat('h:mm a').format(now);
      return _t(lang, 'It is $hm.', 'இப்போது நேரம் $hm.', 'Ippo time $hm.');
    }
    if (RegExp(r"^(what('s| is) )?(today'?s )?date( today)?\??$|^inniki (enna )?date|^இன்று தேதி|^இன்னைக்கு தேதி").hasMatch(t)) {
      final d = DateFormat('EEEE, d MMMM yyyy').format(now);
      return _t(lang, 'Today is $d.', 'இன்று $d.', 'Inniki $d.');
    }

    // Visual switching: "switch to apex", "mira mode", "APEX-ku maathu", "show office".
    // AIRA and Serpent are excluded by owner decision and are not recognised.
    final vm = RegExp(r'\b(golden core|gold core|golden energy core|multicolou?r core|multicolou?r orb|golden humanoid|humanoid|core|jarvis core|arc|office|agent office|apex|mira)\b').firstMatch(t);
    final switchVerb = RegExp(r'\b(switch|change|show|open|mode|maathu|maathu|maattu|மாற்று|காட்டு|style|visual|look)\b').hasMatch(t) ||
        t.split(RegExp(r'\s+')).length <= 3;
    if (vm != null && switchVerb && !t.contains('?') && !t.startsWith('what')) {
      var mode = vm.group(1)!;
      mode = switch (mode) {
        'jarvis core' || 'arc' => 'core',
        'golden core' || 'gold core' || 'golden energy core' => 'goldenCore',
        'multicolor core' || 'multicolour core' || 'multicolor orb' || 'multicolour orb' => 'multicolourCore',
        'golden humanoid' || 'humanoid' => 'goldenHumanoid',
        'agent office' => 'office',
        _ => mode,
      };
      await requestVisual(mode: mode);
      final name = JarvisVisualMode.values.firstWhere((m) => m.name == mode).label.toUpperCase();
      return _t(lang, 'Switched to $name.', '$name காட்சிக்கு மாற்றினேன்.', '$name-ku maathiten.');
    }

    // Reply language
    final lm = RegExp(r'^(reply|speak|talk|pesu|pesunga|பேசு)( to me| with me| in| only)*\s*(tamil|english|tanglish|தமிழ்)|(\btamil|english|tanglish|தமிழ்)(\s?-?la|ில்)? ?(pesu|pesunga|பேசு|reply|mode)')
        .firstMatch(t);
    if ((lm != null && t.split(RegExp(r'\s+')).length <= 6) || t == 'auto language') {
      final want = t.contains('tanglish') ? 'tanglish' : (t.contains('tamil') || t.contains('தமிழ்')) ? 'tamil'
          : t.contains('english') ? 'english' : 'auto';
      await s.setReplyLanguage(want);
      final l2 = resolveReplyLanguage(want, text);
      return _t(l2, 'Okay, I will reply in $want.', 'சரி, இனி தமிழில் பதில் சொல்கிறேன்.', 'Seri, ippo irundhu Tanglish-la pesuren.');
    }

    if (RegExp(r'^(use|switch to|select|change to) (ryan|tamil male|tamil female)( voice)?$').hasMatch(t)) {
      final voice = t.contains('ryan') ? 'en-GB-RyanNeural' :
          t.contains('female') ? 'ta-IN-PallaviNeural' : 'ta-IN-ValluvarNeural';
      await s.setJarvisNeuralVoice(voice);
      await s.setPreferFemaleVoice(voice.contains('Pallavi'));
      return 'Selected $voice. Neural speech requires online TTS consent; availability is not guaranteed.';
    }

    // Voice gender
    if (RegExp(r'\b(female|girl|woman|lady|pen) (voice|kural)|பெண் குரல்').hasMatch(t)) {
      await s.setPreferFemaleVoice(true);
      return _t(lang, 'Female voice selected.', 'பெண் குரல் தேர்ந்தெடுக்கப்பட்டது.', 'Female voice set panniten.');
    }
    if (RegExp(r'\b(male|man|boy|aan) (voice|kural)|ஆண் குரல்').hasMatch(t)) {
      await s.setPreferFemaleVoice(false);
      return _t(lang, 'Default voice selected.', 'இயல்பு குரல் தேர்ந்தெடுக்கப்பட்டது.', 'Default voice set panniten.');
    }
    return null;
  }
}
