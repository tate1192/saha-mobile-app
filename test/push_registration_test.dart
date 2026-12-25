import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:saha_mobile_app/core/api/mobile_api.dart';
import 'package:saha_mobile_app/core/api/models.dart';
import 'package:saha_mobile_app/core/push/push_registration.dart';
import 'package:saha_mobile_app/core/push/push_service.dart';
import 'package:saha_mobile_app/features/auth/auth_controller.dart';
import 'package:saha_mobile_app/features/auth/session_store.dart';

/// The fake phone: one FID that FCM may emit at any moment.
class FakePush implements PushRegistration {
  FakePush({
    this.platform = 'android',
    this.target,
    this.deviceName = 'Pixel 8',
  });

  @override
  String? target;

  @override
  final String platform;

  @override
  final String deviceName;

  final StreamController<String> _targets =
      StreamController<String>.broadcast();

  @override
  Stream<String> get targetChanges => _targets.stream;

  /// Simulates FCM registering the installation (first start or rotation).
  void emit(String fid) {
    target = fid;
    _targets.add(fid);
  }
}

class _Store implements SessionStore {
  _Store([this.value]);

  Session? value;

  @override
  Future<Session?> read() async => value;

  @override
  Future<void> write(Session session) async => value = session;

  @override
  Future<void> clear() async => value = null;
}

/// Only the calls the auth controller makes in these tests; anything else
/// hits [noSuchMethod], so a new API method fails loudly here instead of
/// silently returning null.
class _Api implements MobileApiBase {
  final List<String> registered = [];
  final List<String> unregistered = [];
  ApiException? pushFailure;

  static const _session = Session(
    baseUrl: 'https://saha.example.com',
    accessToken: 'access-1',
    refreshToken: 'refresh-1',
    user: ApiUser(id: 1, name: 'Saha Personeli', login: 'worker@example.com'),
  );

  @override
  Future<Session> login({
    required String login,
    required String password,
    String deviceName = 'test',
  }) async => _session;

  @override
  Future<void> logout({
    required String token,
    required String refreshToken,
  }) async {}

  @override
  Future<void> registerPushDevice({
    required String token,
    required String target,
    required String targetType,
    required String platform,
    required String deviceName,
    required String appVersion,
  }) async {
    if (pushFailure != null) throw pushFailure!;
    registered.add('$target|$targetType|$platform|$deviceName');
  }

  @override
  Future<void> unregisterPushDevice({
    required String token,
    required String target,
  }) async {
    unregistered.add(target);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

AuthController _controller(_Api api, _Store store, FakePush push) {
  return AuthController(apiFactory: (_, _) => api, store: store, push: push);
}

void main() {
  group('push registration', () {
    test('signing in uploads the FID with the platform', () async {
      final api = _Api();
      final push = FakePush(target: 'fid-abc', platform: 'android');
      final auth = _controller(api, _Store(), push);
      await auth.restore();

      final ok = await auth.signIn(
        server: 'https://saha.example.com',
        login: 'worker@example.com',
        password: 'secret',
      );
      await pumpEventQueue();

      expect(ok, isTrue);
      expect(api.registered, ['fid-abc|fid|android|Pixel 8']);
    });

    test('a FID that arrives after sign-in is uploaded too', () async {
      final api = _Api();
      final push = FakePush();
      final auth = _controller(api, _Store(), push);
      await auth.restore();
      await auth.signIn(
        server: 'https://saha.example.com',
        login: 'worker@example.com',
        password: 'secret',
      );
      await pumpEventQueue();
      expect(api.registered, isEmpty);

      push.emit('fid-late');
      await pumpEventQueue();

      expect(api.registered, ['fid-late|fid|android|Pixel 8']);
    });

    test('a rotated FID replaces the registered target', () async {
      final api = _Api();
      final push = FakePush(target: 'fid-old');
      final auth = _controller(api, _Store(), push);
      await auth.restore();
      await auth.signIn(
        server: 'https://saha.example.com',
        login: 'worker@example.com',
        password: 'secret',
      );
      await pumpEventQueue();

      push.emit('fid-new');
      await pumpEventQueue();

      expect(api.registered, [
        'fid-old|fid|android|Pixel 8',
        'fid-new|fid|android|Pixel 8',
      ]);
    });

    test('restoring a stored session uploads the FID', () async {
      final api = _Api();
      final push = FakePush(target: 'fid-restored');
      final store = _Store(
        const Session(
          baseUrl: 'https://saha.example.com',
          accessToken: 'access-1',
          refreshToken: 'refresh-1',
          user: ApiUser(
            id: 1,
            name: 'Saha Personeli',
            login: 'worker@example.com',
          ),
        ),
      );
      final auth = _controller(api, store, push);
      await auth.restore();
      await pumpEventQueue();

      expect(api.registered, ['fid-restored|fid|android|Pixel 8']);
    });

    test('a failed upload does not fail the sign-in', () async {
      final api = _Api()
        ..pushFailure = ApiException('SERVER', 'boom', status: 500);
      final push = FakePush(target: 'fid-abc');
      final auth = _controller(api, _Store(), push);
      await auth.restore();

      final ok = await auth.signIn(
        server: 'https://saha.example.com',
        login: 'worker@example.com',
        password: 'secret',
      );
      await pumpEventQueue();

      expect(ok, isTrue);
      expect(auth.isSignedIn, isTrue);
      expect(api.registered, isEmpty);
    });

    test('signing out unregisters the phone before the logout', () async {
      final api = _Api();
      final push = FakePush(target: 'fid-abc');
      final auth = _controller(api, _Store(), push);
      await auth.restore();
      await auth.signIn(
        server: 'https://saha.example.com',
        login: 'worker@example.com',
        password: 'secret',
      );
      await pumpEventQueue();

      await auth.signOut();

      expect(api.unregistered, ['fid-abc']);
      expect(auth.isSignedIn, isFalse);
    });

    test('a FID arriving while signed out is not sent', () async {
      final api = _Api();
      final push = FakePush();
      final auth = _controller(api, _Store(), push);
      await auth.restore();

      push.emit('fid-idle');
      await pumpEventQueue();

      expect(api.registered, isEmpty);
    });
  });

  group('PushService startup', () {
    test('can be constructed before Firebase.initializeApp', () {
      // main() builds the service before runApp and only calls start() after
      // the first frame. Resolving FirebaseMessaging.instance in the
      // constructor threw core/no-app there and froze the app on the splash.
      expect(PushService(), isA<PushRegistration>());
    });
  });

  group('PushTap', () {
    test('parses the job payload the server sends', () {
      final tap = PushTap.fromData({
        'type': 'job',
        'job_id': '42',
        'event': 'assigned',
      });
      expect(tap, isNotNull);
      expect(tap!.jobId, 42);
      expect(tap.event, 'assigned');
    });

    test('ignores payloads that are not a job or carry no id', () {
      expect(PushTap.fromData({'type': 'form', 'job_id': '1'}), isNull);
      expect(PushTap.fromData({'type': 'job'}), isNull);
      expect(PushTap.fromData({'type': 'job', 'job_id': 'abc'}), isNull);
    });
  });
}
