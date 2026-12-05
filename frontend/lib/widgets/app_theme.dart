import 'package:flutter/material.dart';

/// Central dark mode helper for the entire Testiva app.
/// Dark surfaces stay dark; text stays light — never reuse light-mode ink colors.
class AppTheme {
  // ── Boolean check ────────────────────────────────────────────────────────
  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  // ── Background colors ────────────────────────────────────────────────────
  static Color scaffoldBg(BuildContext context) =>
      isDark(context) ? const Color(0xFF0B0D12) : const Color(0xFFF8FAFC);

  static Color cardBg(BuildContext context) =>
      isDark(context) ? const Color(0xFF161A22) : Colors.white;

  static Color surfaceBg(BuildContext context) =>
      isDark(context) ? const Color(0xFF1E2430) : const Color(0xFFF8FAFC);

  static Color inputFill(BuildContext context) =>
      isDark(context) ? const Color(0xFF1E2430) : Colors.grey.shade100;

  static Color appBarBg(BuildContext context) =>
      isDark(context) ? const Color(0xFF161A22) : Colors.white;

  static Color drawerBg(BuildContext context) =>
      isDark(context) ? const Color(0xFF0B0D12) : Colors.white;

  static Color dialogBg(BuildContext context) =>
      isDark(context) ? const Color(0xFF161A22) : Colors.white;

  static Color tipBg(BuildContext context) =>
      isDark(context) ? const Color(0xFF1A2740) : const Color(0xFFE3F2FD);

  static Color tileItemBg(BuildContext context) =>
      isDark(context) ? const Color(0xFF1E2430) : Colors.grey.shade50;

  // ── Text colors (high contrast) ───────────────────────────────────────────
  static Color primaryText(BuildContext context) =>
      isDark(context) ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);

  static Color secondaryText(BuildContext context) =>
      isDark(context) ? const Color(0xFFB6C2D2) : const Color(0xFF64748B);

  static Color iconColor(BuildContext context) =>
      isDark(context) ? const Color(0xFFE2E8F0) : Colors.black87;

  // ── Border / divider colors ───────────────────────────────────────────────
  static Color borderColor(BuildContext context) =>
      isDark(context) ? const Color(0xFF2A3140) : const Color(0xFFE2E8F0);

  static Color dividerColor(BuildContext context) =>
      isDark(context) ? const Color(0xFF2A3140) : const Color(0xFFE2E8F0);

  // ── Tag / chip colors ─────────────────────────────────────────────────────
  static Color tagBg(BuildContext context) =>
      isDark(context) ? const Color(0xFF1A2A40) : const Color(0xFFEDF5FF);

  static Color tagText(BuildContext context) =>
      isDark(context) ? const Color(0xFF7DD3FC) : Colors.blue;

  // ── Utility shadows ───────────────────────────────────────────────────────
  static List<BoxShadow> cardShadow(BuildContext context) => isDark(context)
      ? []
      : [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          )
        ];

  static const Color brandBlue = Color(0xFF007BFF);
  static const Color mutedIcon = Color(0xFF94A3B8);
  static const Color chipFill = Color(0xFFF1F5F9);

  static BoxDecoration circleIconDecor(BuildContext context) => BoxDecoration(
        color: isDark(context) ? const Color(0xFF1E2430) : const Color(0xFFF1F5F9),
        shape: BoxShape.circle,
        border: Border.all(color: borderColor(context)),
      );
}
