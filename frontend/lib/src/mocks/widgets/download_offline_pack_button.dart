import 'package:flutter/material.dart';
import 'package:frontend/widgets/app_theme.dart';

/// Summary entry that opens the Offline Downloads screen.
class DownloadOfflinePackButton extends StatelessWidget {
  final bool isOnline;
  final int cachedCount;
  final int totalCount;
  final bool hasActiveDownload;
  final VoidCallback? onPressed;

  const DownloadOfflinePackButton({
    super.key,
    required this.isOnline,
    required this.cachedCount,
    required this.totalCount,
    this.hasActiveDownload = false,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final ready = totalCount > 0 && cachedCount >= totalCount;
    final available = (totalCount - cachedCount).clamp(0, totalCount);

    String subtitle;
    if (!isOnline) {
      subtitle = ready
          ? '$cachedCount test(s) ready offline'
          : cachedCount > 0
              ? '$cachedCount ready · $available need Wi‑Fi to download'
              : 'Connect once to download mocks for offline use';
    } else if (hasActiveDownload) {
      subtitle = '$cachedCount ready · download in progress — tap to manage';
    } else if (ready) {
      subtitle = '$cachedCount test(s) ready offline — tap to manage';
    } else if (cachedCount > 0) {
      subtitle = '$cachedCount ready · $available available to download';
    } else {
      subtitle = 'Download mocks to take tests without internet';
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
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
          child: Row(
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Offline downloads',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: AppTheme.primaryText(context),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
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
              if (hasActiveDownload)
                const Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              Icon(
                Icons.chevron_right,
                color: AppTheme.secondaryText(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
