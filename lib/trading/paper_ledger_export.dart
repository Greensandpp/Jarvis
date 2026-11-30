import 'paper_read_only_client.dart';

typedef PaperLedgerMonth = ({
  String month,
  int sessions,
  num? opening,
  num? closing,
  num? net,
});

/// Exports values from the validated PAPER ledger. Missing amounts remain blank.
String? buildPaperLedgerCsv(PaperSnapshot snapshot) {
  final rows = _ledgerRows(snapshot);
  if (rows.isEmpty) return null;
  final summary = snapshot.data['summary'];
  return [
    'Date,Daily P&L (INR),EOD Capital (INR),NIFTY P&L (INR),SENSEX P&L (INR)',
    for (final row in rows)
      [
        row['day'],
        _amount(row['net']),
        _amount(row['closing']),
        _amount(row['nifty']),
        _amount(row['sensex']),
      ].join(','),
    if (summary is Map<String, dynamic>) ...[
      '',
      'Starting capital (INR),${_amount(summary['start'])}',
      'Ending capital (INR),${_amount(summary['end'])}',
      'Net change (INR),${_amount(summary['net'])}',
      'Return (%),${_amount(summary['ret'])}',
    ],
    '',
    'Recorded month,Sessions,Opening capital (INR),Latest EOD capital (INR),Net P&L (INR)',
    for (final month in _monthlyRows(rows))
      [
        month.month,
        month.sessions,
        _amount(month.opening),
        _amount(month.closing),
        _amount(month.net),
      ].join(','),
    '',
  ].join('\r\n');
}

List<PaperLedgerMonth> recordedPaperLedgerMonths(PaperSnapshot snapshot) =>
    _monthlyRows(_ledgerRows(snapshot));

List<Map<String, dynamic>> _ledgerRows(PaperSnapshot snapshot) {
  final rows = snapshot.data['rows'];
  if (rows is! List) return [];
  final dayFormat = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  final dates = <String>{};
  final valid = <Map<String, dynamic>>[];
  for (final row in rows.whereType<Map<String, dynamic>>()) {
    final day = row['day'];
    if (day is! String ||
        !dayFormat.hasMatch(day) ||
        DateTime.tryParse(day)?.toIso8601String().split('T').first != day) {
      continue;
    }
    if (!dates.add(day)) return [];
    valid.add(row);
  }
  return valid
    ..sort((a, b) => (a['day'] as String).compareTo(b['day'] as String));
}

List<PaperLedgerMonth> _monthlyRows(List<Map<String, dynamic>> rows) {
  final byMonth = <String, List<Map<String, dynamic>>>{};
  for (final row in rows) {
    final month = (row['day'] as String).substring(0, 7);
    (byMonth[month] ??= []).add(row);
  }
  return [
    for (final group in byMonth.entries)
      (
        month: group.key,
        sessions: group.value.length,
        opening: _number(group.value.first['opening']),
        closing: _number(group.value.last['closing']),
        net: _completeTotal(group.value),
      ),
  ];
}

num? _completeTotal(List<Map<String, dynamic>> rows) {
  num total = 0;
  for (final row in rows) {
    final net = _number(row['net']);
    if (net == null) return null;
    total += net;
  }
  return _number(total);
}

num? _number(Object? value) => value is num && value.isFinite ? value : null;

String _amount(Object? value) => _number(value)?.toStringAsFixed(2) ?? '';
