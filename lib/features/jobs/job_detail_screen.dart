import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api/mobile_api.dart';
import '../../core/api/models.dart';
import '../auth/auth_controller.dart';

const _statusLabels = {
  'draft': 'Taslak',
  'planned': 'Planlandı',
  'progress': 'Devam ediyor',
  'done': 'Tamamlandı',
  'cancel': 'İptal',
};

String _shortDate(DateTime? value) {
  if (value == null) return '—';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(value.day)}.${two(value.month)}.${value.year} '
      '${two(value.hour)}:${two(value.minute)}';
}

/// One job with everything the field worker needs on site: who to call, where
/// to go, what was asked and where he writes what he did.
class JobDetailScreen extends StatefulWidget {
  const JobDetailScreen({
    super.key,
    required this.auth,
    required this.jobId,
    this.initial,
  });

  final AuthController auth;
  final int jobId;

  /// The row from the list, shown while the detail call is in flight so the
  /// screen never opens empty.
  final Job? initial;

  @override
  State<JobDetailScreen> createState() => _JobDetailScreenState();
}

class _JobDetailScreenState extends State<JobDetailScreen> {
  Job? _job;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  final TextEditingController _solution = TextEditingController();

  /// True once the worker typed in the solution box: a background reload must
  /// not overwrite what he is writing with the server's older text.
  bool _solutionDirty = false;

  @override
  void initState() {
    super.initState();
    _job = widget.initial;
    _load();
  }

