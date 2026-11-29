import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import '../lib/trading/paper_read_only_client.dart';

Map<String, dynamic> fixture() => {
  'schema': 'gscc.api.v1', 'schema_version': 1, 'endpoint': 'status',
  'generated_at': '2026-11-29T04:00:00Z',
  'session': {'date': '2026-11-29', 'state': 'WEEKEND'},
  'source': {'mode': 'PAPER', 'ledger': 'fixture', 'ledger_status': 'SYNTHETIC'},
  'data': {'api': {'read_only': true}, 'metrics': {'realised': 42}},
  'unavailable': [],
};

void main() {
  test('valid recorded PAPER status preserves values', () {
    final parsed = PaperSnapshot.parse(jsonEncode(fixture()), 'status');
    expect(parsed.data['metrics']['realised'], 42);
    expect(parsed.session['state'], 'WEEKEND');
  });
  test('same source and session snapshots agree', () {
    final status = PaperSnapshot.parse(jsonEncode(fixture()), 'status');
    final f = fixture()..['endpoint'] = 'trades';
    expect(PaperSnapshot.parse(jsonEncode(f), 'trades').matchesStatus(status), true);
  });
  test('midnight and redeployment source changes cannot mix with status', () {
    final status = PaperSnapshot.parse(jsonEncode(fixture()), 'status');
    final f = fixture()..['endpoint'] = 'trades';
    f['session']['date'] = '2026-11-30';
    expect(PaperSnapshot.parse(jsonEncode(f), 'trades').matchesStatus(status), false);
    f['session']['date'] = '2026-11-29';
    f['source']['deployment_commit'] = 'different';
    expect(PaperSnapshot.parse(jsonEncode(f), 'trades').matchesStatus(status), false);
    f['source'].remove('deployment_commit');
    f['source']['ledger'] = 'other-ledger';
    expect(PaperSnapshot.parse(jsonEncode(f), 'trades').matchesStatus(status), false);
  });
  test('wrong endpoint rejected', () {
    expect(() => PaperSnapshot.parse(jsonEncode(fixture()), 'trades'),
        throwsFormatException);
  });
  test('wrong schema rejected', () {
    final f = fixture()..['schema_version'] = 2;
    expect(() => PaperSnapshot.parse(jsonEncode(f), 'status'),
        throwsFormatException);
  });
  test('live execution source rejected', () {
    final f = fixture();
    f['source']['mode'] = 'LIVE';
    expect(() => PaperSnapshot.parse(jsonEncode(f), 'status'),
        throwsFormatException);
  });
  test('read only attestation required', () {
    final f = fixture();
    f['data']['api']['read_only'] = false;
    expect(() => PaperSnapshot.parse(jsonEncode(f), 'status'),
        throwsFormatException);
  });
  test('missing timezone rejected', () {
    final f = fixture()..['generated_at'] = '2026-11-29T09:30:00';
    expect(() => PaperSnapshot.parse(jsonEncode(f), 'status'),
        throwsFormatException);
  });
  test('credential format rejects password and empty value', () {
    expect(PaperReadOnlyClient.validCredential('password'), false);
    expect(PaperReadOnlyClient.validCredential(''), false);
    expect(PaperReadOnlyClient.validCredential('gscc_${List.filled(43, 'a').join()}'), true);
  });
  test('unapproved endpoint is rejected before network', () async {
    await expectLater(PaperReadOnlyClient().get('orders', ''),
        throwsFormatException);
  });
}
