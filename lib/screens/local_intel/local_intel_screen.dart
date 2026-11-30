import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../services/local_intel/brief_schedule.dart';
import '../../services/local_intel/local_feeds.dart';
import '../../services/local_intel/local_place.dart';
import '../../services/local_intel/metals.dart';
import '../../services/settings_service.dart';
import '../../services/voice_service.dart';

/// Gold & Silver Intelligence, location, weather and Tamil news.
/// Every value shows its source and time; nothing is estimated or invented.
class LocalIntelScreen extends StatefulWidget {
  const LocalIntelScreen({super.key, this.places, this.feeds, this.metals, this.autoRefresh = true});
  final LocalPlaceService? places;
  final LocalFeeds? feeds;
  final MetalsService? metals;
  final bool autoRefresh;

  @override
  State<LocalIntelScreen> createState() => _LocalIntelScreenState();
}

class _LocalIntelScreenState extends State<LocalIntelScreen> {
  late final places = widget.places ?? LocalPlaceService.instance;
  late final feeds = widget.feeds ?? LocalFeeds.instance;
  late final metals = widget.metals ?? MetalsService.instance;

  LocalPlace? _place;
  Sourced<Weather>? _weather;
  Sourced<List<NewsItem>>? _news;
  List<MetalDay> _days = const [];
  String? _metalError;
  String? _note;
  bool _busy = false;
  ({bool on, int morning, int afternoon})? _brief;

  bool get _tamil => SettingsService.instance.replyLanguage == 'tamil';
  static final _inr = NumberFormat.currency(locale: 'en_IN', symbol: '₹', decimalDigits: 0);
  static final _time = DateFormat('d MMM, h:mm a');

  @override
  void initState() {
    super.initState();
    _load(refresh: widget.autoRefresh);
  }

  Future<void> _load({bool refresh = false, bool force = false}) async {
    setState(() => _busy = true);
    try {
      _place = await places.current();
      _days = await metals.history();
      _brief = await BriefSchedule.instance.load().catchError((_) =>
          (on: false, morning: BriefSchedule.defaultMorning, afternoon: BriefSchedule.defaultAfternoon));
      if (refresh) {
        final r = await metals.refresh();
        _days = r.days;
        _metalError = r.error;
        if (_place != null) _weather = await feeds.weather(_place!, force: force);
        _news = await feeds.tamilNews(city: _place?.city, force: force);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  MetalDay? get _today => _days.isEmpty ? null : _days.last.date == MetalsService.istDate(DateTime.now()) ? _days.last : null;

  SignalResult _signal(double? Function(MetalDay) pick) {
    final series = _days.map(pick).whereType<double>().toList();
    final last = _days.where((d) => pick(d) != null).map((d) => d.fetchedAt).whereType<DateTime>().lastOrNull;
    return metalSignal(series, latestAt: last, now: DateTime.now(), sources: MetalsService.sourcesFor(_today));
  }

  Future<void> _detect() async {
    setState(() => _busy = true);
    final r = await places.detect(language: _tamil ? 'ta' : 'en');
    if (!mounted) return;
    setState(() {
      _note = r.message;
      _busy = false;
    });
    if (r.place != null) await _load(refresh: true, force: true);
  }

  Future<void> _pickCity() async {
    final chosen = await showDialog<LocalPlace>(context: context, builder: (_) => _CitySearch(places: places));
    if (chosen == null) return;
    await places.chooseManual(chosen);
    setState(() => _note = 'City set to ${chosen.label}.');
    await _load(refresh: true, force: true);
  }

  Future<void> _enterLocal() async {
    final ok = await showDialog<bool>(context: context, builder: (_) => _LocalRateDialog(metals: metals));
    if (ok == true) await _load();
  }

  Future<void> _speakBrief() async {
    final t = _today;
    final g = _signal((d) => d.gold24Spot);
    final parts = <String>[];
    if (_tamil) {
      if (t?.gold22Spot != null) parts.add('22 கேரட் தங்கம் சர்வதேச விலை அடிப்படையில் கிராமுக்கு ${t!.gold22Spot!.round()} ரூபாய்.');
      if (t?.silverSpot != null) parts.add('வெள்ளி கிராமுக்கு ${t!.silverSpot!.round()} ரூபாய்.');
      parts.add('சமிக்ஞை: ${g.signal.tamil}.');
      if (_weather != null) parts.add('${_place?.city ?? ''} வானிலை ${_weather!.value.temperatureC.round()} டிகிரி, ${Weather.describe(_weather!.value.code, tamil: true)}.');
    } else {
      if (t?.gold22Spot != null) parts.add('22 karat gold spot equivalent is ${t!.gold22Spot!.round()} rupees per gram.');
      if (t?.silverSpot != null) parts.add('Silver is ${t!.silverSpot!.round()} rupees per gram.');
      parts.add('Gold signal: ${g.signal.label.toLowerCase()}.');
      if (_weather != null) parts.add('Weather in ${_place?.city ?? 'your city'}: ${_weather!.value.temperatureC.round()} degrees, ${Weather.describe(_weather!.value.code)}.');
    }
    if (t == null) parts.insert(0, _tamil ? 'இன்றைய விலை இன்னும் கிடைக்கவில்லை.' : 'Today\'s price is not available yet.');
    await VoiceService.instance.speakIn(parts.join(' '),
        languageTag: _tamil ? 'ta-IN' : 'en-IN', neuralVoice: '', female: true);
  }

  String _pct(double? a, double? b) {
    if (a == null || b == null || b == 0) return '–';
    final v = (a - b) / b * 100;
    return '${v >= 0 ? '+' : ''}${v.toStringAsFixed(2)}%';
  }

  Widget _card(String title, List<Widget> children, {Key? key}) => Card(
        key: key,
        margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            ...children,
          ]),
        ),
      );