  @override
  void dispose() {
    _solution.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final job = await widget.auth.jobDetail(widget.jobId);
      if (!mounted) return;
      setState(() {
        _job = job;
        if (!_solutionDirty) _solution.text = job.solution;
      });
    } on Exception catch (caught) {
      if (!mounted) return;
      setState(() => _error = caught.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Sends the outcome fields (solution, description when edited) through
  /// ``POST /jobs/<id>``; offline it is queued and the screen keeps the text.
  Future<void> _saveSolution() async {
    final job = _job;
    if (job == null) return;
    setState(() => _busy = true);
    try {
      final result = await widget.auth.saveJob(job, solution: _solution.text);
      if (!mounted) return;
      setState(() {
        _job = result.job;
        _solutionDirty = false;
        _solution.text = result.job.solution;
      });
      _toast(result.message ?? 'Kaydedildi.');
    } on ApiException catch (caught) {
      if (!mounted) return;
      if (caught.isConflict) {
        _toast('${caught.message} Sayfa yenilendi, tekrar kaydet.');
        await _load();
      } else {
        _toast(caught.toString());
      }
    } on Exception catch (caught) {
      if (!mounted) return;
      _toast(caught.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setStatus(String status) async {
    final job = _job;
    if (job == null) return;
    setState(() => _busy = true);
    try {
      final result = await widget.auth.setJobStatus(job, status);
      if (!mounted) return;
      setState(() => _job = result.job);
      if (result.message != null) _toast(result.message!);
    } on ApiException catch (caught) {
      if (!mounted) return;
      if (caught.isConflict) {
        // The office changed the job meanwhile (issue #16): show its message,
        // reload the truth, and let the worker tap the action again — the
        // only retry path that keeps their intent one tap away.
        _toast('${caught.message} Sayfa yenilendi, tekrar dokun.');
        await _load();
      } else {
        _toast(caught.toString());
      }
    } on Exception catch (caught) {
      if (!mounted) return;
      _toast(caught.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _call(String phone) async {
    final uri = Uri(scheme: 'tel', path: phone.replaceAll(' ', ''));
    if (!await launchUrl(uri)) {
      if (mounted) _toast('Arama başlatılamadı: $phone');
    }
  }

  Future<void> _navigate(String address, {double? lat, double? lng}) async {
    // Prefer coordinates: a geocoded pin lands the worker exactly, a text
    // query can miss when the office address is free-form.
    final target = lat != null && lng != null ? '$lat,$lng' : address;
    final uri = Uri.https('maps.google.com', '/', {'q': target});
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) _toast('Harita açılamadı: $target');
    }
  }

  @override
  Widget build(BuildContext context) {
    final job = _job;
    return Scaffold(
      appBar: AppBar(title: Text(job?.reference ?? 'İş')),
      body: RefreshIndicator(onRefresh: _load, child: _buildBody(job)),
      bottomNavigationBar: job == null || job.isClosed
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    if (job.status != 'progress')
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _busy
                              ? null
                              : () => _setStatus('progress'),
                          child: const Text('Başladım'),
                        ),
                      ),
                    if (job.status == 'progress')
                      Expanded(
                        child: FilledButton(
                          onPressed: _busy ? null : () => _setStatus('done'),
                          child: const Text('Bitirdim'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildBody(Job? job) {
    if (job == null) {
      // No cached row and the detail call has not answered (yet or at all).
      if (_loading && _error == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(
            _error ?? 'İş yüklenemedi.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: _load, child: const Text('Tekrar dene')),
        ],
      );
    }

    final theme = Theme.of(context);
    final customer = job.customer;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                job.subject.isEmpty ? job.reference : job.subject,
                style: theme.textTheme.titleLarge,
              ),
            ),
            Chip(label: Text(_statusLabels[job.status] ?? job.status)),
          ],
        ),
        if (job.serviceType.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(job.serviceType, style: theme.textTheme.bodySmall),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Son yenileme başarısız: $_error',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        const SizedBox(height: 16),
        if (customer != null || job.displayAddress.isNotEmpty)
          _CustomerCard(
            customer: customer,
            serviceAddress: job.displayAddress,
            contact: job.contact,
            onCall: job.callPhone.isEmpty ? null : () => _call(job.callPhone),
            onNavigate:
                job.displayAddress.isEmpty &&
                    (job.latitude == null || job.longitude == null)
                ? null
                : () => _navigate(
                    job.displayAddress,
                    lat: job.latitude,
                    lng: job.longitude,
                  ),
          ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            children: [
              _InfoRow(label: 'Başlangıç', value: _shortDate(job.start)),
              _InfoRow(label: 'Bitiş', value: _shortDate(job.end)),
              if (job.teamName != null)
                _InfoRow(label: 'Ekip', value: job.teamName!),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _Section(
          title: 'Yapılacak iş',
          body: job.description.isEmpty ? '—' : job.description,
        ),
        const SizedBox(height: 12),
        _SolutionCard(
          controller: _solution,
          readOnly: job.isClosed,
          busy: _busy,
          onChanged: () => _solutionDirty = true,
          onSave: _busy ? null : _saveSolution,
        ),
      ],
    );
  }
}

class _SolutionCard extends StatelessWidget {
  const _SolutionCard({
    required this.controller,
    required this.readOnly,
    required this.busy,
    required this.onChanged,
    required this.onSave,
  });

  final TextEditingController controller;
  final bool readOnly;
  final bool busy;
  final VoidCallback onChanged;
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Yapılan iş', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            if (readOnly)
              Text(controller.text.isEmpty ? '—' : controller.text)
            else ...[
              TextField(
                controller: controller,
                onChanged: (_) => onChanged(),
                enabled: !busy,
                minLines: 2,
                maxLines: 6,
                decoration: const InputDecoration(
                  hintText: 'Yaptığın işi yaz...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: onSave,
                  child: const Text('Kaydet'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CustomerCard extends StatelessWidget {
  const _CustomerCard({
    this.customer,
    required this.serviceAddress,
    this.contact,
    this.onCall,
    this.onNavigate,
  });

  final JobCustomer? customer;
  final String serviceAddress;
  final JobContact? contact;
  final VoidCallback? onCall;
  final VoidCallback? onNavigate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = customer?.name ?? '';
    // Older payloads fold the phone into the customer; show whichever the
    // server actually filled. The call button already picks the right number.
    final contactName = contact?.name ?? '';
    final phone = contact?.phone ?? '';
    final fallbackPhone = customer?.phone ?? '';
    final shownPhone = phone.isNotEmpty ? phone : fallbackPhone;
    final email = contact?.email ?? '';
    // The caller passes Job.displayAddress, which already falls back to the
    // customer's address; the field stays a plain string here.
    final address = serviceAddress;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (name.isNotEmpty) ...[
              Text('Müşteri', style: theme.textTheme.labelSmall),
              Text(name, style: theme.textTheme.titleMedium),
            ],
            if (address.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Servis Adresi', style: theme.textTheme.labelSmall),
              Text(address, style: theme.textTheme.bodyMedium),
            ],
            if (contactName.isNotEmpty ||
                shownPhone.isNotEmpty ||
                email.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text('Kontak', style: theme.textTheme.labelSmall),
              if (contactName.isNotEmpty)
                Text(contactName, style: theme.textTheme.bodyMedium),
              if (shownPhone.isNotEmpty)
                Text(shownPhone, style: theme.textTheme.bodyMedium),
              if (email.isNotEmpty)
                Text(email, style: theme.textTheme.bodyMedium),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onCall,
                    icon: const Icon(Icons.phone),
                    label: const Text('Ara'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onNavigate,
                    icon: const Icon(Icons.map_outlined),
                    label: const Text('Yol tarifi'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 96,
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleSmall),
            const SizedBox(height: 6),
            Text(body),
          ],
        ),
      ),
    );
  }
}
