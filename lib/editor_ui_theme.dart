import 'package:flutter/material.dart';

abstract final class EditorUi {
  static const toolbar = 48.0, icon = 18.0, target = 34.0, menuItem = 38.0;
  static const groupTrigger = 38.0,
      groupGap = 6.0,
      regionGap = 8.0,
      toolbarInset = 8.0;
  // Four file/history actions, three view actions and three collapsed groups.
  static const minimumToolbarWidth = 7 * target +
      3 * groupTrigger +
      2 * groupGap +
      2 * regionGap +
      2 * toolbarInset;
  static const radius = BorderRadius.all(Radius.circular(6));
  static const menuRadius = BorderRadius.all(Radius.circular(8));
  static RoundedRectangleBorder outline(BuildContext c) =>
      RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: Theme.of(c).colorScheme.outlineVariant));
  static ButtonStyle dialogButton(BuildContext context,
      {bool primary = false}) {
    final scheme = Theme.of(context).colorScheme;
    final style = button(context).copyWith(
      minimumSize: const WidgetStatePropertyAll(Size(58, 34)),
      padding:
          const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12)),
    );
    if (!primary) return style;
    return style.copyWith(
      foregroundColor: WidgetStatePropertyAll(scheme.onPrimary),
      backgroundColor: WidgetStateProperty.resolveWith((states) =>
          Color.alphaBlend(
              buttonBackground(scheme.brightness, states).withValues(
                  alpha: states.contains(WidgetState.pressed) ||
                          states.contains(WidgetState.hovered)
                      ? .38
                      : 0),
              scheme.primary)),
      side: WidgetStateProperty.resolveWith((states) => BorderSide(
          color: states.contains(WidgetState.focused)
              ? scheme.onPrimary
              : Colors.transparent,
          width: 2)),
    );
  }

  static Color buttonBackground(Brightness brightness, Set<WidgetState> states,
      {bool selected = false}) {
    final dark = brightness == Brightness.dark;
    if (states.contains(WidgetState.disabled)) return Colors.transparent;
    if (states.contains(WidgetState.pressed)) {
      return Color(dark ? 0xFF585858 : 0xFFB0B0B0);
    }
    if (states.contains(WidgetState.hovered)) {
      return Color(dark ? 0xFF484848 : 0xFFC6C6C6);
    }
    if (selected || states.contains(WidgetState.selected)) {
      return Color(dark ? 0xFF383838 : 0xFFDADADA);
    }
    return Colors.transparent;
  }

  static ButtonStyle button(BuildContext c, {bool selected = false}) {
    final s = Theme.of(c).colorScheme;
    final ink = WidgetStateProperty.resolveWith<Color>((states) =>
        states.contains(WidgetState.disabled)
            ? Theme.of(c).disabledColor
            : s.onSurface);
    return ButtonStyle(
        splashFactory: NoSplash.splashFactory,
        animationDuration: Duration.zero,
        minimumSize: const WidgetStatePropertyAll(Size.square(32)),
        maximumSize: const WidgetStatePropertyAll(Size(double.infinity, 36)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        foregroundColor: ink,
        iconColor: ink,
        iconSize: const WidgetStatePropertyAll(icon),
        shape: const WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: radius)),
        side: WidgetStateProperty.resolveWith((s0) => BorderSide(
            color: s0.contains(WidgetState.focused)
                ? s.primary
                : Colors.transparent)),
        backgroundColor: WidgetStateProperty.resolveWith((states) =>
            buttonBackground(s.brightness, states, selected: selected)),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent));
  }
}

ThemeData editorTheme(
    Brightness brightness, String readingFont, List<String> fallback) {
  final dark = brightness == Brightness.dark;
  final surface = Color(dark ? 0xFF202020 : 0xFFFFFFFF);
  final text = Color(dark ? 0xFFECECEC : 0xFF242424);
  final secondary = Color(dark ? 0xFFB0B0B0 : 0xFF707070);
  final container = Color(dark ? 0xFF292929 : 0xFFF7F7F8);
  final border = Color(dark ? 0xFF414141 : 0xFFE5E5E5);
  final selected = Color(dark ? 0xFF3A3A3A : 0xFFE8E8E8);
  final scheme = ColorScheme.fromSeed(
          seedColor: const Color(0xFF777777), brightness: brightness)
      .copyWith(
    primary: text,
    onPrimary: surface,
    secondary: text,
    onSecondary: surface,
    tertiary: text,
    onTertiary: surface,
    primaryContainer: selected,
    onPrimaryContainer: text,
    secondaryContainer: selected,
    onSecondaryContainer: text,
    tertiaryContainer: selected,
    onTertiaryContainer: text,
    surface: surface,
    onSurface: text,
    onSurfaceVariant: secondary,
    surfaceContainerLowest: surface,
    surfaceContainerLow: container,
    surfaceContainer: container,
    surfaceContainerHigh: container,
    surfaceContainerHighest: selected,
    outline: border,
    outlineVariant: border,
    surfaceTint: Colors.transparent,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: readingFont,
    fontFamilyFallback: fallback,
    scaffoldBackgroundColor: surface,
    dividerColor: border,
    disabledColor: text.withValues(alpha: .38),
    popupMenuTheme: PopupMenuThemeData(
        color: surface,
        elevation: 3,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
            borderRadius: EditorUi.menuRadius, side: BorderSide(color: border)),
        position: PopupMenuPosition.under),
    dialogTheme: DialogThemeData(
      backgroundColor: surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
          borderRadius: EditorUi.menuRadius, side: BorderSide(color: border)),
      titleTextStyle: TextStyle(
          color: text,
          fontSize: 19,
          fontWeight: FontWeight.w600,
          fontFamily: readingFont,
          fontFamilyFallback: fallback),
      contentTextStyle: TextStyle(
          color: text,
          fontSize: 14,
          fontFamily: readingFont,
          fontFamilyFallback: fallback),
      actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
    ),
    tooltipTheme: TooltipThemeData(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        waitDuration: const Duration(milliseconds: 450),
        decoration: BoxDecoration(color: text, borderRadius: EditorUi.radius),
        textStyle: TextStyle(
            color: surface,
            fontSize: 12,
            fontFamily: readingFont,
            fontFamilyFallback: fallback)),
    appBarTheme: AppBarTheme(
      backgroundColor: Color(dark ? 0xFF262626 : 0xFFF5F5F5),
      foregroundColor: text,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: text,
      selectionColor: text.withValues(alpha: 0.18),
      selectionHandleColor: text,
    ),
  );
}
