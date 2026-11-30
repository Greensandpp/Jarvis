import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../trading/paper_read_only_client.dart';
import '../../jarvis_v3/one_neo_renderer.dart';

/// First native workspace integration. Both tabs share a single read-only
/// request session. Original animated Command Center renderer is a separate
/// integration gate; this page does not pretend to be that renderer.
class OneReadOnlyWorkspace extends StatefulWidget {
  const OneReadOnlyWorkspace({super.key, this.initialTrading = false});
  final bool initialTrading;

  @override
  State<OneReadOnlyWorkspace> createState() => _OneReadOnlyWorkspaceState();
}

class _OneReadOnlyWorkspaceState extends State<OneReadOnlyWorkspace> {
  static const _store = MethodChannel('greensoil/paper_credentials');
  String? _pairingHash, _pairingError;
  bool _pairingBusy = false;
  final _client = PaperReadOnlyClient();
  final _snapshots = <String, PaperSnapshot>{};
  final _errors = <String, String>{};
  late bool _trading = widget.initialTrading;
  bool _busy = false;
  bool _pb7 = false;
  bool _sourceChanged = false;

  // Original Command Center IDs, from src/data/modules.ts.
  static const _agents = <(String, String)>[
    ('ORACLE', 'AI Analyst Agent'),
    ('VECTOR', 'Indicator Agent'),
    ('RELAY', 'Telegram Agent'),
    ('LEDGER', 'P&L Ledger Agent'),
    ('PULSE', 'Market Intelligence Agent'),
    ('PILOT', 'Trading Bot Agent'),
    ('SENTINEL', 'Risk Management Agent'),
    ('NEXUS', 'Data & Sync Agent'),
    ('AEGIS', 'Security Agent'),
  ];

  @override
  void initState() {
    super.initState();
    _pair('hash');
  }

