import 'package:flutter/material.dart';
import 'package:frontend/widgets/app_theme.dart';

/// Compact CTA + optional progress for Plan 1 offline pack download.
class DownloadOfflinePackButton extends StatelessWidget {
  final bool isDownloading;
  final bool isOnline;
  final int cachedCount;
  final int totalCount;
  final double? progress;
  final String? progressLabel;
  final VoidCallback? onPressed;

  const DownloadOfflinePackButton({
    super.key,
    required this.isDownloading,
    required this.isOnline,
    required this.cachedCount,
    required this.totalCount,
    this.progress,
    this.progressLabel,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final ready = totalCount > 0 && cachedCount >= totalCount;
    final partial = cachedCount > 0 && cachedCount < totalCount;

    String subtitle;
    if (!isOnline && !isDownloading) {
      subtitle = ready
          ? '$cachedCount test(s) ready offline'
          : partial
              ? '$cachedCount of $totalCount cached — connect to finish download'
              : 'Connect once to download mocks for offline use';
    } else if (isDownloading) {
      subtitle = progressLabel ?? 'Downloading offline pack…';
    } else if (ready) {
      subtitle = '$cachedCount test(s) ready — tap to refresh pack';
    } else if (partial) {
      subtitle = '$cachedCount of $totalCount cached — tap to finish';
    } else {
      subtitle = 'Save list, questions & listening audio for rural / offline use';
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: (isDownloading || onPressed == null) ? null : onPressed,
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: AppTheme.cardBg(context),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: ready
                  ? const Color(0xFF86EFAC)
                  : const Color(0xFFBFDBFE),
            ),
            boxShadow: AppTheme.cardShadow(context),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    ready
                        ? Icons.offline_pin_rounded
                        : Icons.download_for_offline_outlined,
                    size: 22,
                    color: ready
                        ? const Color(0xFF16A34A)
                        : const Color(0xFF2563EB),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      ready ? 'Offline pack ready' : 'Download for offline',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: AppTheme.primaryText(context),
                      ),
                    ),
                  ),
                  if (isDownloading)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    Icon(
                      Icons.chevron_right,
                      color: AppTheme.secondaryText(context),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 12,
                  height: 1.35,
                  color: AppTheme.secondaryText(context),
                ),
              ),
              if (isDownloading) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: (progress != null && progress! > 0)
                        ? progress!.clamp(0.0, 1.0)
                        : null,
                    minHeight: 6,
                    backgroundColor: const Color(0xFFE2E8F0),
                    color: const Color(0xFF2563EB),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
