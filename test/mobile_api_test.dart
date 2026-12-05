import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:saha_mobile_app/core/api/mobile_api.dart';

const _loginBody = {
  'ok': true,
  'data': {
    'access_token': 'access-1',
    'refresh_token': 'refresh-1',
    'expires_in': 43200,
    'user': {
      'id': 12,
      'name': 'Saha Personeli',
      'login': 'worker@example.com',
      'employee_id': 7,
      'role': 'worker',
    },
  },
};

Map<String, dynamic> _formPayload({String status = 'new'}) {
  return {
    'ok': true,
    'data': {
      'id': 9,
      'reference': 'FOF-9',
      'status': status,
      'service_type': 'pest',
      'signed': status == 'completed',
      'customer_signed': true,
      'staff_signed': true,
      'fields': [
        {
          'name': 'solution',
          'label': 'Solution',
          'type': 'html',
          'required': false,
          'readonly': false,
          'relation': null,
          'selection': <dynamic>[],
        },
      ],
      'values': {'solution': '<p>tamam</p>'},
      'lines': {
        'field': 'pesticide_ids',
        'fields': [
          {
            'name': 'product_qty',
            'label': 'Quantity',
            'type': 'float',
            'required': false,
            'readonly': false,
            'relation': null,
            'selection': <dynamic>[],
          },
        ],
        'records': [
          {'product_qty': 2.5},
        ],
      },
    },
  };
}

