import 'package:flutter/foundation.dart';

import '../../core/api/mobile_api.dart';
import '../../core/api/models.dart';
import 'session_store.dart';

/// Owns the signed-in session: restore on start, sign in, sign out.
class AuthController extends ChangeNotifier {
  AuthController({required this.apiFactory, required this.store});

  final MobileApiBase Function(String baseUrl) apiFactory;
  final SessionStore store;

  Session? _session;
  MobileApiBase? _api;
  String? _error;
  bool _busy = false;
  bool _restoring = true;

  Session? get session => _session;
  String? get error => _error;
  bool get busy => _busy;
  bool get restoring => _restoring;
  bool get isSignedIn => _session != null;

  /// Last server the user signed in to, so the field does not start empty.
  String get lastServer => _session?.baseUrl ?? '';

  Future<void> restore() async {
    _session = await store.read();
    if (_session != null) {
      _api = apiFactory(_session!.baseUrl);
    }
    _restoring = false;
    notifyListeners();
  }

  Future<bool> signIn({
    required String server,
    required String login,
    required String password,
  }) async {
    _error = null;
    final baseUrl = MobileApi.normalizeBaseUrl(server);
    if (baseUrl.isEmpty) {
      _error = 'Sunucu adresi zorunlu.';
      notifyListeners();
      return false;
    }

    _busy = true;
    notifyListeners();
    try {
      final api = apiFactory(baseUrl);
      final session = await api.login(login: login, password: password);
      _api = api;
      _session = session;
      await store.write(session);
      return true;
    } on ApiException catch (caught) {
      _error = caught.message;
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    _session = null;
    _api = null;
    await store.clear();
    notifyListeners();
  }

  /// API bound to the current session; null when signed out.
  MobileApiBase? get api => _api;

  Future<JobPage> jobs({String? status}) async {
    final session = _session;
    final api = _api;
    if (session == null || api == null) {
      throw ApiException('NO_SESSION', 'Oturum yok.');
    }
    return api.jobs(token: session.accessToken, status: status);
  }

  Future<Job> updateStatus(int jobId, String status) async {
    final session = _session;
    final api = _api;
    if (session == null || api == null) {
      throw ApiException('NO_SESSION', 'Oturum yok.');
    }
    return api.updateJobStatus(
      token: session.accessToken,
      jobId: jobId,
      status: status,
    );
  }
}
