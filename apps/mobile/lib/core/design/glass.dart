import 'dart:ui';

import 'package:flutter/material.dart';

import 'beyondrep_theme.dart';

/// Frosted surface: blur, copper-tinted fill and a thin border. Blur is
/// skipped (solid tinted fill, same border) with reduce motion, high contrast
/// or when [blurEnabled] is false, so low-end devices can opt out in one place.
/// Never put it over a scrolling list.
class NsGlass extends StatelessWidget {
  const NsGlass({
    required this.child,
    this.radius = 20,
    this.padding = EdgeInsets.zero,
    this.borderRadius,
    this.color,
    this.borderColor,
    this.blur = true,
    super.key,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;

  /// Overrides [radius], for example a sheet with rounded top corners only.
  final BorderRadius? borderRadius;

  /// Overrides the theme tint / border (the tab bar keeps its tested palette).
  final Color? color;
  final Color? borderColor;

  /// False for a glass card with nothing scrolling behind it: no blur layer,
  /// and the tint is laid over the opaque surface.
  final bool blur;

  /// shortcut: one global switch, make it per-platform if device checks need it.
  static bool blurEnabled = true;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final contrast = MediaQuery.highContrastOf(context);
    // Reduce motion is the closest Flutter exposes to "reduce transparency".
    final blurred =
        blur &&
        blurEnabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        !contrast;
    final tint = color ?? theme.glassTintColor;
    final shape = borderRadius ?? BorderRadius.circular(radius);
    final surface = Container(
      padding: padding,
      decoration: BoxDecoration(
        // Solid fallback is opaque so text contrast does not depend on blur.
        color: blurred
            ? tint
            : Color.alphaBlend(tint, theme.colorScheme.surface),
        borderRadius: shape,
        border: Border.all(
          color: contrast
              ? theme.colorScheme.onSurface
              : borderColor ?? theme.glassBorderColor,
        ),
      ),
      child: child,
    );
    return ClipRRect(
      borderRadius: shape,
      child: blurred
          ? BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: surface,
            )
          : surface,
    );
  }
}
