import 'package:flutter/foundation.dart';

import '../../core/api/form_models.dart';
import '../../core/api/mobile_api.dart';
import '../../core/api/models.dart';
import '../../core/offline/outbox.dart';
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
    Outbox? outbox,
  }) : outbox = outbox ?? Outbox(MemoryOutboxStore());

  final MobileApiBase Function(String baseUrl, String database) apiFactory;
  final SessionStore store;
  final Outbox outbox;

  Session? _session;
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

  /// Writes still waiting for the network.
  int get pendingCount => _pending;

  /// Last server the user signed in to, so the field does not start empty.
  String get lastServer => _session?.baseUrl ?? '';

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

  Future<void> restore() async {
    _session = await store.read();
    if (_session != null) {
      _api = apiFactory(_session!.baseUrl, _session!.database);
      _pending = await outbox.count();
    }
    _restoring = false;
    notifyListeners();
  }

  Future<bool> signIn({
    required String server,
    required String login,
    required String password,
    String database = '',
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
      _pending = await outbox.count();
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
    _session = null;
    _api = null;
    await store.clear();
    notifyListeners();
  }

  /// API bound to the current session; null when signed out.
  MobileApiBase? get api => _api;

  Future<JobPage> jobs({String? status}) async {
    final (session, api) = _bound();
    return api.jobs(token: session.accessToken, status: status);
  }

  Future<Job> jobDetail(int jobId) async {
    final (session, api) = _bound();
    return api.jobDetail(token: session.accessToken, jobId: jobId);
  }

  Future<List<FormSummary>> jobForms(int jobId) async {
    final (session, api) = _bound();
    return api.jobForms(token: session.accessToken, jobId: jobId);
  }

  Future<FormDetail> formDetail(int formId) async {
    final (session, api) = _bound();
    return api.formDetail(token: session.accessToken, formId: formId);
  }

  /// Saves the form, or parks it in the outbox when the phone has no signal.
  Future<FormSaveResult> saveForm(
    int formId,
    Map<String, dynamic> values,
    List<Map<String, dynamic>>? lines,
  ) async {
    final (session, api) = _bound();
    try {
      final form = await api.saveForm(
        token: session.accessToken,
        formId: formId,
        values: values,
        lines: lines,
      );
      return FormSaveResult(form: form);
    } on ApiException catch (caught) {
      if (!caught.isOffline) rethrow;
      await outbox.add(OutboxKind.formSave, formId, {
        'values': values,
        'lines': ?lines,
      });
      await _refreshPending();
      return const FormSaveResult(queued: true);
    }
  }

  Future<void> signForm({
    required int formId,
    required String kind,
    required String name,
    required String imageBase64,
  }) async {
    final (session, api) = _bound();
    await api.signForm(
      token: session.accessToken,
      formId: formId,
      kind: kind,
      name: name,
      imageBase64: imageBase64,
    );
  }

  Future<FormDetail> completeForm(int formId) async {
    final (session, api) = _bound();
    return api.completeForm(token: session.accessToken, formId: formId);
  }

  Future<List<MapEntry<int, String>>> lookup(String model, String query) async {
    final (session, api) = _bound();
    return api.lookup(token: session.accessToken, model: model, query: query);
  }

  /// Changes the job status; without a signal the change is queued and the
  /// card is updated locally so the worker sees his tap registered.
  Future<StatusResult> setJobStatus(Job job, String status) async {
    final (session, api) = _bound();
    try {
      final updated = await api.updateJobStatus(
        token: session.accessToken,
        jobId: job.id,
        status: status,
      );
      return StatusResult(job: updated);
    } on ApiException catch (caught) {
      if (!caught.isOffline) rethrow;
      await outbox.add(OutboxKind.jobStatus, job.id, {
        'status': status,
        'reference': job.reference,
      });
      await _refreshPending();
      return StatusResult(
        job: job.copyWith(status: status),
        queued: true,
        message: 'Bağlantı yok. İşaretlendi, bağlantı gelince gönderilecek.',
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
    final report = await outbox.flush(api, session.accessToken);
    _pending = report.pending;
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
    _pending = await outbox.count();
    notifyListeners();
  }
}
