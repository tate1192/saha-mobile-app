import 'dart:convert';

import 'package:http/http.dart' as http;

import 'form_models.dart';
import 'models.dart';

/// A failed API call, already carrying the message to show to the user.
class ApiException implements Exception {
  ApiException(this.code, this.message, {this.status = 0});

  final String code;
  final String message;
  final int status;

  @override
  String toString() => message;

  /// The request never reached the server: no signal, DNS down, timeout.
  /// Safe to queue and replay; anything else was answered by Odoo.
  bool get isOffline => code == 'NETWORK';
}

/// Every call the app makes against the Odoo module `field_operation_mobile`.
abstract class MobileApiBase {
  /// Databases the server publishes on `/web/database/list`.
  ///
  /// Empty means the server hides the list (`list_db = False`) or is not an
  /// Odoo at all; the caller then has to live with the server's own default.
  Future<List<String>> databases();

  Future<Session> login({
    required String login,
    required String password,
    String deviceName,
  });

  Future<JobPage> jobs({
    required String token,
    String? status,
    int page,
    int pageSize,
  });

  Future<Job> updateJobStatus({
    required String token,
    required int jobId,
    required String status,
  });

  Future<Job> jobDetail({required String token, required int jobId});

  Future<List<FormSummary>> jobForms({
    required String token,
    required int jobId,
  });

  Future<FormDetail> formDetail({required String token, required int formId});

  Future<FormDetail> saveForm({
    required String token,
    required int formId,
    required Map<String, dynamic> values,
    List<Map<String, dynamic>>? lines,
  });

  Future<void> signForm({
    required String token,
    required int formId,
    required String kind,
    required String name,
    required String imageBase64,
  });

  Future<FormDetail> completeForm({required String token, required int formId});

  Future<List<MapEntry<int, String>>> lookup({
    required String token,
    required String model,
    String query,
  });
}

class MobileApi implements MobileApiBase {
  MobileApi({required String baseUrl, this.database = '', http.Client? client})
    : baseUrl = normalizeBaseUrl(baseUrl),
      _client = client ?? http.Client();

  final String baseUrl;
  final http.Client _client;

  /// Odoo database to pin every request to. Odoo resolves it from the
  /// `X-Odoo-Database` header; without it a server with several databases
  /// answers 404 "No database is selected".
  final String database;

  /// `truncservis.com`, `https://truncservis.com/` → `https://truncservis.com`.
  static String normalizeBaseUrl(String value) {
    var cleaned = value.trim();
    if (cleaned.isEmpty) return '';
    if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(cleaned)) {
      cleaned = 'https://$cleaned';
    }
    while (cleaned.endsWith('/')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    return cleaned;
  }

  Uri _uri(String path) => Uri.parse('$baseUrl/api/mobile/v1$path');

  Map<String, String> _headers(String? token) => {
    'Content-Type': 'application/json',
    if (database.isNotEmpty) 'X-Odoo-Database': database,
    if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
  };

