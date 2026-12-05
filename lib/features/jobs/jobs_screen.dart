import 'package:material_ui/material_ui.dart';

import '../../core/api/models.dart';
import '../../theme/theme_button.dart';
import '../../theme/theme_controller.dart';
import '../auth/auth_controller.dart';
import 'job_detail_screen.dart';

const _statusLabels = {
  'draft': 'Taslak',
  'planned': 'Planlandı',
  'progress': 'Devam ediyor',
  'done': 'Tamamlandı',
  'cancel': 'İptal',
};

class JobsScreen extends StatefulWidget {
  const JobsScreen({super.key, required this.auth, this.theme});

  final AuthController auth;
  final ThemeController? theme;

  @override
  State<JobsScreen> createState() => _JobsScreenState();
}

class _JobsScreenState extends State<JobsScreen> {
  List<Job> _jobs = const [];
  String? _error;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  int _page = 1;
  final ScrollController _scroll = ScrollController();

  /// Jobs whose status change is still sitting in the outbox.
  final Set<int> _queued = {};

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _load();
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < 240 &&
        _hasMore &&
        !_loadingMore &&
        !_loading) {
      _loadMore();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _page = 1;
      _hasMore = false;
    });
    // Anything tapped without signal goes out first, so the list that follows
    // shows the server's truth rather than an optimistic local state.
    await _flush(quiet: true);
    try {
      final page = await widget.auth.jobs(page: 1);
      if (!mounted) return;
      setState(() {
        _jobs = page.jobs;
        _hasMore = page.hasMore;
      });
    } on Exception catch (caught) {
      if (!mounted) return;
      setState(() => _error = caught.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// The server paginates /jobs; without this a worker with more than 20 open
  /// jobs never sees the rest of the list.
  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final next = _page + 1;
      final page = await widget.auth.jobs(page: next);
      if (!mounted) return;
      setState(() {
        _page = next;
        _jobs = [..._jobs, ...page.jobs];
        _hasMore = page.hasMore;
      });
    } on Exception catch (caught) {
      if (mounted) _toast(caught.toString());
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _flush({bool quiet = false}) async {
    if (widget.auth.pendingCount == 0) return;
    try {
      final report = await widget.auth.flushOutbox();
      if (!mounted) return;
      if (report.rejected.isNotEmpty) {
        _toast('Gönderilemedi: ${report.rejected.first}');
      } else if (!quiet && report.synced > 0) {
        _toast('${report.synced} kayıt gönderildi');
      }
      if (report.synced > 0 || report.rejected.isNotEmpty) {
        setState(_queued.clear);
      }
    } on Exception catch (caught) {
      if (mounted && !quiet) _toast(caught.toString());
    }
  }

  Future<void> _openJob(Job job) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            JobDetailScreen(auth: widget.auth, jobId: job.id, initial: job),
      ),
    );
    if (mounted) _load();
  }

  Future<void> _setStatus(Job job, String status) async {
    try {
      final result = await widget.auth.setJobStatus(job, status);
      if (!mounted) return;
      setState(() {
        _jobs = [
          for (final item in _jobs)
            item.id == result.job.id ? result.job : item,
        ];
        if (result.queued) {
          _queued.add(result.job.id);
        } else {
          _queued.remove(result.job.id);
        }
      });
      if (result.message != null) _toast(result.message!);
    } on Exception catch (caught) {
      if (!mounted) return;
      _toast(caught.toString());
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.auth.session?.user;

    return Scaffold(
      appBar: AppBar(
        title: const Text('İşlerim'),
        actions: [
          if (widget.auth.pendingCount > 0)
            TextButton.icon(
              onPressed: () => _flush(),
              icon: const Icon(Icons.cloud_upload_outlined, size: 18),
              label: Text('${widget.auth.pendingCount}'),
            ),
          if (widget.theme != null) ThemeButton(controller: widget.theme!),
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
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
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
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      itemCount: _jobs.length + (_hasMore ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        if (index >= _jobs.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: _loadingMore
                  ? const CircularProgressIndicator()
                  : TextButton(
                      onPressed: _loadMore,
                      child: const Text('Daha fazla yükle'),
                    ),
            ),
          );
        }
        final job = _jobs[index];
        return _JobCard(
          job: job,
          queued: _queued.contains(job.id),
          onStart: () => _setStatus(job, 'progress'),
          onDone: () => _setStatus(job, 'done'),
          onOpen: () => _openJob(job),
        );
      },
    );
  }
}

class _JobCard extends StatelessWidget {
  const _JobCard({
    required this.job,
    required this.onStart,
    required this.onDone,
    required this.onOpen,
    this.queued = false,
  });

  final Job job;
  final VoidCallback onStart;
  final VoidCallback onDone;
  final VoidCallback onOpen;

  /// Status change recorded on the phone, not yet on the server.
  final bool queued;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final customer = job.customer;

    return Card(
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(12),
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
              if (customer != null || job.displayAddress.isNotEmpty) ...[
                if (customer != null && customer.name.isNotEmpty)
                  Text(customer.name, style: theme.textTheme.bodyMedium),
                if (job.displayAddress.isNotEmpty)
                  Text(job.displayAddress, style: theme.textTheme.bodySmall),
                if (customer != null && customer.phone.isNotEmpty)
                  Text(customer.phone, style: theme.textTheme.bodySmall),
              ],
              const SizedBox(height: 12),
              if (queued)
                Row(
                  children: [
                    const Icon(Icons.cloud_off_outlined, size: 16),
                    const SizedBox(width: 6),
                    Text('Gönderim bekliyor', style: theme.textTheme.bodySmall),
                  ],
                ),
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
      ),
    );
  }
}
