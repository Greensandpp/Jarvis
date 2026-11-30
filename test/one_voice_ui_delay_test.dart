import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/jarvis_v3/chat_interface_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final settings = ChatInterfaceSettings.instance;
  setUp(settings.resetForTest);

  // ONE 1.5.1 (recovered): owner requirement "auto-hide controls after 3s"
  // made 3 s the default; other delays stay selectable and persist.
  test('three second delay is the default; another delay persists after reload', () async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    expect(settings.delaySeconds, ChatInterfaceSettings.defaultDelaySeconds);
    expect(settings.delay, const Duration(seconds: 3));
    await settings.update(delaySeconds: 8);
    settings.resetForTest();
    await settings.load();
    expect(settings.delaySeconds, 8);
  });

  test('existing saved delays and disabled auto-hide remain unchanged', () async {
    for (final delay in [5, 8, 15, 30]) {
      SharedPreferences.setMockInitialValues({
        'v3_chat_auto_hide_delay_s': delay,
        'v3_chat_auto_hide': false,
      });
      await settings.load();
      expect(settings.delaySeconds, delay);
      expect(settings.autoHide, false);
    }
  });

  test('invalid delay falls back to the 3 s default', () async {
    SharedPreferences.setMockInitialValues({'v3_chat_auto_hide_delay_s': 1});
    await settings.load();
    expect(settings.delaySeconds, 3);
  });
}
