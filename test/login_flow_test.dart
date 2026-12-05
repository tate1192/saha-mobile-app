import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saha_mobile_app/core/api/form_models.dart';
import 'package:saha_mobile_app/core/api/mobile_api.dart';
import 'package:saha_mobile_app/core/api/models.dart';
import 'package:saha_mobile_app/features/auth/auth_controller.dart';
import 'package:saha_mobile_app/features/auth/session_store.dart';
import 'package:saha_mobile_app/main.dart';

class FakeApi implements MobileApiBase {
  FakeApi({this.failWith, this.databasesResult = const ['saha_demo']});

  final ApiException? failWith;

  /// What `/web/database/list` answers; the default is a single-database server.
  final List<String> databasesResult;
  int statusCalls = 0;

  /// Set to make every write fail, to exercise the offline queue.
  ApiException? writeFailure;

  @override
  Future<List<String>> databases() async => databasesResult;

  @override
  Future<Session> login({
    required String login,
    required String password,
    String deviceName = 'test',
  }) async {
    if (failWith != null) throw failWith!;
    return const Session(
      baseUrl: 'https://test.uzmantem.com',
      accessToken: 'access-1',
      refreshToken: 'refresh-1',
      user: ApiUser(id: 1, name: 'Saha Personeli', login: 'worker@example.com'),
    );
  }

  @override
  Future<JobPage> jobs({
    required String token,
    String? status,
    int page = 1,
    int pageSize = 20,
  }) async {
    return const JobPage(
      jobs: [
        Job(
          id: 5,
          reference: 'FO/5',
          subject: 'Kendi isim',
          status: 'progress',
          customer: JobCustomer(
            name: 'Musteri A',
            phone: '0212',
            address: 'Istanbul',
          ),
        ),
      ],
      total: 1,
      hasMore: false,
    );
  }

  @override
  Future<Job> updateJobStatus({
    required String token,
    required int jobId,
    required String status,
  }) async {
    if (writeFailure != null) throw writeFailure!;
    statusCalls += 1;
    return Job(
      id: jobId,
      reference: 'FO/5',
      subject: 'Kendi isim',
      status: status,
    );
  }

  @override
  Future<Job> jobDetail({required String token, required int jobId}) async {
    return const Job(
      id: 5,
      reference: 'FO/5',
      subject: 'Kendi isim',
      status: 'progress',
      customer: JobCustomer(
        name: 'Musteri A',
        phone: '0212',
        address: 'Istanbul',
      ),
      description: 'Klorlama yapilacak',
      serviceType: 'pest',
    );
  }

  @override
  Future<List<FormSummary>> jobForms({
    required String token,
    required int jobId,
  }) async => const [
    FormSummary(
      id: 9,
      reference: 'FOF-9',
      status: 'new',
      serviceType: '',
      signed: false,
    ),
  ];

  @override
  Future<FormDetail> formDetail({
    required String token,
    required int formId,
  }) async => form;

  @override
  Future<FormDetail> saveForm({
    required String token,
    required int formId,
    required Map<String, dynamic> values,
    List<Map<String, dynamic>>? lines,
  }) async {
    if (writeFailure != null) throw writeFailure!;
    savedValues = values;
    return form;
  }

  @override
  Future<void> signForm({
    required String token,
    required int formId,
    required String kind,
    required String name,
    required String imageBase64,
  }) async {
    signedKinds.add(kind);
  }

  @override
  Future<FormDetail> completeForm({
    required String token,
    required int formId,
  }) async => form;

  @override
  Future<List<MapEntry<int, String>>> lookup({
    required String token,
    required String model,
    String query = '',
  }) async => const [MapEntry(1, 'Urun A')];

  static const form = FormDetail(
    id: 9,
    reference: 'FOF-9',
    status: 'new',
    serviceType: '',
    signed: false,
    customerSigned: false,
    staffSigned: false,
    fields: [
      FormFieldSpec(name: 'solution', label: 'Solution', type: 'html'),
      FormFieldSpec(
        name: 'status',
        label: 'Status',
        type: 'selection',
        selection: {'new': 'New', 'completed': 'Completed'},
      ),
    ],
    values: {'status': 'new'},
  );

  Map<String, dynamic>? savedValues;
  final List<String> signedKinds = [];
}

class MemoryStore implements SessionStore {
  Session? value;

  @override
  Future<Session?> read() async => value;

  @override
  Future<void> write(Session session) async => value = session;

