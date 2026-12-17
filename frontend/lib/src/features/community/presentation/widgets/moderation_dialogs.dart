import 'package:flutter/material.dart';
import '../../../../../widgets/app_theme.dart';

/// Asks an admin for an optional reason before a moderation action.
/// Returns null when cancelled, otherwise the (possibly empty) reason.
Future<String?> showModerationReasonDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String actionLabel,
  bool destructive = true,
  String hint = 'Reason (shown to the author, optional)',
}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppTheme.dialogBg(context),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        title,
        style: TextStyle(color: AppTheme.primaryText(context), fontWeight: FontWeight.w700),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message, style: TextStyle(color: AppTheme.secondaryText(context))),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            maxLines: 3,
            maxLength: 500,
            style: TextStyle(color: AppTheme.primaryText(context)),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(color: AppTheme.secondaryText(context)),
              filled: true,
              fillColor: AppTheme.inputFill(context),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text('Cancel', style: TextStyle(color: AppTheme.secondaryText(context))),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: destructive ? Colors.red : const Color(0xFF007BFF),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          onPressed: () => Navigator.pop(ctx, controller.text.trim()),
          child: Text(actionLabel),
        ),
      ],
    ),
  );
}