  Widget _source(String source, DateTime at, {bool cached = false}) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text('Source: $source · ${_time.format(at.toLocal())}${cached ? ' · saved copy' : ''}',
            style: Theme.of(context).textTheme.bodySmall),
      );

  Widget _metalsCard() {
    final t = _today;
    final prev = _days.length >= 2 ? _days[_days.length - 2] : null;
    final g = _signal((d) => d.gold24Spot), s = _signal((d) => d.silverSpot);
    final week = _days.length > 7 ? _days.sublist(_days.length - 7) : _days;
    Widget row(String k, String v, [String? ch]) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [Expanded(child: Text(k)), Text(v), if (ch != null) SizedBox(width: 78, child: Text(ch, textAlign: TextAlign.end))]),
        );
    return _card('Gold & Silver', key: const ValueKey('li-metals'), [
      if (_metalError != null) Text(_metalError!, style: const TextStyle(color: Colors.orangeAccent)),
      if (t == null)
        const Text('No price saved for today yet. Pull down to refresh.')
      else ...[
        const Text('International spot equivalent (no import duty, GST or making charges)'),
        row('Gold 24K / gram', _inr.format(t.gold24Spot ?? 0), _pct(t.gold24Spot, prev?.gold24Spot)),
        row('Gold 22K / gram', _inr.format(t.gold22Spot ?? 0), _pct(t.gold22Spot, prev?.gold22Spot)),
        row('Sovereign (8 g 22K)', _inr.format(t.sovereignSpot ?? 0)),
        row('Silver / gram', _inr.format(t.silverSpot ?? 0), _pct(t.silverSpot, prev?.silverSpot)),
        row('Silver / kg', _inr.format(t.silverKgSpot ?? 0)),
        if (t.fetchedAt != null) _source('gold-api.com spot, USD-INR ${t.usdInr?.toStringAsFixed(2)} (open.er-api.com)', t.fetchedAt!),
        const Divider(),
        Text('Local jeweller rate (you entered)', style: Theme.of(context).textTheme.labelLarge),
        if (t.local22 == null && t.local24 == null && t.localSilver == null)
          const Text('Not entered today. Local retail rates are never guessed.')
        else ...[
          if (t.local22 != null) row('22K / gram', _inr.format(t.local22), 'spot ${_pct(t.local22, t.gold22Spot)}'),
          if (t.local24 != null) row('24K / gram', _inr.format(t.local24), 'spot ${_pct(t.local24, t.gold24Spot)}'),
          if (t.localSilver != null) row('Silver / gram', _inr.format(t.localSilver), 'spot ${_pct(t.localSilver, t.silverSpot)}'),
          Text('Source: ${t.localSource ?? 'not named'}', style: Theme.of(context).textTheme.bodySmall),
        ],
      ],
      Align(alignment: Alignment.centerLeft, child: TextButton.icon(
          key: const ValueKey('li-local-rate'), onPressed: _enterLocal,
          icon: const Icon(Icons.edit_note), label: const Text('Enter today\'s local rate'))),
      const Divider(),
      for (final (name, r) in [('Gold', g), ('Silver', s)]) ...[
        Text('$name signal: ${r.signal.label}${_tamil ? ' (${r.signal.tamil})' : ''}',
            key: ValueKey('li-signal-$name'), style: const TextStyle(fontWeight: FontWeight.w700)),
        for (final e in r.evidence) Text('• $e', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 6),
      ],
      if (week.isNotEmpty) ...[
        const Divider(),
        Text('Last ${week.length} day(s), 22K / gram spot', style: Theme.of(context).textTheme.labelLarge),
        for (final d in week.reversed)
          row(d.date, d.gold22Spot == null ? '–' : _inr.format(d.gold22Spot), d.local22 == null ? null : 'local ${_inr.format(d.local22)}'),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final w = _weather;
    return Scaffold(
      appBar: AppBar(title: const Text('Gold, Silver & Local'), actions: [
        IconButton(key: const ValueKey('li-speak'), tooltip: 'Speak brief', onPressed: _speakBrief, icon: const Icon(Icons.record_voice_over)),
        IconButton(tooltip: 'Refresh', onPressed: _busy ? null : () => _load(refresh: true, force: true), icon: const Icon(Icons.refresh)),
      ]),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: () => _load(refresh: true, force: true),
          child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            if (_busy) const LinearProgressIndicator(),
            if (_note != null) Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: Text(_note!)),
            _card('Location', key: const ValueKey('li-location'), [
              Text(_place == null
                  ? 'No location yet. Allow approximate location or pick your city; both are optional.'
                  : '${_place!.label}${_place!.source == 'manual' ? ' (chosen by you)' : ' (approximate, from this phone)'}'),
              Wrap(spacing: 8, children: [
                OutlinedButton.icon(key: const ValueKey('li-detect'), onPressed: _busy ? null : _detect,
                    icon: const Icon(Icons.my_location), label: const Text('Detect my location')),
                OutlinedButton.icon(key: const ValueKey('li-city'), onPressed: _busy ? null : _pickCity,
                    icon: const Icon(Icons.search), label: const Text('Pick city')),
              ]),
            ]),
            _card('Weather', key: const ValueKey('li-weather'), [
              if (_place == null) const Text('Set a location to see local weather.')
              else if (w == null) const Text('Weather is unavailable right now and no saved copy exists.')
              else ...[
                Text('${w.value.temperatureC.toStringAsFixed(1)}°C · ${Weather.describe(w.value.code, tamil: _tamil)}',
                    style: Theme.of(context).textTheme.headlineSmall),
                Text([
                  if (w.value.minC != null && w.value.maxC != null) 'Today ${w.value.minC!.round()}–${w.value.maxC!.round()}°C',
                  if (w.value.rainChance != null) 'rain chance ${w.value.rainChance}%',
                  if (w.value.humidity != null) 'humidity ${w.value.humidity}%',
                  if (w.value.windKmh != null) 'wind ${w.value.windKmh} km/h',
                ].join(' · ')),
                _source(w.source, w.fetchedAt, cached: w.cached),
              ],
            ]),
            _metalsCard(),
            _card('Gold & Silver reminders', key: const ValueKey('li-brief'), [
              if (_brief == null) const Text('Loading…') else ...[
                SwitchListTile(
                  key: const ValueKey('li-brief-on'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Morning and afternoon reminder'),
                  subtitle: const Text('Tapping it opens JARVIS; open Gold, Silver & Local for fresh prices. Re-set each time the app opens.'),
                  value: _brief!.on,
                  onChanged: (v) => _saveBrief(on: v),
                ),
                for (final (label, morning) in [('Morning', true), ('Afternoon', false)])
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(label),
                    trailing: Text(_hm(morning ? _brief!.morning : _brief!.afternoon)),
                    onTap: () => _pickTime(morning),
                  ),
              ],
            ]),
            _card('Tamil news', key: const ValueKey('li-news'), [
              if (_news == null) const Text('News is unavailable right now and no saved copy exists.')
              else if (_news!.value.isEmpty) const Text('No stories returned.')
              else ...[
                for (final n in _news!.value)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(n.title),
                    subtitle: Text('${n.source}${n.published == null ? '' : ' · ${_time.format(n.published!.toLocal())}'}'),
                    onTap: () => launchUrl(Uri.parse(n.link), mode: LaunchMode.externalApplication),
                  ),
                _source(_news!.source + (_place == null ? ' top stories' : ' · ${_place!.city}'), _news!.fetchedAt, cached: _news!.cached),
              ],
            ]),
          ]),
        ),
      ),
    );
  }

  static String _hm(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')} IST';

  Future<void> _pickTime(bool morning) async {
    final cur = morning ? _brief!.morning : _brief!.afternoon;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: cur ~/ 60, minute: cur % 60));
    if (t == null) return;
    final m = t.hour * 60 + t.minute;
    await _saveBrief(morning: morning ? m : null, afternoon: morning ? null : m);
  }

  Future<void> _saveBrief({bool? on, int? morning, int? afternoon}) async {
    final b = _brief!;
    final msg = await BriefSchedule.instance.save(
        on: on ?? b.on, morning: morning ?? b.morning, afternoon: afternoon ?? b.afternoon);
    final next = await BriefSchedule.instance.load();
    if (mounted) setState(() { _brief = next; _note = msg; });
  }
}