  /// `/web/database/list` is Odoo's own JSON-RPC endpoint; it is the only way
  /// to learn the database name before a session exists.
  @override
  Future<List<String>> databases() async {
    late http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('$baseUrl/web/database/list'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'jsonrpc': '2.0',
              'method': 'call',
              'params': <String, dynamic>{},
            }),
          )
          .timeout(const Duration(seconds: 10));
    } on Exception {
      throw ApiException(
        'NETWORK',
        'Sunucuya ulaşılamadı. Adresi ve bağlantıyı kontrol et.',
      );
    }
    if (response.statusCode != 200) return const [];
    final Object? payload;
    try {
      payload = jsonDecode(utf8.decode(response.bodyBytes));
    } on Exception {
      return const [];
    }
    // AccessDenied (``list_db = False``) arrives as an ``error`` member.
    if (payload is! Map || payload['result'] is! List) return const [];
    return (payload['result'] as List).whereType<String>().toList()..sort();
  }

  @override
  Future<Session> login({
    required String login,
    required String password,
    String deviceName = 'saha-mobile-app',
  }) async {
    final data = await _send(
      'POST',
      '/auth/login',
      body: {'login': login, 'password': password, 'device_name': deviceName},
    );
    return Session.fromJson(baseUrl, data, database: database);
  }

  @override
  Future<JobPage> jobs({
    required String token,
    String? status,
    int page = 1,
    int pageSize = 20,
  }) async {
    final query = {
      'page': '$page',
      'page_size': '$pageSize',
      if (status != null && status.isNotEmpty) 'status': status,
    };
    final data = await _send('GET', '/jobs', token: token, query: query);
    return JobPage.fromJson(data);
  }

  @override
  Future<Job> updateJobStatus({
    required String token,
    required int jobId,
    required String status,
  }) async {
    final data = await _send(
      'POST',
      '/jobs/$jobId/status',
      token: token,
      body: {'status': status},
    );
    return Job.fromJson(data);
  }

  @override
  Future<Job> jobDetail({required String token, required int jobId}) async {
    final data = await _send('GET', '/jobs/$jobId', token: token);
    return Job.fromJson(data);
  }

  @override
  Future<List<FormSummary>> jobForms({
    required String token,
    required int jobId,
  }) async {
    final data = await _send('GET', '/jobs/$jobId/forms', token: token);
    return (data['forms'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => FormSummary.fromJson(item.cast<String, dynamic>()))
        .toList();
  }

  @override
  Future<FormDetail> formDetail({
    required String token,
    required int formId,
  }) async {
    final data = await _send('GET', '/forms/$formId', token: token);
    return FormDetail.fromJson(data);
  }

  @override
  Future<FormDetail> saveForm({
    required String token,
    required int formId,
    required Map<String, dynamic> values,
    List<Map<String, dynamic>>? lines,
  }) async {
    final data = await _send(
      'POST',
      '/forms/$formId',
      token: token,
      body: _saveBody(values, lines),
    );
    return FormDetail.fromJson(data);
  }

  @override
  Future<void> signForm({
    required String token,
    required int formId,
    required String kind,
    required String name,
    required String imageBase64,
  }) async {
    await _send(
      'POST',
      '/forms/$formId/signature',
      token: token,
      body: {'kind': kind, 'name': name, 'image': imageBase64},
    );
  }

  @override
  Future<FormDetail> completeForm({
    required String token,
    required int formId,
  }) async {
    final data = await _send('POST', '/forms/$formId/complete', token: token);
    return FormDetail.fromJson(data);
  }

  @override
  Future<List<MapEntry<int, String>>> lookup({
    required String token,
    required String model,
    String query = '',
  }) async {
    final data = await _send(
      'GET',
      '/meta/lookup',
      token: token,
      query: {'model': model, 'q': query},
    );
    return (data['records'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (item) =>
              MapEntry(item['id'] as int? ?? 0, item['name'] as String? ?? ''),
        )
        .toList();
  }

  Map<String, dynamic> _saveBody(
    Map<String, dynamic> values,
    List<Map<String, dynamic>>? lines,
  ) {
    final body = <String, dynamic>{'values': values};
    if (lines != null) body['lines'] = lines;
    return body;
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    String? token,
    Map<String, dynamic>? body,
    Map<String, String>? query,
  }) async {
    final uri = _uri(path).replace(queryParameters: query);
    final headers = _headers(token);
    late http.Response response;
    try {
      response = method == 'GET'
          ? await _client.get(uri, headers: headers)
          : await _client.post(
              uri,
              headers: headers,
              body: jsonEncode(body ?? {}),
            );
    } on Exception {
      throw ApiException(
        'NETWORK',
        'Sunucuya ulaşılamadı. Adresi ve bağlantıyı kontrol et.',
      );
    }
    return _unwrap(response);
  }

  Map<String, dynamic> _unwrap(http.Response response) {
    final body = utf8.decode(response.bodyBytes);
    // Odoo answers HTML when no database could be resolved (several databases
    // and no ``X-Odoo-Database`` header). That is not a broken response: the
    // database name is missing, and the user can supply it.
    if (response.statusCode == 404 &&
        body.contains('No database is selected')) {
      throw ApiException(
        'NO_DATABASE',
        'Sunucuda veritabanı seçili değil. Veritabanı adını yazıp tekrar dene.',
        status: response.statusCode,
      );
    }

    Map<String, dynamic> payload;
    try {
      // Turkish text arrives as UTF-8; ``response.body`` decodes as latin1
      // when the server omits the charset, which mangles every message.
      payload = (jsonDecode(body) as Map).cast<String, dynamic>();
    } on Exception {
      throw ApiException(
        'BAD_RESPONSE',
        'Sunucudan geçersiz yanıt geldi (${response.statusCode}).',
        status: response.statusCode,
      );
    }

    if (payload['ok'] == true) {
      return (payload['data'] as Map?)?.cast<String, dynamic>() ?? const {};
    }

    final error =
        (payload['error'] as Map?)?.cast<String, dynamic>() ?? const {};
    throw ApiException(
      error['code'] as String? ?? 'ERROR',
      error['message'] as String? ?? 'İstek başarısız oldu.',
      status: response.statusCode,
    );
  }
}
