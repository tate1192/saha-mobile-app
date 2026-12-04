import 'package:material_ui/material_ui.dart';

import 'core/api/mobile_api.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/session_store.dart';
import 'features/jobs/jobs_screen.dart';
import 'theme/app_theme.dart';
import 'theme/theme_controller.dart';

final themeController = ThemeController();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await themeController.load();
  runApp(
    SahaApp(
      auth: AuthController(
        apiFactory: (baseUrl) => MobileApi(baseUrl: baseUrl),
        store: SecureSessionStore(),
      ),
      theme: themeController,
    ),
  );
}

class SahaApp extends StatefulWidget {
  const SahaApp({super.key, required this.auth, this.theme});

  final AuthController auth;
  final ThemeController? theme;

  @override
  State<SahaApp> createState() => _SahaAppState();
}

class _SahaAppState extends State<SahaApp> {
  ThemeController? _fallback;

  ThemeController get _theme =>
      widget.theme ?? (_fallback ??= ThemeController());

  @override
  void initState() {
    super.initState();
    widget.auth.restore();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _theme,
      builder: (context, _) => MaterialApp(
        title: 'Saha',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        // System unless the worker picked a mode in the app.
        themeMode: _theme.mode,
        home: ListenableBuilder(
          listenable: widget.auth,
          builder: (context, _) {
            if (widget.auth.restoring) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }
            if (!widget.auth.isSignedIn) {
              return LoginScreen(auth: widget.auth, theme: _theme);
            }
            return JobsScreen(auth: widget.auth, theme: _theme);
          },
        ),
      ),
    );
  }
}
