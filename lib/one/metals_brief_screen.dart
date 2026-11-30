import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/jarvis_tools_service.dart';
import '../services/settings_service.dart';
import '../services/voice_service.dart';
import 'brief_location.dart';
import 'brief_location_controls.dart';
import 'metals_brief.dart';
import 'metals_automation.dart';
import 'metals_research.dart';
import 'metals_research_screen.dart';
import 'todays_news.dart';

class MetalsBriefStore {
  static const _archive = 'one_metals_evidence_v1';
  static const alerts = metalsAlertsKey;
  static const voice = metalsVoiceKey;
  static final _notifications = FlutterLocalNotificationsPlugin();

  static String _checksum(String value) =>
      sha256.convert(utf8.encode(value)).toString();

  static Future<MetalsEvidence?> load(String scope) async {
    final prefs = await SharedPreferences.getInstance();
    final archive = prefs.getStringList(_archive) ?? [];
    for (final entry in archive.reversed) {
      final item = jsonDecode(entry) as Map<String, dynamic>;
      final value = item['packet'] as String;
      if (_checksum(value) != item['sha256']) {
        throw const FormatException('Saved evidence checksum mismatch.');
      }
      final data = MetalsEvidence.decode(value);
      if (data.market.scope == scope) return data;
    }
    return null;
  }

  static Future<void> save(String raw) async {
    MetalsEvidence.decode(raw);
    final prefs = await SharedPreferences.getInstance();
    final archive = prefs.getStringList(_archive) ?? [];
    final hash = _checksum(raw);
    if (archive.any((v) => (jsonDecode(v) as Map)['sha256'] == hash)) {
      throw const FormatException(
        'This evidence packet has already been imported.',
      );
    }
    final next = [
      ...archive.skip((archive.length - 29).clamp(0, 10000)),
      jsonEncode({'packet': raw, 'sha256': hash}),
    ];
    if (!await prefs.setStringList(_archive, next)) {
      throw const FormatException('The evidence could not be saved.');
    }
  }

  static Future<String> spokenSummary({bool tamil = false}) async {
    final missing = tamil
        ? 'உள்ளூர் தங்கம், வெள்ளி விலைகளுக்கான புதிய ஆதாரம் கிடைக்கவில்லை. காத்திருக்கவும்.'
        : 'Local gold and silver. WAIT. Current verified rates are unavailable.';
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final scope = (await BriefLocationService.instance.read())
          .currentAt(DateTime.now())
          ?.scope;
      if (scope == null) return missing;
      final data =
          prefs.getString(scopedMetalsKey(metalsSourceKey, scope)) == null &&
              prefs.getString(scopedMetalsKey(metalsFallbackKey, scope)) == null
          ? await load(scope)
          : await cachedAuthorizedMetals(scope: scope);

      if (data == null) return missing;
      final now = DateTime.now();
      final goldRow = data.week(now, metal: Metal.gold).first.quote;
      final silverRow = data.week(now, metal: Metal.silver).first.quote;
      final goldRate = data.isFresh(now, goldRow) ? goldRow?.gold22 : null;
      final silverRate = data.isFresh(now, silverRow)
          ? silverRow?.silver
          : null;
      if (goldRate == null && silverRate == null) return missing;
      final gold = data.decision(Metal.gold, now);
      final silver = data.decision(Metal.silver, now);
      String amount(int? paise) => paise == null
          ? (tamil ? 'கிடைக்கவில்லை' : 'unavailable')
          : (paise / 100).toStringAsFixed(2);
      return tamil
          ? '${data.market.city}. 22 கேரட் தங்கம் ஒரு கிராம் ${amount(goldRate)}. ${spokenMetalsSignal(gold.signal, true)}. '
                'வெள்ளி ஒரு கிராம் ${amount(silverRate)}. ${spokenMetalsSignal(silver.signal, true)}.'
          : '${data.market.city}. 22 carat gold per gram ${amount(goldRate)} rupees. ${gold.signal.label}. '
                'Silver per gram ${amount(silverRate)} rupees. ${silver.signal.label}.';
    } catch (_) {
      return missing;
    }
  }

  static Future<AndroidFlutterLocalNotificationsPlugin?> _android() async {
    await _notifications.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    return _notifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
  }

  static Future<bool> permitAlerts() async {
    final android = await _android();
    if (android == null) return false;
    return await android.areNotificationsEnabled() == true ||
        await android.requestNotificationsPermission() == true;
  }

  static Future<void> announce(MetalsEvidence? data, String scope) async {
    final voice = await dispatchMetalsAlerts(
      data,
      background: false,
      scope: scope,
    );
    if (voice != null) {
      await VoiceService.instance.speakIn(
        voice['text'] as String,
        languageTag: voice['language'] as String,
        neuralVoice: '',
        offlineOnly: true,
        female: true,
      );
    }
  }
}

