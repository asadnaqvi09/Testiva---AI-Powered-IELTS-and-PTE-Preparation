import 'package:flutter/material.dart';

/// Breakpoints and layout helpers for phone / tablet / iPad.
class Responsive {
  Responsive._();

  static const double phoneMax = 600;
  static const double tabletMax = 900;
  static const double contentMaxPhone = 480;
  static const double contentMaxTablet = 720;
  static const double contentMaxWide = 960;

  static Size sizeOf(BuildContext context) => MediaQuery.sizeOf(context);

  static double widthOf(BuildContext context) => sizeOf(context).width;

  static bool isPhone(BuildContext context) => widthOf(context) < phoneMax;

  static bool isTablet(BuildContext context) {
    final w = widthOf(context);
    return w >= phoneMax && w < tabletMax;
  }

  static bool isWide(BuildContext context) => widthOf(context) >= tabletMax;

  /// Short phones / landscape phone.
  static bool isCompactHeight(BuildContext context) =>
      sizeOf(context).height < 700;

  /// System bottom inset (gesture / nav bar), capped for OEM bugs
  /// (e.g. Itel/Transsion reporting huge `viewPadding.bottom`).
  static double safeBottomInset(
    BuildContext context, {
    double max = 34,
  }) {
    final raw = MediaQuery.viewPaddingOf(context).bottom;
    if (raw <= 0) return 0;
    return raw.clamp(0.0, max);
  }

  static double horizontalPadding(BuildContext context) {
    final w = widthOf(context);
    if (w >= tabletMax) return 40;
    if (w >= phoneMax) return 32;
    if (w < 360) return 16;
    return 24;
  }

  static double contentMaxWidth(BuildContext context) {
    if (isWide(context)) return contentMaxWide;
    if (isTablet(context)) return contentMaxTablet;
    return contentMaxPhone;
  }

  static int gridColumns(
    BuildContext context, {
    int phone = 2,
    int tablet = 3,
    int wide = 4,
  }) {
    if (isWide(context)) return wide;
    if (isTablet(context)) return tablet;
    return phone;
  }

  static double scale(BuildContext context, double base, {double max = 1.25}) {
    if (isWide(context)) return (base * 1.15).clamp(base, base * max);
    if (isTablet(context)) return (base * 1.08).clamp(base, base * max);
    if (widthOf(context) < 360) return base * 0.92;
    return base;
  }

  /// Centers [child] and caps width so iPad / landscape layouts stay readable.
  static Widget constrain({
    required BuildContext context,
    required Widget child,
    double? maxWidth,
  }) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxWidth ?? contentMaxWidth(context),
        ),
        child: child,
      ),
    );
  }
}

/// Scrollable page shell with horizontal padding + max content width.
class ResponsivePage extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final double? maxWidth;
  final bool scrollable;
  final ScrollPhysics? physics;

  const ResponsivePage({
    super.key,
    required this.child,
    this.padding,
    this.maxWidth,
    this.scrollable = false,
    this.physics,
  });

  @override
  Widget build(BuildContext context) {
    final hPad = Responsive.horizontalPadding(context);
    final resolvedPadding =
        padding ?? EdgeInsets.symmetric(horizontal: hPad);

    final content = Responsive.constrain(
      context: context,
      maxWidth: maxWidth,
      child: Padding(padding: resolvedPadding, child: child),
    );

    if (!scrollable) return content;

    return SingleChildScrollView(
      physics: physics,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: content,
    );
  }
}
