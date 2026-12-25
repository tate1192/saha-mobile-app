/// What the session needs from push notifications: the phone's messaging
/// target and a stream that fires whenever FCM rotates it.
///
/// Deliberately free of Firebase imports, so the auth controller and its
/// tests do not depend on the plugin: `PushService` is the real
/// implementation.
abstract class PushRegistration {
  /// Firebase Installation ID of this app instance, once FCM registered it.
  String? get target;

  /// Emits the target every time FCM (re)registers the installation.
  Stream<String> get targetChanges;

  /// `android` or `ios`: what the API stores on the device row.
  String get platform;

  /// Human label of the phone ("Samsung SM-A525F", "Recep'in iPhone'u") sent
  /// as `device_name` so the office can tell which phone a row belongs to.
  /// Empty until known or when the platform cannot say.
  String get deviceName;
}
