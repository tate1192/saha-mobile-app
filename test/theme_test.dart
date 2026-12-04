import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saha_mobile_app/features/auth/auth_controller.dart';
import 'package:saha_mobile_app/main.dart';

import 'login_flow_test.dart' show FakeApi, MemoryStore;

void main() {
  testWidgets('follows the phone dark mode', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    final auth = AuthController(apiFactory: (_) => FakeApi(), store: MemoryStore());
    await tester.pumpWidget(SahaApp(auth: auth));
    await tester.pumpAndSettle();

    final context = tester.element(find.byType(Scaffold).first);
    expect(Theme.of(context).brightness, Brightness.dark);
  });

  testWidgets('stays light when the phone is light', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    final auth = AuthController(apiFactory: (_) => FakeApi(), store: MemoryStore());
    await tester.pumpWidget(SahaApp(auth: auth));
    await tester.pumpAndSettle();

    final context = tester.element(find.byType(Scaffold).first);
    expect(Theme.of(context).brightness, Brightness.light);
  });
}