http.Response _json(Map<String, dynamic> body, [int status = 200]) {
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

void main() {
  group('MobileApi', () {
    test('normalizes the server the user typed', () {
      expect(
        MobileApi.normalizeBaseUrl('truncservis.com'),
        'https://truncservis.com',
      );
      expect(MobileApi.normalizeBaseUrl('HTTPS://x.com/'), 'HTTPS://x.com');
      expect(MobileApi.normalizeBaseUrl('  '), '');
    });

    test('login posts to the module endpoint and parses the session', () async {
      late http.Request captured;
      final api = MobileApi(
        baseUrl: 'test.uzmantem.com',
        client: MockClient((request) async {
          captured = request;
          return http.Response(jsonEncode(_loginBody), 200);
        }),
      );

      final session = await api.login(
        login: 'worker@example.com',
        password: 'gizli',
      );

      expect(
        captured.url.toString(),
        'https://test.uzmantem.com/api/mobile/v1/auth/login',
      );
      expect(jsonDecode(captured.body)['login'], 'worker@example.com');
      expect(session.accessToken, 'access-1');
      expect(session.baseUrl, 'https://test.uzmantem.com');
      expect(session.user.employeeId, 7);
    });

    test('databases() reads the server database list', () async {
      late http.Request captured;
      final api = MobileApi(
        baseUrl: 'test.uzmantem.com',
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'jsonrpc': '2.0',
              'result': ['test_uzman', 'saha_demo'],
            }),
            200,
          );
        }),
      );

      expect(await api.databases(), ['saha_demo', 'test_uzman']);
      expect(
        captured.url.toString(),
        'https://test.uzmantem.com/web/database/list',
      );
    });

    test('databases() is empty when the server hides the list', () async {
      final api = MobileApi(
        baseUrl: 'test.uzmantem.com',
        client: MockClient(
          (request) async => _json({
            'jsonrpc': '2.0',
            'error': {
              'code': 0,
              'message': 'Odoo Server Error',
              'data': {'name': 'odoo.exceptions.AccessDenied'},
            },
          }),
        ),
      );

      expect(await api.databases(), isEmpty);
    });

    test('a pinned database travels as X-Odoo-Database', () async {
      late http.Request captured;
      final api = MobileApi(
        baseUrl: 'test.uzmantem.com',
        database: 'saha_demo',
        client: MockClient((request) async {
          captured = request;
          return http.Response(jsonEncode(_loginBody), 200);
        }),
      );

      final session = await api.login(
        login: 'worker@example.com',
        password: 'gizli',
      );

      expect(captured.headers['X-Odoo-Database'], 'saha_demo');
      expect(session.database, 'saha_demo');
    });

    test('a rejected login surfaces the server message', () async {
      final api = MobileApi(
        baseUrl: 'test.uzmantem.com',
        client: MockClient(
          (request) async => _json({
            'ok': false,
            'error': {
              'code': 'INVALID_CREDENTIALS',
              'message': 'E-posta veya şifre hatalı.',
            },
          }, 401),
        ),
      );

      await expectLater(
        api.login(login: 'x@y.com', password: 'yanlis'),
        throwsA(
          isA<ApiException>()
              .having((error) => error.code, 'code', 'INVALID_CREDENTIALS')
              .having(
                (error) => error.message,
                'message',
                'E-posta veya şifre hatalı.',
              ),
        ),
      );
    });

    test('jobs sends the bearer token and parses the page', () async {
      late http.Request captured;
      final api = MobileApi(
        baseUrl: 'https://test.uzmantem.com',
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'ok': true,
              'data': {
                'jobs': [
                  {
                    'id': 5,
                    'reference': 'FO/2026/0005',
                    'subject': 'Kendi isim',
                    'status': 'planned',
                    'start': '2026-12-05 09:00:00',
                    'customer': {
                      'id': 1,
                      'name': 'Musteri A',
                      'phone': '0212',
                      'address': 'Istanbul',
                    },
                    'team': {'id': 1, 'name': 'Ekip 1'},
                  },
                ],
                'pagination': {
                  'page': 1,
                  'page_size': 20,
                  'total': 1,
                  'has_more': false,
                },
              },
            }),
            200,
          );
        }),
      );

      final page = await api.jobs(token: 'access-1');

      expect(captured.headers['Authorization'], 'Bearer access-1');
      expect(captured.url.queryParameters['page_size'], '20');
      expect(page.jobs.single.subject, 'Kendi isim');
      expect(page.jobs.single.customer?.name, 'Musteri A');
      expect(page.hasMore, isFalse);
    });

    test('status update posts the target status', () async {
      late http.Request captured;
      final api = MobileApi(
        baseUrl: 'https://test.uzmantem.com',
        client: MockClient((request) async {
          captured = request;
          return http.Response(
            jsonEncode({
              'ok': true,
              'data': {
                'id': 5,
                'reference': 'FO/5',
                'subject': 'x',
                'status': 'done',
              },
            }),
            200,
          );
        }),
      );

      final job = await api.updateJobStatus(
        token: 'access-1',
        jobId: 5,
        status: 'done',
      );

      expect(captured.url.path, '/api/mobile/v1/jobs/5/status');
      expect(jsonDecode(captured.body)['status'], 'done');
      expect(job.status, 'done');
      expect(job.isClosed, isTrue);
    });

    test('form endpoints hit the right paths', () async {
      final calls = <String>[];
      final api = MobileApi(
        baseUrl: 'https://test.uzmantem.com',
        client: MockClient((request) async {
          calls.add('${request.method} ${request.url.path}');
          return _json(
            _formPayload(
              status: request.url.path.endsWith('/complete')
                  ? 'completed'
                  : 'new',
            ),
          );
        }),
      );

      await api.jobForms(token: 't', jobId: 5);
      final detail = await api.formDetail(token: 't', formId: 9);
      expect(detail.fields.map((field) => field.name), contains('solution'));

      await api.saveForm(token: 't', formId: 9, values: {'solution': 'x'});
      await api.signForm(
        token: 't',
        formId: 9,
        kind: 'staff',
        name: 'Ali',
        imageBase64: 'abc',
      );
      final completed = await api.completeForm(token: 't', formId: 9);

      expect(completed.status, 'completed');
      expect(calls, [
        'GET /api/mobile/v1/jobs/5/forms',
        'GET /api/mobile/v1/forms/9',
        'POST /api/mobile/v1/forms/9',
        'POST /api/mobile/v1/forms/9/signature',
        'POST /api/mobile/v1/forms/9/complete',
      ]);
    });

    test('lookup maps id/name pairs', () async {
      final api = MobileApi(
        baseUrl: 'https://test.uzmantem.com',
        client: MockClient(
          (request) async => _json({
            'ok': true,
            'data': {
              'records': [
                {'id': 3, 'name': 'Urun A'},
              ],
            },
          }),
        ),
      );

      final records = await api.lookup(
        token: 't',
        model: 'product.product',
        query: 'a',
      );
      expect(records.single.key, 3);
      expect(records.single.value, 'Urun A');
    });

    test('a network failure becomes a readable error', () async {
      final api = MobileApi(
        baseUrl: 'https://test.uzmantem.com',
        client: MockClient((request) async => throw const SocketishFailure()),
      );

      await expectLater(
        api.jobs(token: 'access-1'),
        throwsA(
          isA<ApiException>().having((error) => error.code, 'code', 'NETWORK'),
        ),
      );
    });
  });
}

class SocketishFailure implements Exception {
  const SocketishFailure();
}
