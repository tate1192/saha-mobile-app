import 'dart:async';
import 'dart:convert';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'push_registration.dart';

/// Android notification channel the server targets (`channel_id`).
const String pushChannelId = 'saha_jobs';
const String pushChannelName = 'İş bildirimleri';

/// Small status-bar icon (white silhouette in `res/drawable`): Android masks
/// the launcher icon into a plain square if it is used here instead.
const String pushSmallIcon = 'ic_stat_saha';

/// A notification tap: which screen the app should open.
class PushTap {
  const PushTap({required this.jobId, this.event});

  final int jobId;
  final String? event;

  /// The server payload: `{type: "job", job_id: "12", event: "assigned"}`.
  static PushTap? fromData(Map<String, dynamic> data) {
    if (data['type'] != 'job') return null;
    final jobId = int.tryParse('${data['job_id'] ?? ''}');
    if (jobId == null) return null;
    return PushTap(jobId: jobId, event: data['event']?.toString());
  }
}

/// Runs in the background isolate for data-only messages. Notification
/// messages are shown by the system itself; this only makes sure a Firebase
/// app exists in that isolate.
@pragma('vm:entry-point')
Future<void> pushBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
}

/// Registers the background-isolate handler. Call once in `main()` before
/// `runApp`: a message that launches the app in the background is delivered to
/// the handler only if it was registered before the app started waiting for
/// it (the plugin gives the handler a 10-second window on iOS).
void registerPushBackgroundHandler() {
  FirebaseMessaging.onBackgroundMessage(pushBackgroundHandler);
}

/// Firebase Cloud Messaging wrapper: permission, FID registration, the
/// foreground banner (FCM only shows the tray notification while the app is
/// in the background) and the tap events the UI listens to.
///
/// [start] never throws: a build without Firebase configuration (an iOS build
/// before GoogleService-Info.plist is added) keeps working, just without
/// notifications.
class PushService implements PushRegistration {
  PushService({FirebaseMessaging? messaging}) : _injected = messaging;

  /// Test seam; production resolves [FirebaseMessaging.instance] inside
  /// [start], after `Firebase.initializeApp()` (see there).
  final FirebaseMessaging? _injected;
  FirebaseMessaging? _messaging;
  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  final StreamController<String> _targets =
      StreamController<String>.broadcast();
  final StreamController<PushTap> _taps = StreamController<PushTap>.broadcast();
  String? _target;
  String _deviceName = '';
  bool _started = false;
  bool _registered = false;
  int _nextId = 0;
  AppLifecycleListener? _lifecycle;

  @override
  String? get target => _target;

  @override
  Stream<String> get targetChanges => _targets.stream;

  @override
  String get platform =>
      defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';

  @override
  String get deviceName => _deviceName;

  /// Taps on a notification: foreground banner, background or cold start.
  Stream<PushTap> get taps => _taps.stream;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      await Firebase.initializeApp();
      // `FirebaseMessaging.instance` reads `Firebase.app()`, which only exists
      // after initializeApp(). Resolving it in the constructor threw
      // core/no-app inside main() before runApp — the app froze on the splash
      // screen for good, because start() runs after the first frame.
      final messaging = _injected ?? FirebaseMessaging.instance;
      _messaging = messaging;
      await _initLocal();
      _deviceName = await _readDeviceName();
      // Listeners before the permission gate: a worker who refuses the prompt
      // and allows notifications later in the system settings still gets the
      // foreground banner and tap navigation without restarting the app.
      messaging.onRegistered.listen(_remember);
      FirebaseMessaging.onMessage.listen(_showForeground);
      FirebaseMessaging.onMessageOpenedApp.listen(_open);
      final initial = await messaging.getInitialMessage();
      if (initial != null) _open(initial);
      _lifecycle = AppLifecycleListener(
        onResume: () => unawaited(_registerIfPermitted()),
      );
      await _registerIfPermitted(requestPermission: true);
    } on Object catch (error) {
      // Missing google-services.json / GoogleService-Info.plist: the app runs
      // without push instead of crashing at boot.
      debugPrint('push disabled: $error');
    }
  }

  /// Detaches the lifecycle hook. The app keeps the service for its whole
  /// lifetime; this exists so the listener is not leaked in tests.
  void dispose() {
    _lifecycle?.dispose();
    _lifecycle = null;
  }

  /// Asks for the permission the first time, then registers the installation
  /// with FCM under its FID. When the worker refuses, every return to the
  /// foreground re-checks the setting and registers as soon as it is allowed.
  Future<void> _registerIfPermitted({bool requestPermission = false}) async {
    final messaging = _messaging;
    if (_registered || messaging == null) return;
    try {
      final settings = requestPermission
          ? await messaging.requestPermission(
              alert: true,
              badge: true,
              sound: true,
            )
          : await messaging.getNotificationSettings();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      await messaging.register();
      _registered = true;
    } on Object catch (error) {
      debugPrint('push registration failed: $error');
    }
  }

  /// Best-effort phone label for `device_name`; empty when unavailable.
  Future<String> _readDeviceName() async {
    try {
      final info = DeviceInfoPlugin();
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final ios = await info.iosInfo;
        return ios.name.isNotEmpty ? ios.name : ios.utsname.machine;
      }
      final android = await info.androidInfo;
      return '${android.manufacturer} ${android.model}'.trim();
    } on Object {
      return '';
    }
  }

  void _remember(String target) {
    if (target.isEmpty) return;
    _target = target;
    _targets.add(target);
  }

  Future<void> _initLocal() async {
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@drawable/ic_stat_saha'),
      iOS: DarwinInitializationSettings(
        // The FCM permission prompt above is the only one the worker sees.
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );
    await _local.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: _onLocalTap,
    );
    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(
          const AndroidNotificationChannel(
            pushChannelId,
            pushChannelName,
            description: 'Atanan ve iptal edilen işler',
            importance: Importance.high,
          ),
        );
  }

  void _onLocalTap(NotificationResponse response) {
    final payload = response.payload;
    if (payload == null || payload.isEmpty) return;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is! Map) return;
      final tap = PushTap.fromData(decoded.cast<String, dynamic>());
      if (tap != null) _taps.add(tap);
    } on FormatException {
      // A malformed payload is not worth crashing the notification tap.
    }
  }

  Future<void> _showForeground(RemoteMessage message) async {
    final title = message.notification?.title ?? '';
    final body = message.notification?.body ?? '';
    if (title.isEmpty && body.isEmpty) return;
    await _local.show(
      id: ++_nextId,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          pushChannelId,
          pushChannelName,
          channelDescription: 'Atanan ve iptal edilen işler',
          icon: pushSmallIcon,
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
      ),
      payload: jsonEncode(message.data),
    );
  }

  void _open(RemoteMessage message) {
    final tap = PushTap.fromData(message.data);
    if (tap != null) _taps.add(tap);
  }
}
