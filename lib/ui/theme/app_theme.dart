import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'motion.dart';

abstract final class AppTheme {
  static List<String> get cjkFontFallback {
    if (Platform.isWindows) {
      return const ['Microsoft YaHei'];
    }
    if (Platform.isIOS || Platform.isMacOS) {
      return const ['PingFang SC', 'Hiragino Sans GB'];
    }
    if (Platform.isLinux) {
      return const [
        'Noto Sans CJK SC',
        'Source Han Sans SC',
        'WenQuanYi Micro Hei',
      ];
    }
    return const ['Noto Sans CJK SC', 'Noto Sans SC'];
  }

  static ThemeMode mode(String preference) => switch (preference) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  static SystemUiOverlayStyle systemBars(Brightness brightness) {
    final icons = brightness == Brightness.dark
        ? Brightness.light
        : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: icons,
      statusBarBrightness: brightness,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: icons,
      systemNavigationBarContrastEnforced: false,
    );
  }

  /// 玻璃按钮：半透明底、细亮边、按下高光，圆角 16。
  static ButtonStyle _glassButton(
    ColorScheme scheme,
    Brightness brightness, {
    Color? foreground,
    double minHeight = 46,
  }) {
    final fill = scheme.onSurface.withValues(
      alpha: brightness == Brightness.dark ? 0.10 : 0.06,
    );
    final edge = scheme.onSurface.withValues(
      alpha: brightness == Brightness.dark ? 0.22 : 0.14,
    );
    return ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(0, minHeight)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 20),
      ),
      elevation: const WidgetStatePropertyAll(0),
      backgroundColor: WidgetStatePropertyAll(fill),
      foregroundColor: WidgetStatePropertyAll(foreground ?? scheme.onSurface),
      overlayColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.pressed)
            ? scheme.onSurface.withValues(alpha: 0.12)
            : null,
      ),
      side: WidgetStatePropertyAll(BorderSide(color: edge, width: 1)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    );
  }

  static ThemeData build(
    Color seed,
    Brightness brightness, {
    required bool television,
    bool pureBlack = false,
  }) {
    final white = seed == Colors.white;
    // 「樱粉二次元」主题：底色带一点粉紫，卡片更圆，整体更软。
    final anime = seed == const Color(0xFFFF5F9E);
    var seeded = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: brightness,
      dynamicSchemeVariant: white || seed == Colors.black
          ? DynamicSchemeVariant.monochrome
          : DynamicSchemeVariant.tonalSpot,
    );
    if (white && brightness == Brightness.light) {
      seeded = seeded.copyWith(surface: Colors.white);
    }
    final scheme = pureBlack && brightness == Brightness.dark
        ? seeded.copyWith(
            surface: Colors.black,
            surfaceDim: Colors.black,
            surfaceContainerLowest: Colors.black,
            surfaceContainerLow: const Color(0xFF0B0B0B),
            surfaceContainer: const Color(0xFF121212),
            surfaceContainerHigh: const Color(0xFF1A1A1A),
            surfaceContainerHighest: const Color(0xFF242424),
          )
        : seeded;
    final theme = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamilyFallback: cjkFontFallback,
      scaffoldBackgroundColor: anime
          ? (brightness == Brightness.dark
                ? const Color(0xFF140E1A)
                : const Color(0xFFFFF4F9))
          : scheme.surface,
      pageTransitionsTheme: pageTransitions(television: television),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        scrolledUnderElevation: 0,
        centerTitle: false,
        systemOverlayStyle: systemBars(brightness),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.6),
        space: 1,
        thickness: 1,
      ),
      // 统一一套「圆角 + 无边框 + 低对比底色」的组件语言，
      // 让页面不再是一块块 Material 默认样式的拼贴。
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: scheme.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
      ),
      // 液态玻璃一档：半透明底 + 细亮边 + 按压高光，全部按钮共用。
      filledButtonTheme: FilledButtonThemeData(
        style: _glassButton(scheme, brightness, foreground: scheme.primary),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: _glassButton(scheme, brightness),
      ),
      textButtonTheme: TextButtonThemeData(
        style: _glassButton(scheme, brightness, minHeight: 40),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStatePropertyAll(
            scheme.onSurface.withValues(alpha: brightness == Brightness.dark ? 0.10 : 0.06),
          ),
          foregroundColor: WidgetStatePropertyAll(scheme.onSurface),
          overlayColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.pressed)
                ? scheme.onSurface.withValues(alpha: 0.10)
                : null,
          ),
          shape: const WidgetStatePropertyAll(CircleBorder()),
          elevation: const WidgetStatePropertyAll(0),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHigh.withValues(alpha: 0.55),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        selectedColor: scheme.primary.withValues(alpha: 0.18),
        side: BorderSide.none,
        shape: const StadiumBorder(),
        labelStyle: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
        secondaryLabelStyle: TextStyle(fontSize: 13, color: scheme.onSurface),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        minVerticalPadding: 10,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
      ),
    );
    final titled = theme.copyWith(
      appBarTheme: theme.appBarTheme.copyWith(
        titleTextStyle: theme.textTheme.titleLarge?.copyWith(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return theme.textTheme.labelMedium?.copyWith(
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
          );
        }),
      ),
    );
    return television ? _television(titled) : titled;
  }

  static ThemeData _television(ThemeData theme) {
    final colors = theme.colorScheme;
    final button = ButtonStyle(
      overlayColor: WidgetStateProperty.resolveWith<Color?>(
        (states) => states.contains(WidgetState.focused)
            ? colors.onSurface.withValues(alpha: 0.12)
            : null,
      ),
      minimumSize: const WidgetStatePropertyAll(Size(52, 48)),
    );
    return theme.copyWith(
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      focusColor: colors.primary.withValues(alpha: 0.16),
      iconButtonTheme: IconButtonThemeData(style: button),
      filledButtonTheme: FilledButtonThemeData(style: button),
      outlinedButtonTheme: OutlinedButtonThemeData(style: button),
      textButtonTheme: TextButtonThemeData(style: button),
    );
  }
}
