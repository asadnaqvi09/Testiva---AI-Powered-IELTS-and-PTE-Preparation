import 'package:flutter/material.dart';
import 'package:frontend/widgets/app_theme.dart';

enum AppStatusKind { loading, success, planLocked, error }

/// Polished loading / success / plan-locked / error states for the app.
class AppStatusView extends StatefulWidget {
  final AppStatusKind kind;
  final String? title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  const AppStatusView({
    super.key,
    required this.kind,
    this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  });

  const AppStatusView.loading({
    super.key,
    this.title = 'Loading…',
    this.message = 'Please wait a moment',
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  }) : kind = AppStatusKind.loading;

  const AppStatusView.success({
    super.key,
    this.title = 'Success',
    this.message = 'Everything looks good',
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  }) : kind = AppStatusKind.success;

  const AppStatusView.planLocked({
    super.key,
    this.title = 'Not available in this plan',
    this.message =
        'Upgrade your plan to unlock this feature and keep preparing without limits.',
    this.actionLabel = 'View plans',
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  }) : kind = AppStatusKind.planLocked;

  const AppStatusView.error({
    super.key,
    this.title = 'Something went wrong',
    this.message = 'Please try again in a moment.',
    this.actionLabel = 'Retry',
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  }) : kind = AppStatusKind.error;

  @override
  State<AppStatusView> createState() => _AppStatusViewState();
}

class _AppStatusViewState extends State<AppStatusView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 480),
    );
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _scale = Tween<double>(begin: 0.92, end: 1).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutBack),
    );
    _controller.forward();
  }

  @override
  void didUpdateWidget(covariant AppStatusView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.kind != widget.kind) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  IconData get _icon {
    switch (widget.kind) {
      case AppStatusKind.loading:
        return Icons.hourglass_top_rounded;
      case AppStatusKind.success:
        return Icons.check_circle_rounded;
      case AppStatusKind.planLocked:
        return Icons.lock_outline_rounded;
      case AppStatusKind.error:
        return Icons.error_outline_rounded;
    }
  }

  Color _accent(BuildContext context) {
    switch (widget.kind) {
      case AppStatusKind.loading:
        return AppTheme.brandBlue;
      case AppStatusKind.success:
        return const Color(0xFF16A34A);
      case AppStatusKind.planLocked:
        return const Color(0xFFD97706);
      case AppStatusKind.error:
        return const Color(0xFFDC2626);
    }
  }

  String get _defaultTitle {
    switch (widget.kind) {
      case AppStatusKind.loading:
        return 'Loading…';
      case AppStatusKind.success:
        return 'Success';
      case AppStatusKind.planLocked:
        return 'Not available in this plan';
      case AppStatusKind.error:
        return 'Something went wrong';
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = _accent(context);
    final title = widget.title ?? _defaultTitle;

    return FadeTransition(
      opacity: _fade,
      child: ScaleTransition(
        scale: _scale,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final content = Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: widget.kind == AppStatusKind.loading
                        ? Padding(
                            padding: const EdgeInsets.all(16),
                            child: CircularProgressIndicator(
                              strokeWidth: 2.6,
                              color: accent,
                            ),
                          )
                        : Icon(_icon, size: 30, color: accent),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.primaryText(context),
                    ),
                  ),
                  if (widget.message != null &&
                      widget.message!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      widget.message!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 13.5,
                        height: 1.4,
                        color: AppTheme.secondaryText(context),
                      ),
                    ),
                  ],
                  if (widget.onAction != null &&
                      (widget.actionLabel?.isNotEmpty ?? false)) ...[
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: widget.onAction,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          widget.actionLabel!,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (widget.onSecondary != null &&
                      (widget.secondaryLabel?.isNotEmpty ?? false)) ...[
                    const SizedBox(height: 4),
                    TextButton(
                      onPressed: widget.onSecondary,
                      child: Text(
                        widget.secondaryLabel!,
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontWeight: FontWeight.w600,
                          color: AppTheme.secondaryText(context),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );

            // Sheets/full screens: never overflow — scroll if tight.
            if (constraints.maxHeight.isFinite) {
              return Align(
                alignment: Alignment.center,
                child: SingleChildScrollView(child: content),
              );
            }
            return Center(child: content);
          },
        ),
      ),
    );
  }
}
