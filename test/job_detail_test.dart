import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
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
  testWidgets('job detail shows the customer, the work and its forms', (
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

    // The forms section sits below the fold on a phone-sized screen.
    await tester.scrollUntilVisible(find.text('FOF-9'), 200);
    expect(find.text('FOF-9'), findsOneWidget);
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
    expect(find.text('Tamamlandı'), findsOneWidget);
    // Closed jobs are history: the action bar goes away.
    expect(find.text('Bitirdim'), findsNothing);
  });
}
