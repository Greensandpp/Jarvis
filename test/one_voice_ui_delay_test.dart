import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/jarvis_v3/chat_interface_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final settings = ChatInterfaceSettings.instance;
  setUp(settings.resetForTest);

  test('three second delay is selectable and persists after reload', () async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    expect(settings.delaySeconds, 8);
    await settings.update(delaySeconds: 3);
    expect(settings.delay, const Duration(seconds: 3));
    settings.resetForTest();
    await settings.load();
    expect(settings.delaySeconds, 3);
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

  test('invalid delay falls back to original default', () async {
    SharedPreferences.setMockInitialValues({'v3_chat_auto_hide_delay_s': 1});
    await settings.load();
    expect(settings.delaySeconds, 8);
  });
}
