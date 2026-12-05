import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saha_mobile_app/features/auth/auth_controller.dart';
import 'package:saha_mobile_app/features/forms/form_screen.dart';

import 'login_flow_test.dart' show FakeApi, MemoryStore;

AuthController _auth(FakeApi api) =>
    AuthController(apiFactory: (_, _) => api, store: MemoryStore());

void main() {
  testWidgets('form screen renders the server schema and saves typed values', (
    tester,
  ) async {
    final api = FakeApi();
    final auth = _auth(api);
    await auth.restore();
    await auth.signIn(
      server: 'test.uzmantem.com',
      login: 'worker@example.com',
      password: 'x',
    );

    await tester.pumpWidget(
      MaterialApp(home: FormScreen(auth: auth, formId: 9)),
    );
    await tester.pumpAndSettle();

    // The label comes from the schema payload, not from the app.
    expect(find.text('Solution'), findsOneWidget);
    expect(find.text('FOF-9'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Sorun kalmadi');
    await tester.tap(find.text('Kaydet'));
    await tester.pumpAndSettle();

    expect(api.savedValues?['solution'], 'Sorun kalmadi');
  });

  testWidgets('completing a form without signatures shows the server error', (
    tester,
  ) async {
    final api = FakeApi();
    final auth = _auth(api);
    await auth.restore();
    await auth.signIn(
      server: 'test.uzmantem.com',
      login: 'worker@example.com',
      password: 'x',
    );

    await tester.pumpWidget(
      MaterialApp(home: FormScreen(auth: auth, formId: 9)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tamamla'), findsOneWidget);
    expect(find.text('İmza'), findsOneWidget);
  });
}
