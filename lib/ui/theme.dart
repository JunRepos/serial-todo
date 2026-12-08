import 'package:flutter/material.dart';

const brand = Color(0xFF2E5B4E);

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: brand,
    brightness: b,
    primary: dark ? const Color(0xFF8CC7B4) : brand,
    surface: dark ? const Color(0xFF151816) : const Color(0xFFFBFBF9),
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Pretendard',
    scaffoldBackgroundColor: scheme.surface,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
  );
  return base.copyWith(
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0.5,
      titleTextStyle: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: scheme.onSurface),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant.withValues(alpha: .5), space: 1),
    bottomSheetTheme: const BottomSheetThemeData(showDragHandle: true),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: scheme.surfaceContainerHighest.withValues(alpha: .5),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    chipTheme: base.chipTheme.copyWith(side: BorderSide.none),
  );
}

/// 상태 배지 색
class Tone {
  static Color warn(BuildContext c) =>
      Theme.of(c).brightness == Brightness.dark ? const Color(0xFFE6B45A) : const Color(0xFF9A6200);
  static Color danger(BuildContext c) => Theme.of(c).colorScheme.error;
  static Color muted(BuildContext c) => Theme.of(c).colorScheme.onSurfaceVariant;
}

/// 일정 색: (저장 이름, 보이는 이름, 밝은 화면용, 어두운 화면용).
/// 앱의 짙은 녹색과 나란히 놓아도 튀지 않도록 채도를 낮춘 색들이다. 첫 번째(기본)는 테마 색을 쓴다.
const eventColors = <(String, String, Color, Color)>[
  ('', '초록', brand, Color(0xFF8CC7B4)),
  ('orange', '주황', Color(0xFFC9703A), Color(0xFFE8A878)),
  ('yellow', '노랑', Color(0xFFA8842C), Color(0xFFDDC27A)),
  ('blue', '파랑', Color(0xFF4A79B8), Color(0xFF8FB3E3)),
  ('purple', '보라', Color(0xFF7A67B0), Color(0xFFB3A4DE)),
  ('pink', '분홍', Color(0xFFB85C7E), Color(0xFFE3A0B8)),
  ('gray', '회색', Color(0xFF6B7570), Color(0xFFA9B3AE)),
];

/// 색 이름으로 지금 테마에 맞는 일정 색을 고른다.
Color eventColor(BuildContext context, String? key) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  for (final c in eventColors) {
    if (c.$1 == (key ?? '')) return c.$1.isEmpty ? Theme.of(context).colorScheme.primary : (dark ? c.$4 : c.$3);
  }
  return Theme.of(context).colorScheme.primary;
}
