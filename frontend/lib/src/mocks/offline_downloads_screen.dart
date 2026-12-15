import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:frontend/core/services/offline_download_manager.dart';
import 'package:frontend/core/utils/responsive.dart';
import 'package:frontend/data/models/mock_test_model.dart';
import 'package:frontend/widgets/app_theme.dart';
import 'widgets/offline_download_tile.dart';

class OfflineDownloadsScreen extends StatefulWidget {
  final List<MockTest> mocks;
  final String? examType;

  const OfflineDownloadsScreen({
    super.key,
    required this.mocks,
    this.examType,
  });

  @override
  State<OfflineDownloadsScreen> createState() => _OfflineDownloadsScreenState();
}

class _OfflineDownloadsScreenState extends State<OfflineDownloadsScreen> {
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
  }

  Future<void> _sync() async {
    final manager = context.read<OfflineDownloadManager>();
    await manager.syncFromMocks(widget.mocks);
    if (!mounted) return;
    setState(() => _loading = false);
  }

  Future<void> _confirmDelete(
    OfflineDownloadManager manager,
    OfflineDownloadJob job,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.dialogBg(ctx),
        title: Text(
          'Delete download?',
          style: TextStyle(color: AppTheme.primaryText(ctx)),
        ),
        content: Text(
          '“${job.title}” will be removed from this device. You can download it again later.',
          style: TextStyle(color: AppTheme.secondaryText(ctx)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await manager.deleteDownloaded(job.testId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hPad = Responsive.horizontalPadding(context);

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg(context),
      appBar: AppBar(
        backgroundColor: AppTheme.appBarBg(context),
        foregroundColor: AppTheme.primaryText(context),
        elevation: 0,
        title: Text(
          'Offline downloads',
          style: TextStyle(
            fontFamily: 'Inter',
            fontWeight: FontWeight.w700,
            fontSize: 18,
            color: AppTheme.primaryText(context),
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Consumer<OfflineDownloadManager>(
              builder: (context, manager, _) {
                final jobs = manager.jobs.values.toList()
                  ..sort((a, b) => a.title.compareTo(b.title));
                final downloaded = jobs
                    .where((j) => j.state == OfflineDownloadState.ready)
                    .toList();
                final available = jobs
                    .where((j) => j.state != OfflineDownloadState.ready)
                    .toList();

                return RefreshIndicator(
                  color: const Color(0xFF2563EB),
                  onRefresh: () => manager.syncFromMocks(widget.mocks),
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 32),
                    children: [
                      Text(
                        'Manage mocks saved for offline use. Downloaded tests won’t re-download unless you delete them.',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 13,
                          height: 1.4,
                          color: AppTheme.secondaryText(context),
                        ),
                      ),
                      const SizedBox(height: 20),
                      _sectionHeader(
                        context,
                        'Downloaded',
                        downloaded.length,
                        const Color(0xFF16A34A),
                      ),
                      const SizedBox(height: 10),
                      if (downloaded.isEmpty)
                        _emptyBox(
                          context,
                          'No downloaded tests yet. Start a download below.',
                        )
                      else
                        ...downloaded.map(
                          (job) => OfflineDownloadTile(
                            job: job,
                            isDownloadedSection: true,
                            onDelete: () => _confirmDelete(manager, job),
                          ),
                        ),
                      const SizedBox(height: 22),
                      _sectionHeader(
                        context,
                        'Available for download',
                        available.length,
                        const Color(0xFF2563EB),
                      ),
                      const SizedBox(height: 10),
                      if (available.isEmpty)
                        _emptyBox(
                          context,
                          'All unlockable mocks are already downloaded.',
                        )
                      else
                        ...available.map(
                          (job) => OfflineDownloadTile(
                            job: job,
                            onStart: () => manager.start(job.testId),
                            onPause: () => manager.pause(job.testId),
                            onResume: () => manager.resume(job.testId),
                            onCancel: () => manager.cancel(job.testId),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }

  Widget _sectionHeader(
    BuildContext context,
    String title,
    int count,
    Color accent,
  ) {
    return Row(
      children: [
        Container(
          width: 4,
          height: 18,
          decoration: BoxDecoration(
            color: accent,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(
            fontFamily: 'Inter',
            fontWeight: FontWeight.w700,
            fontSize: 16,
            color: AppTheme.primaryText(context),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            '$count',
            style: TextStyle(
              fontFamily: 'Inter',
              fontWeight: FontWeight.w600,
              fontSize: 12,
              color: accent,
            ),
          ),
        ),
      ],
    );
  }

  Widget _emptyBox(BuildContext context, String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      decoration: BoxDecoration(
        color: AppTheme.surfaceBg(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.borderColor(context)),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'Inter',
          fontSize: 13,
          color: AppTheme.secondaryText(context),
        ),
      ),
    );
  }
}
