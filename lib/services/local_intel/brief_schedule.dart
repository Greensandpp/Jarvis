import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Morning and afternoon Gold & Silver brief reminders (IST). The reminder
/// opens JARVIS; the Gold, Silver & Local page fetches fresh prices when opened; the notification itself
/// never carries a price, because nothing runs in the background to fetch one.
class BriefSchedule {
  BriefSchedule._();
  static final instance = BriefSchedule._();
  static const _kOn = 'local_intel_brief_on_v1';
  static const _kMorning = 'local_intel_brief_morning_v1';
  static const _kAfternoon = 'local_intel_brief_afternoon_v1';
  static const morningId = 9450, afternoonId = 15450;
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// Minutes after midnight IST.
  static const defaultMorning = 9 * 60 + 45, defaultAfternoon = 15 * 60 + 45;

  Future<({bool on, int morning, int afternoon})> load() async {
    final p = await SharedPreferences.getInstance();
    return (
      on: p.getBool(_kOn) ?? false,
      morning: p.getInt(_kMorning) ?? defaultMorning,
      afternoon: p.getInt(_kAfternoon) ?? defaultAfternoon,
    );
  }

  /// Next IST occurrence of [minutes] after [now], as a UTC instant.
  static DateTime nextIst(int minutes, DateTime now) {
    final istNow = now.toUtc().add(const Duration(hours: 5, minutes: 30));
    var at = DateTime.utc(istNow.year, istNow.month, istNow.day, minutes ~/ 60, minutes % 60);
    if (!at.isAfter(istNow)) at = at.add(const Duration(days: 1));
    return at.subtract(const Duration(hours: 5, minutes: 30));
  }

  Future<void> _init() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    await _plugin.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    _ready = true;
  }

  /// Saves the choice and (re)schedules. Returns a sentence for the owner.
  Future<String> save({required bool on, required int morning, required int afternoon}) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kOn, on);
    await p.setInt(_kMorning, morning);
    await p.setInt(_kAfternoon, afternoon);
    return apply(ask: true);
  }

  /// Called on save (may ask for notification permission) and whenever the
  /// app opens ([ask] false: never prompts).
  Future<String> apply({bool ask = false}) async {
    final s = await load();
    try {
      await _init();
      await _plugin.cancel(id: morningId);
      await _plugin.cancel(id: afternoonId);
      if (!s.on) return 'Gold & Silver reminders are off.';
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      final allowed = ask
          ? await android?.requestNotificationsPermission() ?? true
          : await android?.areNotificationsEnabled() ?? true;
      if (!allowed) return 'Notifications are not allowed for JARVIS, so reminders cannot appear.';
      final ist = tz.getLocation('Asia/Kolkata');
      const details = NotificationDetails(android: AndroidNotificationDetails(
        'gold_silver_brief', 'Gold & Silver brief',
        channelDescription: 'Morning and afternoon reminder to open the Gold & Silver brief',
        importance: Importance.high, priority: Priority.high,
        visibility: NotificationVisibility.public,
      ));
      for (final (id, minutes) in [(morningId, s.morning), (afternoonId, s.afternoon)]) {
        await _plugin.zonedSchedule(
          id: id,
          title: 'Gold & Silver brief',
          body: 'Tap to fetch today\'s prices, change and signal with evidence.',
          scheduledDate: tz.TZDateTime.from(nextIst(minutes, DateTime.now()), ist),
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          matchDateTimeComponents: DateTimeComponents.time,
          payload: 'local_intel',
        );
      }
      String hm(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
      return 'Reminders set for ${hm(s.morning)} and ${hm(s.afternoon)} IST. Android may deliver them a few minutes late to save battery.';
    } catch (_) {
      return 'Reminders could not be scheduled on this phone.';
    }
  }
}
