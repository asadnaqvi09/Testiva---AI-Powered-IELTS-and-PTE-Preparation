import 'package:flutter/material.dart';
import 'package:frontend/core/services/offline_download_manager.dart';
import 'package:frontend/widgets/app_theme.dart';

class OfflineDownloadTile extends StatelessWidget {
  final OfflineDownloadJob job;
  final bool isDownloadedSection;
  final VoidCallback? onStart;
  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final VoidCallback? onCancel;
  final VoidCallback? onDelete;

  const OfflineDownloadTile({
    super.key,
    required this.job,
    this.isDownloadedSection = false,
    this.onStart,
    this.onPause,
    this.onResume,
    this.onCancel,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final showProgress = job.state == OfflineDownloadState.downloading ||
        job.state == OfflineDownloadState.paused ||
        job.state == OfflineDownloadState.queued;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: AppTheme.cardBg(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.borderColor(context)),
        boxShadow: AppTheme.cardShadow(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                isDownloadedSection
                    ? Icons.offline_pin_rounded
                    : Icons.download_for_offline_outlined,
                size: 22,
                color: isDownloadedSection
                    ? const Color(0xFF16A34A)
                    : const Color(0xFF2563EB),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      job.title,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: AppTheme.primaryText(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _subtitle(),
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 12,
                        height: 1.35,
                        color: AppTheme.secondaryText(context),
                      ),
                    ),
                  ],
                ),
              ),
              ..._actions(context),
            ],
          ),
          if (showProgress) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: job.progress > 0 ? job.progress.clamp(0.0, 1.0) : null,
                minHeight: 6,
                backgroundColor: AppTheme.surfaceBg(context),
                color: job.state == OfflineDownloadState.paused
                    ? const Color(0xFFF59E0B)
                    : const Color(0xFF2563EB),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _subtitle() {
    if (job.error != null &&
        job.error!.isNotEmpty &&
        job.state == OfflineDownloadState.failed) {
      return job.error!;
    }
    if (job.message.isNotEmpty) return job.message;
    switch (job.state) {
      case OfflineDownloadState.ready:
        return '${job.examType} · Ready offline';
      case OfflineDownloadState.downloading:
        return 'Downloading…';
      case OfflineDownloadState.paused:
        return 'Paused';
      case OfflineDownloadState.queued:
        return 'Queued…';
      case OfflineDownloadState.failed:
        return 'Download failed';
      case OfflineDownloadState.cancelled:
        return 'Cancelled — tap download to retry';
      case OfflineDownloadState.idle:
        return '${job.examType} · Available for download';
    }
  }

  List<Widget> _actions(BuildContext context) {
    if (isDownloadedSection) {
      return [
        IconButton(
          tooltip: 'Delete download',
          onPressed: onDelete,
          icon: Icon(
            Icons.delete_outline_rounded,
            color: AppTheme.secondaryText(context),
          ),
        ),
      ];
    }

    switch (job.state) {
      case OfflineDownloadState.downloading:
        return [
          IconButton(
            tooltip: 'Pause',
            onPressed: onPause,
            icon: const Icon(Icons.pause_circle_outline, color: Color(0xFFF59E0B)),
          ),
          IconButton(
            tooltip: 'Cancel',
            onPressed: onCancel,
            icon: Icon(Icons.cancel_outlined, color: AppTheme.secondaryText(context)),
          ),
        ];
      case OfflineDownloadState.paused:
        return [
          IconButton(
            tooltip: 'Resume',
            onPressed: onResume,
            icon: const Icon(Icons.play_circle_outline, color: Color(0xFF2563EB)),
          ),
          IconButton(
            tooltip: 'Cancel',
            onPressed: onCancel,
            icon: Icon(Icons.cancel_outlined, color: AppTheme.secondaryText(context)),
          ),
        ];
      case OfflineDownloadState.queued:
        return [
          IconButton(
            tooltip: 'Cancel',
            onPressed: onCancel,
            icon: Icon(Icons.cancel_outlined, color: AppTheme.secondaryText(context)),
          ),
        ];
      case OfflineDownloadState.idle:
      case OfflineDownloadState.failed:
      case OfflineDownloadState.cancelled:
        return [
          IconButton(
            tooltip: 'Download',
            onPressed: onStart,
            icon: const Icon(Icons.download_rounded, color: Color(0xFF2563EB)),
          ),
        ];
      case OfflineDownloadState.ready:
        return const [];
    }
  }
}
