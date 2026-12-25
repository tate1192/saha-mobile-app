import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'core/api/mobile_api.dart';
import 'core/offline/outbox.dart';
import 'core/push/push_service.dart';
import 'features/auth/auth_controller.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/session_store.dart';
import 'features/jobs/job_detail_screen.dart';
import 'features/jobs/jobs_screen.dart';
import 'theme/app_theme.dart';
import 'theme/theme_controller.dart';

final themeController = ThemeController();
final navigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Before runApp: a push that launches the app in the background is handed to
  // this handler only if it was registered early (see push_service.dart).
  registerPushBackgroundHandler();
  await themeController.load();
  final push = PushService();
  runApp(
    SahaApp(
      auth: AuthController(
        apiFactory: (baseUrl, database) =>
            MobileApi(baseUrl: baseUrl, database: database),
        store: SecureSessionStore(),
        // Server, e-mail and (opt-in) password survive sign-out so the
        // login screen opens filled in.
        profiles: SecureLoginProfileStore(),
        // Writes tapped without signal survive a restart here.
        outbox: Outbox(PrefsOutboxStore()),
        push: push,
      ),
      theme: themeController,
      push: push,
    ),
  );
  // After the first frame: the notification permission prompt is a system
  // dialog and FCM registration needs the activity alive.
  unawaited(push.start());
}

class SahaApp extends StatefulWidget {
  const SahaApp({super.key, required this.auth, this.theme, this.push});

  final AuthController auth;
  final ThemeController? theme;
  final PushService? push;

  @override
  State<SahaApp> createState() => _SahaAppState();
}

class _SahaAppState extends State<SahaApp> with WidgetsBindingObserver {
  ThemeController? _fallback;
  PushTap? _pendingTap;
  StreamSubscription<PushTap>? _taps;

  ThemeController get _theme =>
      widget.theme ?? (_fallback ??= ThemeController());

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.auth.addListener(_openPendingTap);
    _taps = widget.push?.taps.listen(_onPushTap);
    widget.auth.restore();
  }

  @override
  void dispose() {
    _taps?.cancel();
    widget.auth.removeListener(_openPendingTap);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from the background is the moment signal usually returned:
    // push whatever the worker did while offline.
    if (state == AppLifecycleState.resumed && widget.auth.isSignedIn) {
      widget.auth.flushOutbox();
    }
  }

  /// A tap on a notification opens the job; while signed out it waits for the
  /// login to finish (the phone may have sat on the login screen).
  void _onPushTap(PushTap tap) {
    _pendingTap = tap;
    _openPendingTap();
  }

  void _openPendingTap() {
    final tap = _pendingTap;
    if (tap == null || widget.auth.restoring || !widget.auth.isSignedIn) {
      return;
    }
    _pendingTap = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      navigatorKey.currentState?.push(
        MaterialPageRoute<void>(
          builder: (_) => JobDetailScreen(auth: widget.auth, jobId: tap.jobId),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _theme,
      builder: (context, _) => MaterialApp(
        title: 'Saha',
        navigatorKey: navigatorKey,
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
