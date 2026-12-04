import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';

/// A failed API call, already carrying the message to show to the user.
class ApiException implements Exception {
  ApiException(this.code, this.message, {this.status = 0});

  final String code;
  final String message;
  final int status;

  @override
  String toString() => message;
}

/// Every call the app makes against the Odoo module `field_operation_mobile`.
abstract class MobileApiBase {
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
}

class MobileApi implements MobileApiBase {
  MobileApi({required String baseUrl, http.Client? client})
    : baseUrl = normalizeBaseUrl(baseUrl),
      _client = client ?? http.Client();

  final String baseUrl;
  final http.Client _client;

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
    if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
  };

  @override
  Future<Session> login({
    required String login,
    required String password,
    String deviceName = 'saha-mobile-app',
  }) async {
    final data = await _send(
      'POST',
      '/auth/login',
      body: {
        'login': login,
        'password': password,
        'device_name': deviceName,
      },
    );
    return Session.fromJson(baseUrl, data);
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
    final data = await _send(
      'GET',
      '/jobs',
      token: token,
      query: query,
    );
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
          : await _client.post(uri, headers: headers, body: jsonEncode(body ?? {}));
    } on Exception {
      throw ApiException(
        'NETWORK',
        'Sunucuya ulaşılamadı. Adresi ve bağlantıyı kontrol et.',
      );
    }
    return _unwrap(response);
  }

  Map<String, dynamic> _unwrap(http.Response response) {
    Map<String, dynamic> payload;
    try {
      // Turkish text arrives as UTF-8; ``response.body`` decodes as latin1
      // when the server omits the charset, which mangles every message.
      payload = (jsonDecode(utf8.decode(response.bodyBytes)) as Map)
          .cast<String, dynamic>();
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

    final error = (payload['error'] as Map?)?.cast<String, dynamic>() ?? const {};
    throw ApiException(
      error['code'] as String? ?? 'ERROR',
      error['message'] as String? ?? 'İstek başarısız oldu.',
      status: response.statusCode,
    );
  }
}
