import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Owner-triggered, read-only adapter for the existing Groww PAPER app API.
/// No polling, order routes, cloud AI, credentials on disk, or WebView secrets.
/// The original phone credential must be provisioned separately by the owner.
class PaperSnapshot {
  const PaperSnapshot(this.generatedAt, this.session, this.source, this.data,
      this.unavailable);
  final DateTime generatedAt;
  final Map<String, dynamic> session, source, data;
  final List<dynamic> unavailable;

  /// A refresh may straddle midnight or a worker redeployment. Do not
  /// combine account status with records from a different session/source.
  bool matchesStatus(PaperSnapshot status) =>
      session['date'] == status.session['date'] &&
      source['ledger'] == status.source['ledger'] &&
      source['deployment_commit'] == status.source['deployment_commit'];

  static Map<String, dynamic> object(dynamic value) {
    if (value is! Map<String, dynamic>) {
      throw const FormatException('INVALID_OBJECT');
    }
    return value;
  }

  static PaperSnapshot parse(String body, String endpoint) {
    final e = object(jsonDecode(body));
    final timestamp = e['generated_at'];
    final at = timestamp is String ? DateTime.tryParse(timestamp) : null;
    if (e['schema'] != 'gscc.api.v1' || e['schema_version'] != 1 ||
        e['endpoint'] != endpoint || at == null ||
        !(timestamp is String &&
          RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(timestamp)) ||
        e['unavailable'] is! List) {
      throw const FormatException('CONTRACT_MISMATCH');
    }
    final source = object(e['source']);
    final data = object(e['data']);
    final session = object(e['session']);
    if (source['mode'] is! String ||
        (source['mode'] as String).toUpperCase() != 'PAPER' ||
        source['ledger'] is! String || session['date'] is! String) {
      throw const FormatException('PAPER_SOURCE_REQUIRED');
    }
    if (endpoint == 'status' && object(data['api'])['read_only'] != true) {
      throw const FormatException('READ_ONLY_REQUIRED');
    }
    return PaperSnapshot(at, session, source, data, e['unavailable'] as List);
  }
}

class PaperReadOnlyClient {
  static const origin = 'https://gs-groww-audit-worker-production.up.railway.app';
  static const endpoints = ['status', 'agents', 'market', 'trades',
    'ledger', 'signals', 'risk', 'reports'];
  static const _maxBytes = 2 * 1024 * 1024;

  static bool validCredential(String value) =>
      RegExp(r'^gscc_[A-Za-z0-9_-]{43}$').hasMatch(value);

  Future<PaperSnapshot> get(String endpoint, String credential) async {
    if (!endpoints.contains(endpoint)) {
      throw const FormatException('ENDPOINT_NOT_ALLOWED');
    }
    if (!validCredential(credential)) {
      throw const FormatException('READ_ONLY_CREDENTIAL_REQUIRED');
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      return await (() async {
        final request = await client.getUrl(Uri.parse('$origin/api/v1/$endpoint'));
        request.followRedirects = false;
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $credential');
        request.headers.set(HttpHeaders.acceptHeader, 'application/json');
        final response = await request.close();
        if (response.statusCode != 200) {
          throw HttpException('HTTP_${response.statusCode}');
        }
        final bytes = <int>[];
        await for (final chunk in response) {
          if (bytes.length + chunk.length > _maxBytes) {
            throw const FormatException('RESPONSE_TOO_LARGE');
          }
          bytes.addAll(chunk);
        }
        return PaperSnapshot.parse(utf8.decode(bytes), endpoint);
      })().timeout(const Duration(seconds: 10));
    } finally {
      client.close(force: true);
    }
  }
}