  @override
  Future<void> clear() async => value = null;
}

void main() {
  testWidgets('login screen signs in and opens the job list', (tester) async {
    final api = FakeApi();
    final auth = AuthController(
      apiFactory: (_, _) => api,
      store: MemoryStore(),
    );

    await tester.pumpWidget(SahaApp(auth: auth));
    await tester.pumpAndSettle();

    expect(find.text('Sunucu adresi'), findsOneWidget);

    await tester.enterText(
      find.byType(TextFormField).at(0),
      'test.uzmantem.com',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'worker@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(2), 'gizli');
    await tester.tap(find.text('Giriş yap'));
    await tester.pumpAndSettle();

    expect(find.text('İşlerim'), findsOneWidget);
    expect(find.text('Kendi isim'), findsOneWidget);
    expect(auth.isSignedIn, isTrue);

    await tester.tap(find.text('Bitirdim'));
    await tester.pumpAndSettle();
    expect(api.statusCalls, 1);
  });

  testWidgets('a rejected login shows the error and stays on the form', (
    tester,
  ) async {
    final api = FakeApi(
      failWith: ApiException(
        'INVALID_CREDENTIALS',
        'E-posta veya şifre hatalı.',
      ),
    );
    final auth = AuthController(
      apiFactory: (_, _) => api,
      store: MemoryStore(),
    );

    await tester.pumpWidget(SahaApp(auth: auth));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextFormField).at(0),
      'test.uzmantem.com',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'worker@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(2), 'yanlis');
    await tester.tap(find.text('Giriş yap'));
    await tester.pumpAndSettle();

    expect(find.text('E-posta veya şifre hatalı.'), findsOneWidget);
    expect(find.text('İşlerim'), findsNothing);
  });

  testWidgets('single database is picked without asking', (tester) async {
    // Login fails on purpose so the form stays visible and the hint can be read.
    final api = FakeApi(
      failWith: ApiException(
        'INVALID_CREDENTIALS',
        'E-posta veya şifre hatalı.',
      ),
    );
    String? usedDatabase;
    final auth = AuthController(
      apiFactory: (_, database) {
        usedDatabase = database;
        return api;
      },
      store: MemoryStore(),
    );

    await tester.pumpWidget(SahaApp(auth: auth));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextFormField).at(0),
      'test.uzmantem.com',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'worker@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(2), 'gizli');
    await tester.tap(find.text('Giriş yap'));
    await tester.pumpAndSettle();

    // No dropdown, no second tap: the only database is used and shown.
    expect(find.text('Veritabanı'), findsNothing);
    expect(find.text('Veritabanı: saha_demo'), findsOneWidget);
    expect(usedDatabase, 'saha_demo');
  });

  testWidgets('several databases ask for a choice before signing in', (
    tester,
  ) async {
    final api = FakeApi(databasesResult: const ['saha_demo', 'test_uzman']);
    final auth = AuthController(
      apiFactory: (_, _) => api,
      store: MemoryStore(),
    );

    await tester.pumpWidget(SahaApp(auth: auth));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextFormField).at(0),
      'test.uzmantem.com',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'worker@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(2), 'gizli');
    await tester.tap(find.text('Giriş yap'));
    await tester.pumpAndSettle();

    expect(find.text('Veritabanı'), findsOneWidget);
    expect(auth.isSignedIn, isFalse);
    expect(find.text('İşlerim'), findsNothing);
  });

  testWidgets('a server without a resolved database opens the name field', (
    tester,
  ) async {
    // /web/database/list is closed (list_db = False) and the login answers
    // 404 "No database is selected": the form has to offer the name.
    final api = FakeApi(
      failWith: ApiException(
        'NO_DATABASE',
        'Sunucuda veritabanı seçili değil. Veritabanı adını yazıp tekrar dene.',
      ),
      databasesResult: const [],
    );
    final auth = AuthController(
      apiFactory: (_, _) => api,
      store: MemoryStore(),
    );

    await tester.pumpWidget(SahaApp(auth: auth));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byType(TextFormField).at(0),
      'test.uzmantem.com',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'worker@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(2), 'gizli');
    await tester.tap(find.text('Giriş yap'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Sunucuda veritabanı seçili değil. Veritabanı adını yazıp tekrar dene.',
      ),
      findsOneWidget,
    );
    expect(find.widgetWithText(TextFormField, 'Veritabanı'), findsOneWidget);
  });
}