  Future<void> _pair(String action) async {
    if (_pairingBusy || _busy) return;
    if (action == 'forget') {
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Forget local pairing?'),
          content: const Text('Server access must be revoked separately by the owner.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Forget')),
          ],
        ),
      );
      if (!mounted || yes != true || _busy || _pairingBusy) return;
    }
    setState(() {
      _pairingBusy = true;
      _pairingError = null;
      _pairingHash = null;
      _snapshots.clear();
      _errors.clear();
      _sourceChanged = false;
    });
    try {
      if (action == 'forget') {
        if (await _store.invokeMethod<bool>('forget') != true) {
          throw const FormatException('FORGET_FAILED');
        }
      } else {
        final hash = await _store.invokeMethod<String>(action);
        if (hash != null && !RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) {
          throw const FormatException('INVALID_HASH');
        }
        if (mounted) setState(() => _pairingHash = hash);
      }
    } catch (_) {
      if (mounted) setState(() => _pairingError = 'Secure pairing unavailable. Review or forget and pair again.');
    } finally {
      if (mounted) setState(() => _pairingBusy = false);
    }
  }

  Future<void> _refresh() async {
    if (_busy || _pairingBusy || _pairingHash == null || (_trading && _pb7)) return;
    setState(() {
      _busy = true;
      _snapshots.clear();
      _errors.clear();
      _sourceChanged = false;
    });
    try {
      final credential = await _store.invokeMethod<String>('read');
      if (!mounted) return;
      if (credential == null || !PaperReadOnlyClient.validCredential(credential)) {
        setState(() => _errors['status'] = 'Secure read-only pairing unavailable.');
        return;
      }
      // Status must attest read-only mode before any other endpoint is fetched.
      for (final endpoint in PaperReadOnlyClient.endpoints) {
        if (!mounted) return;
        try {
          final snapshot = await _client.get(endpoint, credential);
          if (!mounted) return;
          final status = _snapshots['status'];
          if (endpoint != 'status' &&
              (status == null || !snapshot.matchesStatus(status))) {
            // Do not retain earlier successful responses from a mixed refresh.
            setState(() {
              _sourceChanged = true;
              _snapshots.clear();
              _errors.clear();
              _errors['status'] =
                  'SOURCE / SESSION CHANGED — all results discarded. Refresh again.';
            });
            break;
          }
          setState(() => _snapshots[endpoint] = snapshot);
        } catch (_) {
          if (!mounted) return;
          setState(() => _errors[endpoint] =
              'Unavailable: authentication, network, server or contract check failed.');
          if (endpoint == 'status') break;
        }
      }
    } catch (_) {
      if (mounted) setState(() => _errors['status'] = 'Secure credential could not be read.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Map<String, dynamic> _object(dynamic value) =>
      value is Map<String, dynamic> ? value : const {};
  List<dynamic> _list(dynamic value) => value is List ? value : const [];
  String _value(dynamic value) {
    if (value is num && value.isFinite) return value.toString();
    if (value is String && value.isNotEmpty) return value;
    if (value is bool) return value ? 'Yes' : 'No';
    return '—';
  }
  String _ist(DateTime at) {
    final t = at.toUtc().add(const Duration(hours: 5, minutes: 30));
    return t.toIso8601String().replaceFirst('T', ' ').split('.').first;
  }
  String _snapshotAge(DateTime at) {
    final seconds = DateTime.now().difference(at).inSeconds;
    if (seconds < 0) return 'Clock discrepancy — timestamp in future';
    if (seconds > 75) return 'STALE snapshot · $seconds s at display time';
    return 'Snapshot age at display time: $seconds s · not a live quote';
  }
  String _money(dynamic value) =>
      value is num && value.isFinite ? '₹${value.toStringAsFixed(2)}' : '—';
  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(child: Text(label)),
      const SizedBox(width: 12),
      Expanded(child: Text(value, textAlign: TextAlign.end)),
    ]),
  );
  Widget _section(String title, String endpoint, List<Widget> children, {bool showWhenUnavailable = false}) {
    final snapshot = _snapshots[endpoint];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          if (snapshot == null)
            Text(_errors[endpoint] ?? 'NOT CONNECTED — no verified response.')
          else ...[
            Text('Recorded snapshot · ${_ist(snapshot.generatedAt)} IST',
                style: const TextStyle(fontSize: 11)),
            Text(_snapshotAge(snapshot.generatedAt),
                style: const TextStyle(fontSize: 11)),
            Text('Source: ${_value(snapshot.source['ledger'])} · ${_value(snapshot.source['ledger_status'])}',
                style: const TextStyle(fontSize: 11)),
            const Divider(),
            ...children,
            for (final missing in snapshot.unavailable.take(20))
              Text('Unavailable: ${_value(_object(missing)['field'])} — ${_value(_object(missing)['reason'])}',
                  style: const TextStyle(fontSize: 11)),
          ],
          if (snapshot == null && showWhenUnavailable) ...children,
        ]),
      ),
    );
  }
  Map<String, dynamic> _data(String endpoint) =>
      _snapshots[endpoint]?.data ?? const {};

  List<Widget> _commandCenter() {
    final agents = _data('agents');
    return [
      OutlinedButton.icon(
        key: const ValueKey('one-command-animated'),
        icon: const Icon(Icons.psychology_outlined),
        label: const Text('Open original animated Command Center'),
        onPressed: _busy ? null : () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => Scaffold(
            appBar: AppBar(title: const Text('Command Center · Visual workspace')),
            body: const OneNeoRenderer(command: true),
          )),
        ),
      ),
      const Text('Nine original read-only agent identities. '
          'Verified records stay in this native dashboard.'),
      _section('Command Center · agent evidence', 'agents', [
        for (final agent in _agents)
          Builder(builder: (context) {
            final a = _object(agents[agent.$1]);
            final evidence = _list(a['evidence']);
            return ExpansionTile(
              key: ValueKey('one-agent-${agent.$1}'),
              title: Text('${agent.$1} · ${agent.$2}'),
              subtitle: Text(a.isEmpty ? 'UNVERIFIED' :
                'Source: ${_value(a['source'])}'),
              children: [
                if (evidence.isEmpty)
                  ListTile(title: Text('No verified evidence: ${_value(a['reason'])}')),
                for (final item in evidence.take(30))
                  ListTile(
                    title: Text(_value(_object(item)['name'])),
                    subtitle: Text('${_value(_object(item)['state'])} · '
                      '${_value(_object(item)['at'])}\n${_value(_object(item)['evidence'])}')),
              ],
            );
          }),
      ], showWhenUnavailable: true),
    ];
  }

  List<Widget> _dashboard() {
    final status = _data('status');
    final metrics = _object(status['metrics']);
    final market = _object(_data('market')['indices']);
    final trades = _list(_data('trades')['trades']);
    final rows = _list(_data('ledger')['rows']);
    final summary = _object(_data('ledger')['summary']);
    final risk = _data('risk');
    final config = _object(status['config']);
    final session = _snapshots['status']?.session ?? const {};
    return [
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: false, label: Text('Groww PAPER')),
          ButtonSegment(value: true, label: Text('PB7')),
        ],
        selected: {_pb7},
        onSelectionChanged: _busy ? null : (s) => setState(() => _pb7 = s.first),
      ),
      if (_pb7)
        const Card(child: Padding(padding: EdgeInsets.all(14), child: Text(
          'PB7 · NOT CONFIGURED. Separate verified read-only source required. '
          'Groww figures are never reused as PB7 figures.')))
      else ...[
        _section('Account & session', 'status', [
          _row('Session date', _value(session['date'])),
          _row('Market session', _value(session['state'])),
          _row('Closed P&L', _money(metrics['realised'])),
          _row('Running P&L estimate', _money(metrics['unrealised'])),
          _row('Running estimate complete', _value(metrics['unrealised_complete'])),
          _row('Current capital', _money(metrics['current_capital'])),
          _row('Free capital', _money(metrics['free'])),
          _row('Deployed capital', _money(metrics['deployed'])),
          _row('Fees', _money(metrics['fees'])),
          _row('Win rate (source value)', _value(metrics['win_rate'])),
          _row('Deployment', _value(_snapshots['status']?.source['deployment_commit'])),
          _row('Wins / losses', '${_value(metrics['wins'])} / ${_value(metrics['losses'])}'),
          _row('Open / unresolved', '${_value(metrics['open'])} / ${_value(metrics['unresolved'])}'),
          _row('Halt', _value(status['halt'])),
        ]),
        _section('Recorded index samples — not live quotes', 'market', [
          for (final index in ['NIFTY', 'SENSEX']) ...[
            _row(index, _value(_object(market[index])['value'])),
            _row('Recorded at', _value(_object(market[index])['received_at'])),
            _row('Label', _value(_object(market[index])['label'])),
          ],
        ]),
        _section('PAPER positions & trades', 'trades', [
          if (trades.isEmpty) const Text('No rows in this response.'),
          for (final item in trades.take(50))
            Builder(builder: (context) {
              final t = _object(item);
              return ExpansionTile(
                title: Text('${_value(t['index_sym'])} · ${_value(t['contract'])}'),
                subtitle: Text('${_value(t['state'])} · Qty ${_value(t['qty'])} · '
                  '${_value(t['entry_time'])}'),
                children: [
                  for (final field in const <(String,String)>[
                    ('Strike','strike'), ('Expiry','expiry'), ('Side','option_type'),
                    ('Entry premium','entry_price'), ('Recorded LTP','ltp'),
                    ('Quote time','ltp_time'), ('Index entry reference','entry_ref'),
                    ('Structural SL','initial_stop'), ('Current stop / TSL','stop'),
                    ('Targets touched','touched'), ('Exit premium','exit_price'),
                    ('Exit time','exit_time'), ('Exit reason','exit_reason'),
                    ('Planned risk','planned_risk'), ('Mark basis','mark_basis'),
                  ]) _row(field.$1, _value(t[field.$2])),
                  _row('Targets (source values)', _list(t['targets']).map(_value).join(', ')),
                  _row('Closed net P&L', _money(t['net_pnl'])),
                  _row('Running estimate', _money(t['running_estimate'])),
                ],
              );
            }),
          if (trades.length > 50) const Text('Showing first 50 rows of this response.'),
          _row('Total reported by API', _value(_data('trades')['total'])),
        ]),
        _section('Historical P&L · date / daily / EOD capital', 'ledger', [
          _row('Starting capital', _money(summary['start'])),
          _row('Ending capital', _money(summary['end'])),
          _row('Net change', _money(summary['net'])),
          _row('Return (source value)', _value(summary['ret'])),
          _row('Days reported', _value(summary['days'])),
          const Divider(),
          if (rows.isEmpty) const Text('No rows in this response.'),
          for (final item in rows.take(50))
            Builder(builder: (context) {
              final row = _object(item);
              return ListTile(
                title: Text(_value(row['day'])),
                subtitle: Text('NIFTY ${_money(row['nifty'])} · SENSEX ${_money(row['sensex'])}\n'
                    'Daily ${_money(row['net'])} · EOD ${_money(row['closing'])}\n'
                    'Phase: ${_value(row['phase'])} · Unresolved: ${_value(row['unresolved'])}'),
              );
            }),
          if (rows.length > 50) const Text('Showing first 50 rows of this response.'),
        ]),
        _section('Risk controls · read-only', 'risk', [
          _row('Max entry risk (status config)', _money(config['max_risk'])),
          _row('Daily stop (status config)', _money(config['daily_stop'])),
          _row('Open positions', _value(risk['open_positions'])),
          _row('Open planned risk', _money(risk['open_planned_risk'])),
          _row('Marked P&L (estimate)', _money(risk['marked_pnl'])),
          _row('Distance to daily trigger', _money(risk['distance_to_daily_trigger'])),
          _row('Halt', _value(risk['halt'])),
        ]),
        _section('Signal decisions', 'signals', [
          for (final item in _list(_data('signals')['signals']).take(30))
            ListTile(title: Text(_value(_object(item)['symbol'])),
              subtitle: Text('${_value(_object(item)['decision'])} · ${_value(_object(item)['reason'])}')),
        ]),
        _section('EOD reports', 'reports', [
          for (final item in _list(_data('reports')['eod']).take(30))
            ListTile(title: Text(_value(_object(item)['day'])),
                subtitle: const Text('Report record received; export integration pending.')),
        ]),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_trading ? 'Trading Dashboard' : 'GreenSoil Command Center')),
    body: ListView(padding: const EdgeInsets.all(12), children: [
      const Text('PAPER · READ-ONLY · no orders or automated refresh'),
      const SizedBox(height: 8),
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: false, label: Text('Command Center')),
          ButtonSegment(value: true, label: Text('Trading')),
        ],
        selected: {_trading},
        onSelectionChanged: _busy ? null : (s) => setState(() => _trading = s.first),
      ),
      const SizedBox(height: 12),
      ExpansionTile(
        title: Text(_pairingHash == null ? 'Pair this phone' : 'Phone pairing created · server acceptance unverified'),
        subtitle: const Text('Groww PAPER read-only app API'),
        children: [
          if (_pairingError != null) Text(_pairingError!),
          if (_pairingHash != null) ...[
            SelectableText(_pairingHash!),
            const Text('Owner: register only this SHA-256 as GS_APP_READONLY_TOKEN_SHA256. Do not replace another active credential without approval.'),
            TextButton.icon(
              onPressed: _busy || _pairingBusy ? null : () async {
                final hash = _pairingHash;
                if (hash != null) await Clipboard.setData(ClipboardData(text: hash));
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy pairing hash'),
            ),
          ] else
            TextButton(
              onPressed: _busy || _pairingBusy ? null : () => _pair('create'),
              child: const Text('Create secure phone pairing'),
            ),
          TextButton(
            onPressed: _busy || _pairingBusy ? null : () => _pair('forget'),
            child: const Text('Forget local pairing'),
          ),
          const Text('Encrypted with Android Keystore. No broker keys or passwords.'),
        ],
      ),
      const SizedBox(height: 8),
      FilledButton.icon(
        key: const ValueKey('one-paper-refresh'),
        onPressed: _busy || _pairingBusy || _pairingHash == null || (_trading && _pb7) ? null : _refresh,
        icon: const Icon(Icons.refresh),
        label: Text(_busy ? 'Reading recorded snapshots…' : 'Refresh Groww PAPER'),
      ),
      if (_errors['status'] != null) Text(_errors['status']!),
      if (_sourceChanged) const Text('All dashboard and agent figures remain unavailable until a consistent refresh succeeds.'),
      const SizedBox(height: 12),
      ...(_trading ? _dashboard() : _commandCenter()),
    ]),
  );
}
