import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/api/form_models.dart';
import '../../core/api/mobile_api.dart';
import '../../core/api/models.dart';
import '../../core/offline/outbox.dart';
import '../../core/push/push_registration.dart';
import '../../core/version.dart';
import 'session_store.dart';

/// What came back from a status change: the best known job plus whether it is
/// still waiting for the network.
class StatusResult {
  const StatusResult({required this.job, this.queued = false, this.message});

  final Job job;
  final bool queued;
  final String? message;
}

/// What came back from a form save. A queued save has no server form: the
/// values are in the outbox and the screen keeps showing what the worker typed.
class FormSaveResult {
  const FormSaveResult({this.form, this.queued = false});

  final FormDetail? form;
  final bool queued;
}

/// Owns the signed-in session: restore on start, sign in, sign out.
class AuthController extends ChangeNotifier {
  AuthController({
    required this.apiFactory,
    required this.store,
    this.profiles,
    Outbox? outbox,
    this.push,
  }) : outbox = outbox ?? Outbox(MemoryOutboxStore()) {
    // A target that arrives while signed in (first registration or a rotated
    // FID) goes to Odoo right away; while signed out there is nobody to
    // attach it to, and the next sign-in uploads the current one.
    push?.targetChanges.listen((_) => _registerPush());
  }

  final MobileApiBase Function(String baseUrl, String database) apiFactory;
  final SessionStore store;

  /// Remembers the last login across sign-outs; null in tests that only care
  /// about the session.
  final LoginProfileStore? profiles;
  final Outbox outbox;

  /// Where this phone can be reached for push; null when push is unavailable
  /// (tests, or a build without Firebase configuration).
  final PushRegistration? push;

  Session? _session;
  LoginProfile? _profile;
  MobileApiBase? _api;
  String? _error;
  String? _errorCode;
  bool _busy = false;
  bool _restoring = true;
  int _pending = 0;

  Session? get session => _session;
  String? get error => _error;

  /// Machine code of the last failure (`NO_DATABASE`, `INVALID_CREDENTIALS`),
  /// so the form can react differently instead of only printing text.
  String? get errorCode => _errorCode;
  bool get busy => _busy;
  bool get restoring => _restoring;
  bool get isSignedIn => _session != null;

  /// Writes still waiting for the network, for the signed-in worker only.
  int get pendingCount => _pending;

  /// Last server the user signed in to, so the field does not start empty.
  /// Survives sign-out through the remembered login profile.
  String get lastServer => _session?.baseUrl ?? _profile?.server ?? '';

  /// Last e-mail that signed in, pre-filled on the login screen after a
  /// sign-out, like the browser's password manager.
  String get lastLogin => _session?.user.login ?? _profile?.login ?? '';

  /// Database the last successful sign-in resolved to; pre-filling it skips
  /// the database round-trip when the server is unchanged.
  String get lastDatabase => _session?.database ?? _profile?.database ?? '';

  /// True when the worker ticked "Şifremi hatırla" on the last sign-in.
  bool get remembersPassword => _profile?.rememberPassword ?? false;

  /// The remembered password; empty unless [remembersPassword] is set.
  String get savedPassword => remembersPassword ? _profile?.password ?? '' : '';

  /// Database the current session runs on; empty on single-database servers.
  String get database => _session?.database ?? '';

  /// Databases the server offers, so the login screen can pick the only one
  /// without asking. An unreachable or closed-off server yields an empty list.
  Future<List<String>> databases(String server) async {
    final baseUrl = MobileApi.normalizeBaseUrl(server);
    if (baseUrl.isEmpty) return const [];
    try {
      return await apiFactory(baseUrl, '').databases();
    } on ApiException {
      return const [];
    }
  }

  /// True when this device still carries a saved login profile.
  bool get hasSavedLogin => _profile != null;

  /// Forgets the saved login on this device (shared-phone hygiene): the
  /// profile leaves the keystore and the login screen starts empty again.
  /// The live session, if any, is untouched.
  Future<void> forgetLogin() async {
    _profile = null;
    await profiles?.clear();
    notifyListeners();
  }

  Future<void> restore() async {
    _session = await store.read();
    _profile = await profiles?.read();
    if (_session != null) {
      _api = apiFactory(_session!.baseUrl, _session!.database);
      _pending = await outbox.count(userId: _session!.user.id);
      unawaited(_registerPush());
    }
    _restoring = false;
    notifyListeners();
  }