class _CitySearch extends StatefulWidget {
  const _CitySearch({required this.places});
  final LocalPlaceService places;
  @override
  State<_CitySearch> createState() => _CitySearchState();
}

class _CitySearchState extends State<_CitySearch> {
  final _q = TextEditingController();
  List<LocalPlace> _results = const [];
  String? _error;

  Future<void> _search() async {
    try {
      final r = await widget.places.search(_q.text);
      setState(() { _results = r; _error = r.isEmpty ? 'No matching city.' : null; });
    } catch (_) {
      setState(() => _error = 'City search is unavailable right now. Check the internet connection.');
    }
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Pick your city'),
        content: SizedBox(width: 360, child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(key: const ValueKey('li-city-query'), controller: _q, autofocus: true,
              textInputAction: TextInputAction.search, onSubmitted: (_) => _search(),
              decoration: InputDecoration(hintText: 'City or town', suffixIcon: IconButton(onPressed: _search, icon: const Icon(Icons.search)))),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!)),
          Flexible(child: ListView(shrinkWrap: true, children: [
            for (final p in _results)
              ListTile(title: Text(p.city), subtitle: Text([p.district, p.state, p.country].whereType<String>().join(', ')),
                  onTap: () => Navigator.pop(context, p)),
          ])),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
      );
}

