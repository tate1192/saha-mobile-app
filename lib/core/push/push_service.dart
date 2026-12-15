import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'push_registration.dart';

/// Android notification channel the server targets (`channel_id`).
const String pushChannelId = 'saha_jobs';
const String pushChannelName = 'İş bildirimleri';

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

/// Firebase Cloud Messaging wrapper: permission, FID registration, the
/// foreground banner (FCM only shows the tray notification while the app is
/// in the background) and the tap events the UI listens to.
///
/// [start] never throws: a build without Firebase configuration (an iOS build
/// before GoogleService-Info.plist is added) keeps working, just without
/// notifications.
class PushService implements PushRegistration {
  PushService({FirebaseMessaging? messaging})
    : _messaging = messaging ?? FirebaseMessaging.instance;

  final FirebaseMessaging _messaging;
  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  final StreamController<String> _targets =
      StreamController<String>.broadcast();
  final StreamController<PushTap> _taps = StreamController<PushTap>.broadcast();
  String? _target;
  bool _started = false;
  int _nextId = 0;

  @override
  String? get target => _target;

  @override
  Stream<String> get targetChanges => _targets.stream;

  @override
  String get platform =>
      defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';

  /// Taps on a notification: foreground banner, background or cold start.
  Stream<PushTap> get taps => _taps.stream;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      await Firebase.initializeApp();
      await _initLocal();
      FirebaseMessaging.onBackgroundMessage(pushBackgroundHandler);
      final settings = await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        // Nothing can be shown; the worker can still allow notifications in
        // the system settings and FCM registers on the next start.
        return;
      }
      _messaging.onRegistered.listen(_remember);
      await _messaging.register();
      FirebaseMessaging.onMessage.listen(_showForeground);
      FirebaseMessaging.onMessageOpenedApp.listen(_open);
      final initial = await _messaging.getInitialMessage();
      if (initial != null) _open(initial);
    } on Object catch (error) {
      // Missing google-services.json / GoogleService-Info.plist: the app runs
      // without push instead of crashing at boot.
      debugPrint('push disabled: $error');
    }
  }

  void _remember(String target) {
    if (target.isEmpty) return;
    _target = target;
    _targets.add(target);
  }

  Future<void> _initLocal() async {
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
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
