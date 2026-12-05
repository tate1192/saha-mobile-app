import 'package:flutter_test/flutter_test.dart';
import 'package:saha_mobile_app/core/api/mobile_api.dart';
import 'package:saha_mobile_app/core/api/models.dart';
import 'package:saha_mobile_app/core/offline/outbox.dart';
import 'package:saha_mobile_app/features/auth/auth_controller.dart';

import 'login_flow_test.dart' show FakeApi, MemoryStore;

Future<AuthController> _signedIn(FakeApi api, Outbox outbox) async {
  final auth = AuthController(
    apiFactory: (_, _) => api,
    store: MemoryStore(),
    outbox: outbox,
  );
  await auth.restore();
  await auth.signIn(
    server: 'test.uzmantem.com',
    login: 'worker@example.com',
    password: 'x',
  );
  return auth;
}

const _job = Job(
  id: 5,
  reference: 'FO/5',
  subject: 'Kendi isim',
  status: 'progress',
);

void main() {
  test(
    'a status tapped offline is queued and replayed when signal returns',
    () async {
      final api = FakeApi();
      final outbox = Outbox(MemoryOutboxStore());
      final auth = await _signedIn(api, outbox);

      api.writeFailure = ApiException('NETWORK', 'Sunucuya ulaşılamadı.');

      final queued = await auth.setJobStatus(_job, 'done');

      expect(queued.queued, isTrue);
      // The card must show the tap immediately, not wait for the server.
      expect(queued.job.status, 'done');
      expect(queued.message, contains('bağlantı gelince'));
      expect(auth.pendingCount, 1);
      expect(api.statusCalls, 0);

      api.writeFailure = null;
      final report = await auth.flushOutbox();

      expect(report.synced, 1);
      expect(report.pending, 0);
      expect(auth.pendingCount, 0);
      expect(api.statusCalls, 1);
    },
  );

  test('the queue is replayed oldest first', () async {
    final api = FakeApi();
    final outbox = Outbox(MemoryOutboxStore());
    final auth = await _signedIn(api, outbox);

    api.writeFailure = ApiException('NETWORK', 'yok');
    await auth.setJobStatus(_job, 'progress');
    await auth.setJobStatus(_job, 'done');
    api.writeFailure = null;

    final report = await auth.flushOutbox();

    expect(report.synced, 2);
    expect(report.pending, 0);
  });

  test(
    'a write the server refuses is dropped instead of blocking the queue',
    () async {
      final api = FakeApi();
      final outbox = Outbox(MemoryOutboxStore());

      await outbox.add(OutboxKind.jobStatus, 5, {'status': 'done'});
      api.writeFailure = ApiException(
        'FORBIDDEN',
        'Bu işe erişim yok.',
        status: 403,
      );

      final report = await outbox.flush(api, 'access-1');

      expect(report.rejected, ['Bu işe erişim yok.']);
      expect(report.pending, 0);
      expect(await outbox.count(), 0);
    },
  );

  test('a form saved offline keeps its values for replay', () async {
    final api = FakeApi();
    final outbox = Outbox(MemoryOutboxStore());
    final auth = await _signedIn(api, outbox);

    api.writeFailure = ApiException('NETWORK', 'yok');
    final result = await auth.saveForm(9, {'solution': 'Klor uygulandı'}, null);

    expect(result.queued, isTrue);
    expect(result.form, isNull);
    expect(auth.pendingCount, 1);

    final items = await outbox.pending();
    expect(items.single.kind, OutboxKind.formSave);
    expect(items.single.targetId, 9);
    expect(
      (items.single.payload['values'] as Map)['solution'],
      'Klor uygulandı',
    );

    api.writeFailure = null;
    final report = await auth.flushOutbox();
    expect(report.synced, 1);
    expect(api.savedValues?['solution'], 'Klor uygulandı');
  });

  test('a server error is not swallowed as offline', () async {
    final api = FakeApi();
    final auth = await _signedIn(api, Outbox(MemoryOutboxStore()));

    api.writeFailure = ApiException(
      'INVALID_TRANSITION',
      'Kapanmış iş.',
      status: 409,
    );

    expect(() => auth.setJobStatus(_job, 'done'), throwsA(isA<ApiException>()));
    expect(auth.pendingCount, 0);
  });

  test('queued writes survive a restart through the store', () async {
    final store = MemoryOutboxStore();
    final first = Outbox(store);
    await first.add(OutboxKind.jobStatus, 5, {'status': 'done'});

    final second = Outbox(store);
    expect(await second.count(), 1);
    expect((await second.pending()).single.targetId, 5);
  });

  test('job detail fields come from the detail endpoint', () {
    final job = Job.fromJson(const {
      'id': 5,
      'reference': 'FO/5',
      'subject': 'Kendi isim',
      'status': 'planned',
      'type': 'pest',
      'description': 'Klorlama',
      'solution': 'Yapildi',
      'signed': true,
    });

    expect(job.serviceType, 'pest');
    expect(job.description, 'Klorlama');
    expect(job.solution, 'Yapildi');
    expect(job.signed, isTrue);
  });
}