class _LocalRateDialog extends StatefulWidget {
  const _LocalRateDialog({required this.metals});
  final MetalsService metals;
  @override
  State<_LocalRateDialog> createState() => _LocalRateDialogState();
}

class _LocalRateDialogState extends State<_LocalRateDialog> {
  final _g22 = TextEditingController(), _g24 = TextEditingController(), _ag = TextEditingController(), _src = TextEditingController();
  String? _error;

  @override
  void dispose() {
    for (final c in [_g22, _g24, _ag, _src]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _num(TextEditingController c) {
    final v = double.tryParse(c.text.replaceAll(',', '').trim());
    return v != null && v > 0 ? v : null;
  }

  Future<void> _save() async {
    final g22 = _num(_g22), g24 = _num(_g24), ag = _num(_ag);
    if (g22 == null && g24 == null && ag == null) return setState(() => _error = 'Enter at least one rate per gram.');
    if (_src.text.trim().isEmpty) return setState(() => _error = 'Name where the rate came from (shop, newspaper, app).');
    await widget.metals.setLocal(gold22: g22, gold24: g24, silver: ag, source: _src.text);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    Widget f(String label, TextEditingController c, {bool number = true}) => TextField(
        controller: c, keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
        decoration: InputDecoration(labelText: label));
    return AlertDialog(
      title: const Text('Today\'s local rate'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        f('22K gold, ₹ per gram', _g22),
        f('24K gold, ₹ per gram', _g24),
        f('Silver, ₹ per gram', _ag),
        f('Source (required)', _src, number: false),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: const TextStyle(color: Colors.orangeAccent))),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(key: const ValueKey('li-local-save'), onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
