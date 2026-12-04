import 'package:material_ui/material_ui.dart';

import 'core/api/mobile_api.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/session_store.dart';
import 'features/jobs/jobs_screen.dart';

void main() {
  runApp(
    SahaApp(
      auth: AuthController(
        apiFactory: (baseUrl) => MobileApi(baseUrl: baseUrl),
        store: SecureSessionStore(),
      ),
    ),
  );
}

class SahaApp extends StatefulWidget {
  const SahaApp({super.key, required this.auth});

  final AuthController auth;

  @override
  State<SahaApp> createState() => _SahaAppState();
}

class _SahaAppState extends State<SahaApp> {
  @override
  void initState() {
    super.initState();
    widget.auth.restore();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Saha',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: .fromSeed(seedColor: const Color(0xFF0F766E)),
      ),
      // The field worker picks the phone's setting; the app follows it instead
      // of forcing a white screen at night.
      darkTheme: ThemeData(
        colorScheme: .fromSeed(
          seedColor: const Color(0xFF0F766E),
          brightness: Brightness.dark,
        ),
      ),
      themeMode: ThemeMode.system,
      home: ListenableBuilder(
        listenable: widget.auth,
        builder: (context, _) {
          if (widget.auth.restoring) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          if (!widget.auth.isSignedIn) {
            return LoginScreen(auth: widget.auth);
          }
          return JobsScreen(auth: widget.auth);
        },
      ),
    );
  }
}
