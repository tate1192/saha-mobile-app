import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saha_mobile_app/core/api/mobile_api.dart';
import 'package:saha_mobile_app/core/api/models.dart';
import 'package:saha_mobile_app/features/auth/auth_controller.dart';
import 'package:saha_mobile_app/features/jobs/job_detail_screen.dart';

import 'login_flow_test.dart' show FakeApi, MemoryStore;

Future<AuthController> _auth(FakeApi api) async {
  final auth = AuthController(apiFactory: (_, _) => api, store: MemoryStore());
  await auth.restore();
  await auth.signIn(
    server: 'test.uzmantem.com',
    login: 'worker@example.com',
    password: 'x',
  );
  return auth;
}

void main() {
  testWidgets('job detail shows the customer, the work and the solution box', (
    tester,
  ) async {
    final auth = await _auth(FakeApi());

    await tester.pumpWidget(
      MaterialApp(home: JobDetailScreen(auth: auth, jobId: 5)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Musteri A'), findsOneWidget);
    expect(find.text('Istanbul'), findsOneWidget);
    expect(find.text('Klorlama yapilacak'), findsOneWidget);
    expect(find.text('pest'), findsOneWidget);
    expect(find.text('Ara'), findsOneWidget);
    expect(find.text('Yol tarifi'), findsOneWidget);

    // The job app edits the job itself: the forms call/belongs to the forms
    // app and no longer gates this screen (a worker without forms access used
    // to lose the description and solution boxes here).
    await tester.scrollUntilVisible(
      find.text('Kaydet'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Yapılacak iş'), findsOneWidget);
    expect(find.text('Yapılan iş'), findsOneWidget);
    expect(find.text('Kaydet'), findsOneWidget);
    expect(find.text('Formlar'), findsNothing);
  });

  testWidgets('typing the solution and saving sends it to the job', (
    tester,
  ) async {
    final api = FakeApi();
    final auth = await _auth(api);

    await tester.pumpWidget(
      MaterialApp(home: JobDetailScreen(auth: auth, jobId: 5)),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byType(TextField),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(find.byType(TextField), 'Klor uygulandi');
    await tester.scrollUntilVisible(
      find.text('Kaydet'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();

    expect(api.saveCalls, 1);
    expect(api.lastSolution, 'Klor uygulandi');
    expect(api.lastExpectedWriteDate, '2026-12-05 09:00:00');
    expect(find.text('Kaydedildi.'), findsOneWidget);
  });

  testWidgets('a closed job shows the solution read-only, no save button', (
    tester,
  ) async {
    final original = FakeApi.detail;
    FakeApi.detail = const Job(
      id: 5,
      reference: 'FO/5',
      subject: 'Kendi isim',
      status: 'done',
      description: 'Klorlama yapilacak',
      solution: 'Klor uygulandi',
      writeDate: '2026-12-05 09:00:00',
    );
    addTearDown(() => FakeApi.detail = original);

    final auth = await _auth(FakeApi());
    await tester.pumpWidget(
      MaterialApp(home: JobDetailScreen(auth: auth, jobId: 5)),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Klor uygulandi'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Klor uygulandi'), findsOneWidget);
    expect(find.text('Kaydet'), findsNothing);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('finishing the job from the detail screen closes it', (
    tester,
  ) async {
    final api = FakeApi();
    final auth = await _auth(api);

    await tester.pumpWidget(
      MaterialApp(home: JobDetailScreen(auth: auth, jobId: 5)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bitirdim'), findsOneWidget);

    await tester.tap(find.text('Bitirdim'));
    await tester.pumpAndSettle();

    expect(api.statusCalls, 1);
    expect(api.lastExpectedWriteDate, '2026-12-05 09:00:00');
    expect(find.text('Tamamlandı'), findsOneWidget);
    // Closed jobs are history: the action bar goes away.
    expect(find.text('Bitirdim'), findsNothing);
  });

  testWidgets('a conflicting status tap reloads the job and keeps it one tap', (
    tester,
  ) async {
    final api = FakeApi()
      ..oneShotFailure = true
      ..writeFailure = ApiException(
        'CONFLICT',
        'İş siz okurken ofiste değişti.',
        status: 409,
        details: const {'write_date': '2026-12-05 10:00:00'},
      );
    final auth = await _auth(api);

    await tester.pumpWidget(
      MaterialApp(home: JobDetailScreen(auth: auth, jobId: 5)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bitirdim'));
    await tester.pumpAndSettle();

    // Issue #16 rule: the worker is told what happened, the page reloads,
    // and the action stays one tap away — no dead end.
    expect(
      find.textContaining('Sayfa yenilendi, tekrar dokun'),
      findsOneWidget,
    );
    expect(find.text('Bitirdim'), findsOneWidget);
    expect(find.text('Tamamlandı'), findsNothing);

    // The retry (writeFailure already consumed by the one-shot) goes out
    // with the job's reloaded version. The first attempt threw before the
    // FakeApi counter ticks, so a single increment = the retry landed.
    await tester.tap(find.text('Bitirdim'));
    await tester.pumpAndSettle();
    expect(find.text('Tamamlandı'), findsOneWidget);
    expect(api.statusCalls, 1);
  });

  testWidgets('a split payload shows customer, service address and contact', (
    tester,
  ) async {
    final original = FakeApi.detail;
    FakeApi.detail = const Job(
      id: 5,
      reference: 'FO/5',
      subject: 'Periyodik ilaçlama',
      status: 'progress',
      customer: JobCustomer(name: 'Musteri A', phone: '0212', address: ''),
      serviceAddress: 'Bağlar Cad. 12, Kadıköy, İstanbul',
      contact: JobContact(
        name: 'Ayşe T.',
        phone: '555 111 22 33',
        email: 'ayse@site.com',
      ),
      latitude: 40.98,
      longitude: 29.03,
    );
    addTearDown(() => FakeApi.detail = original);

    final auth = await _auth(FakeApi());
    await tester.pumpWidget(
      MaterialApp(home: JobDetailScreen(auth: auth, jobId: 5)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Müşteri'), findsOneWidget);
    expect(find.text('Musteri A'), findsOneWidget);
    expect(find.text('Servis Adresi'), findsOneWidget);
    expect(find.text('Bağlar Cad. 12, Kadıköy, İstanbul'), findsOneWidget);
    expect(find.text('Kontak'), findsOneWidget);
    expect(find.text('Ayşe T.'), findsOneWidget);
    expect(find.text('555 111 22 33'), findsOneWidget);
    expect(find.text('ayse@site.com'), findsOneWidget);
  });

  testWidgets('old payloads: the customer address keeps showing', (
    tester,
  ) async {
    // A server that only folds everything into `customer` must not lose the
    // address: displayAddress falls back to it.
    final auth = await _auth(FakeApi());
    await tester.pumpWidget(
      MaterialApp(home: JobDetailScreen(auth: auth, jobId: 5)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Servis Adresi'), findsOneWidget);
    expect(find.text('Istanbul'), findsOneWidget);
    expect(find.text('Yol tarifi'), findsOneWidget);
    // The customer's phone shows under Kontak when there is no contact block.
    expect(find.text('0212'), findsOneWidget);
  });
}
