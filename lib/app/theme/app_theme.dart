import 'package:flutter/material.dart';

/// Tokens do sistema visual Espaceiro.
///
/// Fundo branco quente, texto preto, cinza funcional e laranja reservado à
/// identidade e à seleção. Sem gradientes nem cartões decorativos.
abstract class AppColors {
  static const Color background = Color(0xFFF7F3EC);
  static const Color surface = Color(0xFFFFFDF9);
  static const Color surfaceMuted = Color(0xFFEFE8DE);
  static const Color textPrimary = Color(0xFF14110E);
  static const Color textSecondary = Color(0xFF6B6258);
  static const Color textMuted = Color(0xFF988F84);
  static const Color orange = Color(0xFFF26B21);
  static const Color orangeSoft = Color(0xFFFFE7D8);
  static const Color black = Color(0xFF14110E);
  static const Color border = Color(0xFFE4DCD0);
  static const Color success = Color(0xFF2E7D4F);
  static const Color warning = Color(0xFFB26A00);
  static const Color error = Color(0xFFB3261E);

  // Categorias de consumo; todas com pelo menos 3:1 sobre o fundo.
  static const Color categoryApps = Color(0xFF3F5E8C);
  static const Color categoryVideos = Color(0xFF8A3B5C);
  static const Color categoryPhotos = Color(0xFF2E7D4F);
  static const Color categoryWhatsapp = Color(0xFFC4530F);
  static const Color categoryDocuments = Color(0xFF8C6500);
  static const Color categoryAudio = Color(0xFF6A4C93);
  static const Color categoryOther = Color(0xFF6B6258);

  // Aliases mantidos para ecrãs anteriores.
  static const Color primary = orange;
  static const Color primaryContainer = orangeSoft;
}

abstract class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;
}

final ThemeData livreWarmTheme = ThemeData(
  useMaterial3: true,
  brightness: Brightness.light,
  scaffoldBackgroundColor: AppColors.background,
  canvasColor: AppColors.background,
  cardColor: AppColors.surface,
  dividerColor: AppColors.border,
  colorScheme: const ColorScheme.light(
    primary: AppColors.orange,
    onPrimary: AppColors.textPrimary,
    secondary: AppColors.orange,
    onSecondary: AppColors.textPrimary,
    surface: AppColors.surface,
    onSurface: AppColors.textPrimary,
    error: AppColors.error,
    onError: Colors.white,
    outline: AppColors.border,
    surfaceContainerHighest: AppColors.surfaceMuted,
  ),
  textTheme: const TextTheme(
    displayLarge: TextStyle(
      fontSize: 56,
      fontWeight: FontWeight.w800,
      letterSpacing: -2.4,
      height: 1.02,
      color: AppColors.textPrimary,
    ),
    displayMedium: TextStyle(
      fontSize: 40,
      fontWeight: FontWeight.w800,
      letterSpacing: -1.6,
      height: 1.05,
      color: AppColors.textPrimary,
    ),
    headlineLarge: TextStyle(
      fontSize: 30,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.8,
      color: AppColors.textPrimary,
    ),
    headlineMedium: TextStyle(
      fontSize: 24,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.4,
      color: AppColors.textPrimary,
    ),
    titleLarge: TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.w700,
      color: AppColors.textPrimary,
    ),
    titleMedium: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      color: AppColors.textPrimary,
    ),
    bodyLarge: TextStyle(
      fontSize: 16,
      height: 1.45,
      color: AppColors.textPrimary,
    ),
    bodyMedium: TextStyle(
      fontSize: 14,
      height: 1.45,
      color: AppColors.textSecondary,
    ),
    bodySmall: TextStyle(
      fontSize: 12,
      height: 1.4,
      color: AppColors.textMuted,
    ),
    labelLarge: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: AppColors.textPrimary,
    ),
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: AppColors.background,
    foregroundColor: AppColors.textPrimary,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    centerTitle: false,
    titleTextStyle: TextStyle(
      fontSize: 18,
      fontWeight: FontWeight.w700,
      color: AppColors.textPrimary,
    ),
  ),
  cardTheme: CardThemeData(
    color: AppColors.surface,
    elevation: 0,
    margin: EdgeInsets.zero,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: const BorderSide(color: AppColors.border),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: AppColors.black,
      foregroundColor: AppColors.surface,
      minimumSize: const Size(0, 50),
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
    ),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      foregroundColor: AppColors.textPrimary,
      minimumSize: const Size(0, 48),
      side: const BorderSide(color: AppColors.border),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(foregroundColor: AppColors.textPrimary),
  ),
  chipTheme: const ChipThemeData(
    backgroundColor: AppColors.surface,
    selectedColor: AppColors.orangeSoft,
    side: BorderSide(color: AppColors.border),
    labelStyle: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: AppColors.textPrimary,
    ),
    shape: StadiumBorder(),
  ),
  dividerTheme: const DividerThemeData(
    color: AppColors.border,
    thickness: 1,
    space: 1,
  ),
  bottomSheetTheme: const BottomSheetThemeData(
    backgroundColor: AppColors.surface,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
  ),
  dialogTheme: const DialogThemeData(
    backgroundColor: AppColors.surface,
    surfaceTintColor: Colors.transparent,
  ),
  snackBarTheme: const SnackBarThemeData(
    backgroundColor: AppColors.black,
    contentTextStyle: TextStyle(color: AppColors.surface),
    behavior: SnackBarBehavior.floating,
  ),
  progressIndicatorTheme: const ProgressIndicatorThemeData(
    color: AppColors.orange,
    linearTrackColor: AppColors.surfaceMuted,
  ),
  listTileTheme: const ListTileThemeData(
    iconColor: AppColors.textSecondary,
    textColor: AppColors.textPrimary,
  ),
);

/// Compatibilidade com o código anterior que escolhe o tema por modo.
class AppTheme {
  static ThemeData warm() => livreWarmTheme;
  static ThemeData light() => livreWarmTheme;
  static ThemeData dark() => livreWarmTheme;
}
