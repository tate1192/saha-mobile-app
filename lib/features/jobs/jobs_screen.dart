import 'package:material_ui/material_ui.dart';

import '../../core/api/models.dart';
import '../auth/auth_controller.dart';

const _statusLabels = {
  'draft': 'Taslak',
  'planned': 'Planlandı',
  'progress': 'Devam ediyor',
  'done': 'Tamamlandı',
  'cancel': 'İptal',
};

class JobsScreen extends StatefulWidget {
  const JobsScreen({super.key, required this.auth});

  final AuthController auth;

  @override
  State<JobsScreen> createState() => _JobsScreenState();
}

class _JobsScreenState extends State<JobsScreen> {
  List<Job> _jobs = const [];
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await widget.auth.jobs();
      if (!mounted) return;
      setState(() => _jobs = page.jobs);
    } on Exception catch (caught) {
      if (!mounted) return;
      setState(() => _error = caught.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _setStatus(Job job, String status) async {
    try {
      final updated = await widget.auth.updateStatus(job.id, status);
      if (!mounted) return;
      setState(() {
        _jobs = [
          for (final item in _jobs) item.id == updated.id ? updated : item,
        ];
      });
    } on Exception catch (caught) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(caught.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.auth.session?.user;

    return Scaffold(
      appBar: AppBar(
        title: const Text('İşlerim'),
        actions: [
          IconButton(
            tooltip: 'Çıkış',
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await widget.auth.signOut();
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: _buildBody(context, user?.name ?? ''),
      ),
    );
  }

  Widget _buildBody(BuildContext context, String userName) {
    if (_loading && _jobs.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: _load, child: const Text('Tekrar dene')),
        ],
      );
    }
    if (_jobs.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text('$userName için atanmış açık iş yok.'),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: _load, child: const Text('Yenile')),
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      itemCount: _jobs.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) => _JobCard(
        job: _jobs[index],
        onStart: () => _setStatus(_jobs[index], 'progress'),
        onDone: () => _setStatus(_jobs[index], 'done'),
      ),
    );
  }
}

class _JobCard extends StatelessWidget {
  const _JobCard({required this.job, required this.onStart, required this.onDone});

  final Job job;
  final VoidCallback onStart;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final customer = job.customer;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    job.subject.isEmpty ? job.reference : job.subject,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Chip(
                  label: Text(_statusLabels[job.status] ?? job.status),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (customer != null) ...[
              Text(customer.name, style: theme.textTheme.bodyMedium),
              if (customer.address.isNotEmpty)
                Text(customer.address, style: theme.textTheme.bodySmall),
              if (customer.phone.isNotEmpty)
                Text(customer.phone, style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: 12),
            if (!job.isClosed)
              Row(
                children: [
                  if (job.status != 'progress')
                    OutlinedButton(
                      onPressed: onStart,
                      child: const Text('Başladım'),
                    ),
                  if (job.status == 'progress') ...[
                    FilledButton(
                      onPressed: onDone,
                      child: const Text('Bitirdim'),
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }
}