class MetalsBriefScreen extends StatefulWidget {
  const MetalsBriefScreen({super.key});
  @override
  State<MetalsBriefScreen> createState() => _MetalsBriefScreenState();
}

class _MetalsBriefScreenState extends State<MetalsBriefScreen>
    with WidgetsBindingObserver {
  MetalsEvidence? _data;
  BriefLocation _location = const BriefLocation();
  bool _changingLocation = false;
  Future<List<String>>? _localContext;

  Future<List<String>> _loadLocalContext(BriefMarket market) async {
    if (!SettingsService.instance.allowExternalLookups) {
      return ['External weather and news lookups are disabled in Settings.'];
    }
    return Future.wait([
      JarvisToolsService.instance.getWeather(
        market.locality,
        expectedCity: market.city,
      ),
      getTodayNews(
        (tamil: false, topic: 'local'),
        market: market,
        externalLookups: true,
      ).then((brief) => brief.display),
    ]);
  }

  BriefMarket? get _market => _location.currentAt(DateTime.now());
  String? _status;
  bool _loading = true;
  bool _alerts = false;
  String _voice = 'off';
  String? _source;
  String? _fallback;
  bool _showManual = false;
  Map<String, dynamic> _schedule = const {};
  bool _freshSource = true;
  bool _fetching = false;
  bool _configuring = false;

  int get _morning => (_schedule['morning'] as int?) ?? 585;
  int get _afternoon => (_schedule['afternoon'] as int?) ?? 945;
  bool get _automatic => _schedule['enabled'] == true;
  String _clock(int minute) =>
      '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';
  String _next(String key) {
    final value = _schedule[key] as int?;
    return value == null || value <= 0
        ? 'Not scheduled'
        : metalsTime(DateTime.fromMillisecondsSinceEpoch(value, isUtc: true));
  }

  Future<void> _setSchedule(bool enabled, int morning, int afternoon) async {
    if (_configuring) return;
    if (morning >= afternoon) {
      setState(
        () => _status =
            'The morning review must be earlier than the afternoon review.',
      );
      return;
    }
    setState(() => _configuring = true);
    try {
      final status = await metalsChannel.invokeMapMethod<String, dynamic>(
        'configure',
        {'enabled': enabled, 'morning': morning, 'afternoon': afternoon},
      );
      if (mounted) setState(() => _schedule = status ?? const {});
    } on PlatformException {
      if (mounted) setState(() => _status = 'Android rejected the schedule.');
    } on MissingPluginException {
      if (mounted)
        setState(() => _status = 'Automatic scheduling requires Android.');
    } finally {
      if (mounted) setState(() => _configuring = false);
    }
  }

  Future<void> _editTime(bool morning) async {
    final minute = morning ? _morning : _afternoon;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
      helpText: 'Select review time (IST)',
    );
    if (time == null || !mounted) return;
    final chosen = time.hour * 60 + time.minute;
    await _setSchedule(
      _automatic,
      morning ? chosen : _morning,
      morning ? _afternoon : chosen,
    );
  }

  Future<void> _editSource({bool fallback = false}) async {
    final market = _market;
    if (market == null || market.country != 'IN') return;
    final key = scopedMetalsKey(
      fallback ? metalsFallbackKey : metalsSourceKey,
      market.scope,
    );
    final existing = fallback ? _fallback : _source;
    var value = existing ?? '';
    var approved = false;
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(
            fallback
                ? 'Authorized fallback source'
                : 'Authorized ${market.city} rate source',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                initialValue: value,
                keyboardType: TextInputType.url,
                onChanged: (input) => value = input,
                decoration: const InputDecoration(
                  labelText: 'HTTPS JSON endpoint',
                ),
              ),
              CheckboxListTile(
                value: approved,
                onChanged: (value) => update(() => approved = value == true),
                title: const Text(
                  'I have permission for automated use of this source.',
                ),
              ),
            ],
          ),
          actions: [
            if (existing != null)
              TextButton(
                onPressed: () => Navigator.pop(context, ''),
                child: const Text('Disconnect'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: approved ? () => Navigator.pop(context, value) : null,
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (result.isEmpty) {
        await prefs.remove(key);
      } else {
        final endpoint = authorizedMetalsEndpoint(result);
        final other = prefs.getString(
          scopedMetalsKey(
            fallback ? metalsSourceKey : metalsFallbackKey,
            market.scope,
          ),
        );
        if (other != null &&
            authorizedMetalsEndpoint(other).host == endpoint.host) {
          throw const FormatException(
            'The second feed must have a different publisher host.',
          );
        }
        if (!await prefs.setString(key, endpoint.toString()))
          throw const FormatException('Could not save source.');
      }
      await _refresh(checkPressure: result.isNotEmpty);
    } on FormatException catch (error) {
      if (mounted) setState(() => _status = error.message);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_changingLocation)
      unawaited(_refresh());
  }

  Future<void> _loadSchedule() async {
    try {
      final schedule = await metalsChannel.invokeMapMethod<String, dynamic>(
        'status',
      );
      if (mounted && schedule != null && !_configuring)
        setState(() => _schedule = schedule);
    } on Exception {
      // The history and approved snapshot are available without the scheduler.
    }
  }

  Future<void> _changeLocation(Future<void> Function() action) async {
    setState(() {
      _changingLocation = true;
      _data = null;
      _localContext = null;
      _status = null;
    });
    try {
      await action();
      await _refresh();
    } catch (_) {
      if (mounted) setState(() => _status = 'Could not save the location.');
    } finally {
      if (mounted) setState(() => _changingLocation = false);
    }
  }

  Future<void> _refresh({bool checkPressure = false}) async {
    if (_fetching) return;
    setState(() => _fetching = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final location = await BriefLocationService.instance.refresh();
      final market = location.currentAt(DateTime.now());
      final scope = market?.scope;
      final historicalScope = scope ?? location.market?.scope;
      String? pref(String key) => historicalScope == null
          ? null
          : prefs.getString(scopedMetalsKey(key, historicalScope));
      final endpoint = pref(metalsSourceKey);
      final fallback = pref(metalsFallbackKey);
      final hasFeed = endpoint != null || fallback != null;
      final locationChanged = scope != _market?.scope;
      final snapshot =
          scope != null &&
              hasFeed &&
              ((checkPressure && !_showManual) || locationChanged)
          ? await refreshMetalsSource(scope)
          : null;
      final data = historicalScope == null
          ? null
          : (_showManual && !locationChanged) || !hasFeed
          ? await MetalsBriefStore.load(historicalScope)
          : snapshot?.data ??
                await cachedAuthorizedMetals(
                  scope: historicalScope,
                  includeFailedSource: true,
                );
      final freshFromCache =
          scope != null &&
          (!hasFeed || await cachedAuthorizedMetals(scope: scope) != null);
      unawaited(_loadSchedule());
      if (!mounted) return;
      setState(() {
        _location = location;
        if (locationChanged || checkPressure || _localContext == null) {
          _localContext = market == null ? null : _loadLocalContext(market);
        }
        if (locationChanged && hasFeed) _showManual = false;
        _data = data;
        _source = endpoint;
        _fallback = fallback;
        _freshSource =
            scope != null &&
            (_showManual ||
                !hasFeed ||
                (snapshot == null
                    ? freshFromCache
                    : signalEligible(snapshot.status)));
        _alerts = prefs.getBool(MetalsBriefStore.alerts) ?? false;
        _voice = prefs.getString(MetalsBriefStore.voice) ?? 'off';
        _loading = false;
        if (snapshot != null) {
          _status = switch (snapshot.status) {
            'CORROBORATED' =>
              'Two comparable local sources agree within QA limits.',
            'RETAIL_CONFLICT' =>
              'Comparable retail sources disagree. Automated signals use WAIT.',
            'UNCONFIRMED_FALLBACK' =>
              'One source or an unmatched session is available as reference. Automated signals use WAIT.',
            'SINGLE_SOURCE' => 'One authorized retail source reviewed.',
            _ => 'Live source unavailable. Automated signals use WAIT.',
          };
        }
      });
      if (scope != null &&
          checkPressure &&
          (!_showManual || !hasFeed) &&
          (hasFeed || data != null)) {
        await MetalsBriefStore.announce(_freshSource ? data : null, scope);
      }
    } catch (_) {
      if (mounted)
        setState(() {
          _loading = false;
          _status = 'Could not verify the source or deliver the alert.';
        });
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  Future<void> _import() async {
    try {
      final raw = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
      if (raw == null || raw.isEmpty)
        throw const FormatException('Copy an evidence packet first.');
      final data = MetalsEvidence.decode(raw);
      if (data.market.scope != _market?.scope) {
        throw FormatException(
          'Select the packet’s market first: ${data.market.label}.',
        );
      }
      if (!mounted) return;
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Use this evidence packet?'),
          content: Text(
            '${data.publisher}\n${data.source.host}\n'
            '${data.market.label}\n${data.retail.length} local retail entries and ${data.context.length} market observations. '
            'Review the source before approving the packet.',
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
      );
      if (approved != true || !mounted) return;
      await MetalsBriefStore.save(raw);
      if (mounted)
        setState(() {
          _showManual = true;
          _status = 'Approved import saved and selected for manual review.';
        });
      await _refresh(checkPressure: true);
    } on FormatException catch (e) {
      if (mounted) setState(() => _status = e.message);
    } catch (_) {
      if (mounted)
        setState(() => _status = 'Could not read or save the evidence packet.');
    }
  }

  String _money(int? p) =>
      p == null ? 'Unavailable' : '₹${(p / 100).toStringAsFixed(2)}';

  Widget _trendSummary(Metal metal, DateTime now) {
    final data = _data;
    final trends = !_freshSource || data == null
        ? <RetailTrend>[]
        : localRetailTrends(data, metal, now);
    return ExpansionTile(
      title: const Text('7 / 30 / 90 day retail history'),
      children: [
        for (final days in [7, 30, 90])
          Builder(
            builder: (_) {
              final trend = trends
                  .where((item) => item.days == days)
                  .firstOrNull;
              return ListTile(
                title: Text('$days-day comparison'),
                subtitle: Text(
                  trend == null
                      ? 'Comparable evidence unavailable'
                      : '${trend.percent.toStringAsFixed(2)}% · ${trend.fromDay} to ${trend.toDay}',
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _card(Metal metal, DateTime now) {
    final rows =
        _data?.week(now, metal: metal) ??
        [
          for (var i = 0; i < 7; i++)
            (
              day: metalsDay(now.subtract(Duration(days: i))),
              quote: null as RetailMetalsQuote?,
            ),
        ];
    final latest = rows.first.quote;
    final fresh = _freshSource && _data?.isFresh(now, latest) == true;
    final decision =
        (_freshSource ? _data?.decision(metal, now) : null) ??
        (
          signal: MetalSignal.wait,
          reason:
              'DATA UNAVAILABLE · matching local retail evidence is required.',
        );
    final gold = metal == Metal.gold;
    final change = _data?.change(now, (q) => q.rate(metal));
    final secondary = gold ? _data?.change(now, (q) => q.gold24) : null;
    String delta(QuoteChange x) =>
        '${x.paise >= 0 ? '+' : '−'}${_money(x.paise.abs())} '
        '(${x.percent >= 0 ? '+' : ''}${x.percent.toStringAsFixed(2)}%) · vs ${x.fromDay}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              gold ? 'Gold' : 'Silver',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            Text(
              decision.signal.label,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            Text(decision.reason),
            const SizedBox(height: 8),
            Text(
              fresh
                  ? 'Published today · ${metalsTime(latest!.at)}'
                  : 'Fresh retail quote unavailable',
            ),
            if (_data case final data?)
              TextButton(
                onPressed: () => launchUrl(
                  data.source,
                  mode: LaunchMode.externalApplication,
                ),
                child: Text(data.publisher),
              ),
            if (change != null)
              Text('${gold ? '22K' : 'Silver'} ${delta(change)}'),
            if (secondary != null) Text('24K ${delta(secondary)}'),
            Text(
              'GST ${latest?.tax == null ? 'unavailable' : '${latest!.tax! / 100}%'} · making per gram ${_money(latest?.making)}',
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: [
                  const DataColumn(label: Text('Date (IST)')),
                  if (gold) ...const [
                    DataColumn(label: Text('22K / g')),
                    DataColumn(label: Text('24K / g')),
                    DataColumn(label: Text('22K / 8 g')),
                  ] else ...const [
                    DataColumn(label: Text('Per g')),
                    DataColumn(label: Text('Per kg')),
                  ],
                ],
                rows: [
                  for (final row in rows)
                    DataRow(
                      cells: [
                        DataCell(Text(row.day)),
                        if (gold) ...[
                          DataCell(Text(_money(row.quote?.gold22))),
                          DataCell(Text(_money(row.quote?.gold24))),
                          DataCell(
                            Text(
                              _money(
                                row.quote?.gold22 == null
                                    ? null
                                    : row.quote!.gold22! * 8,
                              ),
                            ),
                          ),
                        ] else ...[
                          DataCell(Text(_money(row.quote?.silver))),
                          DataCell(
                            Text(
                              _money(
                                row.quote?.silver == null
                                    ? null
                                    : row.quote!.silver! * 1000,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                ],
              ),
            ),
            _trendSummary(metal, now),
            ExpansionTile(
              title: const Text('Market evidence'),
              children: [
                for (final item
                    in _data?.currentContext(metal, now) ?? <MarketEvidence>[])
                  ListTile(
                    title: Text('${item.market.name} · ${item.direction.name}'),
                    subtitle: Text(
                      '${item.summary}\n${item.publisher} · ${metalsTime(item.at)}',
                    ),
                    onTap: () => launchUrl(
                      item.url,
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                if ((_data?.currentContext(metal, now) ?? []).isEmpty)
                  const ListTile(title: Text('Current context unavailable.')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: const Text('JARVIS Daily Brief')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          BriefLocationControls(
            location: _location,
            enabled: !_fetching && !_changingLocation,
            update: _changeLocation,
          ),
          if (_market == null && _data != null)
            Text('${_data!.market.label} · historical reference only'),
          if (_market != null && _market!.country != 'IN')
            const Text(
              'Local retail feed format currently supports INR in India. Global references remain available.',
            ),
          ListTile(
            title: const Text('Local metals feed'),
            subtitle: Text(
              _source ?? 'No authorized automated feed configured',
            ),
            onTap: _fetching || _changingLocation || _market?.country != 'IN'
                ? null
                : () => _editSource(),
          ),
          ListTile(
            title: const Text('Second local feed'),
            subtitle: Text(_fallback ?? 'Optional independent corroboration'),
            onTap: _fetching || _changingLocation || _market?.country != 'IN'
                ? null
                : () => _editSource(fallback: true),
          ),
          if (_source != null || _fallback != null)
            SwitchListTile(
              title: const Text('Review approved import'),
              subtitle: const Text(
                'Manual view. Scheduled reviews continue using authorized feeds.',
              ),
              value: _showManual,
              onChanged: _fetching
                  ? null
                  : (value) {
                      setState(() => _showManual = value);
                      _refresh();
                    },
            ),
          ListTile(
            title: const Text('Metals research'),
            subtitle: const Text(
              'Global spot, history, policy news and lab-made gold research',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const MetalsResearchScreen(),
              ),
            ),
          ),

          SwitchListTile(
            title: const Text('Automatic reviews (IST)'),
            subtitle: const Text(
              'Android can delay scheduled work when idle or restricted.',
            ),
            value: _automatic,
            onChanged: _configuring
                ? null
                : (enabled) => _setSchedule(enabled, _morning, _afternoon),
          ),
          ListTile(
            title: Text('Morning · ${_clock(_morning)}'),
            subtitle: Text(_next('nextMorning')),
            onTap: _configuring ? null : () => _editTime(true),
          ),
          ListTile(
            title: Text('Afternoon · ${_clock(_afternoon)}'),
            subtitle: Text(_next('nextAfternoon')),
            onTap: _configuring ? null : () => _editTime(false),
          ),
          if (_market case final market?)
            ExpansionTile(
              title: Text('Weather and local news · ${market.city}'),
              children: [
                FutureBuilder(
                  key: ValueKey(market.scope),
                  future: _localContext,
                  builder: (context, snapshot) {
                    final lines = snapshot.data;
                    if (snapshot.hasError)
                      return const Text(
                        'Local weather and news are unavailable.',
                      );
                    if (lines == null ||
                        snapshot.connectionState != ConnectionState.done) {
                      return const Text('Checking local weather and news…');
                    }
                    return Padding(
                      padding: const EdgeInsets.all(12),
                      child: SelectableText(lines.join('\n\n')),
                    );
                  },
                ),
              ],
            ),
          if (_schedule['lastOutcome'] != null)
            Text(
              'Last automatic run · ${_next('lastAt')} · ${_schedule['lastOutcome']}',
            ),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: _fetching ? null : _import,
                child: const Text('Import evidence from clipboard'),
              ),
              OutlinedButton(
                onPressed: _loading || _fetching
                    ? null
                    : () => _refresh(checkPressure: true),
                child: const Text('Review current evidence'),
              ),
            ],
          ),
          if (_status != null) Text(_status!),
          if (_loading) const LinearProgressIndicator(),
          if (!_loading)
            for (final metal in Metal.values) _card(metal, now),
          SwitchListTile(
            title: const Text('Significant signal notifications'),
            subtitle: const Text(
              'Alerts on material signal changes. Tap Listen to hear a background alert after unlocking.',
            ),
            value: _alerts,
            onChanged: (value) async {
              try {
                final enabled = value && await MetalsBriefStore.permitAlerts();
                final prefs = await SharedPreferences.getInstance();
                await prefs.setBool(MetalsBriefStore.alerts, enabled);
                if (mounted)
                  setState(() {
                    _alerts = enabled;
                    if (value && !enabled)
                      _status =
                          'Android notification permission is unavailable.';
                  });
              } catch (_) {
                if (mounted)
                  setState(
                    () => _status = 'Could not enable notification alerts.',
                  );
              }
            },
          ),
          if (_alerts)
            DropdownButtonFormField<String>(
              initialValue: _voice,
              decoration: const InputDecoration(
                labelText: 'Voice alert language',
              ),
              items: const [
                DropdownMenuItem(value: 'off', child: Text('Silent')),
                DropdownMenuItem(value: 'ta-IN', child: Text('Tamil')),
                DropdownMenuItem(value: 'en-IN', child: Text('English')),
              ],
              onChanged: (v) async {
                final prefs = await SharedPreferences.getInstance();
                await prefs.setString(MetalsBriefStore.voice, v ?? 'off');
                if (mounted) setState(() => _voice = v ?? 'off');
              },
            ),
        ],
      ),
    );
  }
}