  Future<bool> signIn({
    required String server,
    required String login,
    required String password,
    String database = '',
    bool rememberPassword = false,
  }) async {
    _error = null;
    _errorCode = null;
    final baseUrl = MobileApi.normalizeBaseUrl(server);
    if (baseUrl.isEmpty) {
      _error = 'Sunucu adresi zorunlu.';
      notifyListeners();
      return false;
    }

    _busy = true;
    notifyListeners();
    try {
      final api = apiFactory(baseUrl, database);
      final session = await api.login(login: login, password: password);
      _api = api;
      _session = session;
      await store.write(session);
      // Remember what this worker types for the next sign-in, across
      // sign-outs. The password joins only when he asked for it.
      _profile = LoginProfile(
        server: baseUrl,
        login: login.trim(),
        database: database,
        rememberPassword: rememberPassword,
        password: rememberPassword ? password : null,
      );
      await profiles?.write(_profile!);
      _pending = await outbox.count(userId: session.user.id);
      unawaited(_registerPush());
      return true;
    } on ApiException catch (caught) {
      _error = caught.message;
      _errorCode = caught.code;
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    final session = _session;
    final api = _api;
    final target = push?.target;
    _session = null;
    _api = null;
    _pending = 0;
    await store.clear();
    // The login profile (server, e-mail, maybe password) is deliberately
    // kept: the worker logs back in without retyping anything.
    notifyListeners();
    // Revoke server-side too. Best effort: the local session is already gone
    // even when there is no signal. The outbox keeps the worker's writes
    // user-scoped, so they wait for that worker instead of leaking to the next.
    if (session == null || api == null) return;
    if (target != null && target.isNotEmpty) {
      try {
        await api.unregisterPushDevice(
          token: session.accessToken,
          target: target,
        );
      } on ApiException {
        // Expired access token leaves the row behind; the next sign-in on
        // this phone moves it to the new user anyway.
      }
    }
    try {
      await api.logout(
        token: session.accessToken,
        refreshToken: session.refreshToken,
      );
    } on ApiException {
      // Nothing else to do; the token expires on its own.
    }
  }

  /// Tells the server where to reach this phone (FID). Best effort: a failure
  /// retries on the next FID registration or app start, and must never block
  /// sign-in or the job list.
  Future<void> _registerPush() async {
    final registration = push;
    final target = registration?.target;
    if (registration == null || target == null || _session == null) return;
    try {
      await _call(
        (session, api) => api.registerPushDevice(
          token: session.accessToken,
          target: target,
          targetType: 'fid',
          platform: registration.platform,
          deviceName: registration.deviceName,
          appVersion: appVersion,
        ),
      );
    } on ApiException {
      // See the doc comment above: nothing to show the worker.
    }
  }

  /// API bound to the current session; null when signed out.
  MobileApiBase? get api => _api;

  /// Rotates the token pair using the stored refresh token (12h access /
  /// 30d refresh on the server, with rotation). MobileApi keeps the pinned
  /// database on the new Session.
  Future<bool> _refresh() async {
    final session = _session;
    final api = _api;
    if (session == null || api == null || session.refreshToken.isEmpty) {
      return false;
    }
    try {
      final fresh = await api.refresh(refreshToken: session.refreshToken);
      _session = fresh;
      await store.write(fresh);
      notifyListeners();
      return true;
    } on ApiException {
      return false;
    }
  }

  /// Every authenticated call goes through here: a 401 refreshes the session
  /// and retries once, so an expired token never becomes a dead end (and never
  /// causes a queued write to be dropped).
  Future<T> _call<T>(
    Future<T> Function(Session session, MobileApiBase api) body,
  ) async {
    final (session, api) = _bound();
    try {
      return await body(session, api);
    } on ApiException catch (caught) {
      if (!caught.isUnauthorized || !await _refresh()) rethrow;
      final (fresh, api2) = _bound();
      return await body(fresh, api2);
    }
  }

  Future<JobPage> jobs({String? status, int page = 1, int pageSize = 20}) =>
      _call(
        (session, api) => api.jobs(
          token: session.accessToken,
          status: status,
          page: page,
          pageSize: pageSize,
        ),
      );

  Future<Job> jobDetail(int jobId) => _call(
    (session, api) => api.jobDetail(token: session.accessToken, jobId: jobId),
  );

  Future<List<FormSummary>> jobForms(int jobId) => _call(
    (session, api) => api.jobForms(token: session.accessToken, jobId: jobId),
  );

  Future<FormDetail> formDetail(int formId) => _call(
    (session, api) =>
        api.formDetail(token: session.accessToken, formId: formId),
  );

  /// Saves the form, or parks it in the outbox when the phone has no signal.
  ///
  /// [expectedWriteDate] is only used for the live call. A queued replay
  /// deliberately omits it: a 409 there would either drop the worker's data
  /// or block the queue forever. Offline conflict resolution is a separate
  /// feature; the queue keeps last-write-wins behaviour, unchanged.
  Future<FormSaveResult> saveForm(
    int formId,
    Map<String, dynamic> values,
    List<Map<String, dynamic>>? lines, {
    String? expectedWriteDate,
  }) async {
    try {
      final form = await _call(
        (session, api) => api.saveForm(
          token: session.accessToken,
          formId: formId,
          values: values,
          lines: lines,
          expectedWriteDate: expectedWriteDate,
        ),
      );
      return FormSaveResult(form: form);
    } on ApiException catch (caught) {
      if (!caught.isOffline) rethrow;
      await outbox.add(OutboxKind.formSave, formId, {
        'values': values,
        'lines': ?lines,
      }, userId: _session!.user.id);
      await _refreshPending();
      return const FormSaveResult(queued: true);
    }
  }

  /// Returns true when the signature reached the server, false when queued.
  Future<bool> signForm({
    required int formId,
    required String kind,
    required String name,
    required String imageBase64,
    String? expectedWriteDate,
  }) async {
    try {
      await _call(
        (session, api) => api.signForm(
          token: session.accessToken,
          formId: formId,
          kind: kind,
          name: name,
          imageBase64: imageBase64,
          expectedWriteDate: expectedWriteDate,
        ),
      );
      return true;
    } on ApiException catch (caught) {
      if (!caught.isOffline) rethrow;
      await outbox.add(OutboxKind.formSignature, formId, {
        'kind': kind,
        'name': name,
        'image': imageBase64,
      }, userId: _session!.user.id);
      await _refreshPending();
      return false;
    }
  }

  /// Returns null when the completion itself had to be queued. The queued
  /// save/signature before it are replayed first, so the server sees the
  /// signatures before completeForm checks them.
  Future<FormDetail?> completeForm(
    int formId, {
    String? expectedWriteDate,
  }) async {
    try {
      return await _call(
        (session, api) => api.completeForm(
          token: session.accessToken,
          formId: formId,
          expectedWriteDate: expectedWriteDate,
        ),
      );
    } on ApiException catch (caught) {
      if (!caught.isOffline) rethrow;
      await outbox.add(
        OutboxKind.formComplete,
        formId,
        <String, dynamic>{},
        userId: _session!.user.id,
      );
      await _refreshPending();
      return null;
    }
  }

  Future<List<MapEntry<int, String>>> lookup(String model, String query) =>
      _call(
        (session, api) =>
            api.lookup(token: session.accessToken, model: model, query: query),
      );

  /// Changes the job status; without a signal the change is queued and the
  /// card is updated locally so the worker sees his tap registered.
  Future<StatusResult> setJobStatus(Job job, String status) async {
    try {
      final updated = await _call(
        (session, api) => api.updateJobStatus(
          token: session.accessToken,
          jobId: job.id,
          status: status,
          expectedWriteDate: job.writeDate,
        ),
      );
      return StatusResult(job: updated);
    } on ApiException catch (caught) {
      if (!caught.isOffline) rethrow;
      await outbox.add(OutboxKind.jobStatus, job.id, {
        'status': status,
        'reference': job.reference,
      }, userId: _session!.user.id);
      await _refreshPending();
      return StatusResult(
        job: job.copyWith(status: status),
        queued: true,
        message: 'Bağlantı yok. İşaretlendi, bağlantı gelince gönderilecek.',
      );
    }
  }

  /// Saves the outcome fields (solution, and description when sent) on the
  /// job: live through ``POST /jobs/<id>``, or queued when the phone is off.
  Future<StatusResult> saveJob(
    Job job, {
    String? description,
    String? solution,
  }) async {
    try {
      final updated = await _call(
        (session, api) => api.saveJob(
          token: session.accessToken,
          jobId: job.id,
          description: description,
          solution: solution,
          expectedWriteDate: job.writeDate,
        ),
      );
      return StatusResult(job: updated);
    } on ApiException catch (caught) {
      if (!caught.isOffline) rethrow;
      await outbox.add(OutboxKind.jobSave, job.id, {
        'description': ?description,
        'solution': ?solution,
        'reference': job.reference,
      }, userId: _session!.user.id);
      await _refreshPending();
      return StatusResult(
        job: job.copyWith(solution: solution ?? job.solution),
        queued: true,
        message: 'Bağlantı yok. Kaydedildi, bağlantı gelince gönderilecek.',
      );
    }
  }

  /// Sends everything waiting in the outbox. Safe to call on every screen open,
  /// app resume and pull to refresh.
  Future<OutboxReport> flushOutbox() async {
    final session = _session;
    final api = _api;
    if (session == null || api == null || _pending == 0) {
      return OutboxReport(pending: _pending);
    }
    var report = await outbox.flush(
      api,
      session.accessToken,
      userId: session.user.id,
    );
    // A 401 stops the replay with the queue intact; refresh and try once more.
    if (report.unauthorized && await _refresh()) {
      final fresh = _session!;
      report = await outbox.flush(
        api,
        fresh.accessToken,
        userId: fresh.user.id,
      );
    }
    _pending = await outbox.count(userId: session.user.id);
    notifyListeners();
    return report;
  }

  (Session, MobileApiBase) _bound() {
    final session = _session;
    final api = _api;
    if (session == null || api == null) {
      throw ApiException('NO_SESSION', 'Oturum yok.');
    }
    return (session, api);
  }

  Future<void> _refreshPending() async {
    final session = _session;
    _pending = session == null
        ? 0
        : await outbox.count(userId: session.user.id);
    notifyListeners();
  }
}
