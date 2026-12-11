import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Paleta Playful Quest definida en la guía visual de HogarQuest.
class AppColors {
  // Sección Inicio/Tareas/marca.
  static const verde = Color(0xFF22C55E);
  static const verdeOscuro = Color(0xFF10883C);
  static const verdeFondo = Color(0xFFE5F3ED);
  static const verdeProfundo = Color(0xFF004B35);

  // Sección Retos.
  static const coral = Color(0xFFFF637E);
  static const coralOscuro = Color(0xFFC73756);
  static const coralFondo = Color(0xFFFFDFF4);

  // Sección Ranking.
  static const morado = Color(0xFF8B7CF6);
  static const moradoClaro = Color(0xFFF1EEFF);

  // Sección Premios (dorado = acento; pastel = fondo de sección).
  static const amarillo = Color(0xFFFDC700);
  static const amarilloOscuro = Color(0xFF3F2404);
  static const amarilloPastel = Color(0xFFFFF0AC);
  static const amarilloFondo = Color(0xFFFFF0AC);

  // Sección Perfil.
  static const rosa = Color(0xFFFF637E);
  static const rosaFondo = Color(0xFFFFDFF4);

  // Errores y acciones destructivas.
  static const rojo = Color(0xFFE7000B);
  static const rojoOscuro = Color(0xFFB00008);
  static const rojoFondo = Color(0xFFFFE0E2);

  // Auxiliares.
  static const azul = Color(0xFF38BDF8);
  static const azulOscuro = Color(0xFF002E45);
  static const azulFondo = Color(0xFFC5F3FF);
  static const grisOscuro = Color(0xFF13322A);
  static const grisMedio = Color(0xFF49645C);
  static const linea = Color(0xFFD6E6DA);
  static const fondo = Color(0xFFFDFBF4);
  static const superficie = Color(0xFFFFFFFF);
  static const superficieOscura = Color(0xFF1E293B);
  static const fondoOscuro = Color(0xFF0F172A);
  static const oro = amarillo;
  static const plata = Color(0xFFCBD5E1);
  static const bronce = Color(0xFFCD7F32);

  // Variantes profundas de los fondos pastel para modo oscuro: el texto
  // blanco del tema sigue legible y los colores saturados de sección
  // también. Nunca se usan los fondos claros sobre fondo oscuro.
  static const verdeFondoOscuro = Color(0xFF0B3D2E);
  static const coralFondoOscuro = Color(0xFF4C241B);
  static const moradoClaroOscuro = Color(0xFF2E2A56);
  static const amarilloFondoOscuro = Color(0xFF44340F);
  static const rosaFondoOscuro = Color(0xFF4A1F3B);
  static const rojoFondoOscuro = Color(0xFF4C1D24);
  static const azulFondoOscuro = Color(0xFF0B3B52);
}

class HqTypographyTheme extends ThemeExtension<HqTypographyTheme> {
  final bool interfazInfantil;

  const HqTypographyTheme({this.interfazInfantil = false});

  @override
  HqTypographyTheme copyWith({bool? interfazInfantil}) => HqTypographyTheme(
    interfazInfantil: interfazInfantil ?? this.interfazInfantil,
  );

  @override
  HqTypographyTheme lerp(covariant HqTypographyTheme? other, double t) =>
      other == null || t < 0.5 ? this : other;
}

/// ¿El tema activo es oscuro?
bool esOscuro(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

bool esInterfazInfantil(BuildContext context) =>
    Theme.of(context).extension<HqTypographyTheme>()?.interfazInfantil ?? false;

/// Color de texto principal según el tema activo (blanco en oscuro).
Color textoTema(BuildContext context) =>
    esOscuro(context) ? Colors.white : AppColors.grisOscuro;

/// Color de texto secundario/tenue según el tema (blanco 70% en oscuro).
Color textoSuaveTema(BuildContext context) =>
    esOscuro(context) ? Colors.white70 : AppColors.grisMedio;

/// Fondo de superficie (tarjetas blancas) según el tema.
Color superficieTema(BuildContext context) =>
    esOscuro(context) ? AppColors.superficieOscura : Colors.white;

// Fondos pastel de sección resueltos según el tema (variantes profundas
// en oscuro para que el texto blanco siga legible).
Color verdeFondoTema(BuildContext context) =>
    esOscuro(context) ? AppColors.verdeFondoOscuro : AppColors.verdeFondo;

Color coralFondoTema(BuildContext context) =>
    esOscuro(context) ? AppColors.coralFondoOscuro : AppColors.coralFondo;

Color moradoClaroTema(BuildContext context) =>
    esOscuro(context) ? AppColors.moradoClaroOscuro : AppColors.moradoClaro;

Color amarilloFondoTema(BuildContext context) =>
    esOscuro(context) ? AppColors.amarilloFondoOscuro : AppColors.amarilloFondo;

Color rosaFondoTema(BuildContext context) =>
    esOscuro(context) ? AppColors.rosaFondoOscuro : AppColors.rosaFondo;

Color rojoFondoTema(BuildContext context) =>
    esOscuro(context) ? AppColors.rojoFondoOscuro : AppColors.rojoFondo;

Color azulFondoTema(BuildContext context) =>
    esOscuro(context) ? AppColors.azulFondoOscuro : AppColors.azulFondo;

class AppTheme {
  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.verde,
      primary: AppColors.verde,
      secondary: AppColors.azul,
      tertiary: AppColors.amarilloPastel,
      surface: Colors.white,
      error: AppColors.rojo,
    );
    return _base(Brightness.light, scheme);
  }

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.verde,
      brightness: Brightness.dark,
      primary: AppColors.verde,
      secondary: AppColors.azul,
      tertiary: AppColors.amarilloPastel,
      surface: AppColors.superficieOscura,
      error: AppColors.rojo,
    );
    return _base(Brightness.dark, scheme);
  }

  static ThemeData _base(Brightness brightness, ColorScheme scheme) {
    final isDark = brightness == Brightness.dark;
    final texto = isDark ? Colors.white : AppColors.grisOscuro;
    final suave = isDark ? Colors.white70 : AppColors.grisMedio;
    final bordeInput = isDark ? Colors.white24 : const Color(0xFFCBDDD0);
    final baseTextTheme = ThemeData(brightness: brightness).textTheme;
    final figtree = GoogleFonts.figtreeTextTheme(
      baseTextTheme,
    ).apply(bodyColor: texto, displayColor: texto);
    final outfit = GoogleFonts.outfitTextTheme(
      baseTextTheme,
    ).apply(bodyColor: texto, displayColor: texto);
    TextStyle? sinEspaciado(TextStyle? style) =>
        style?.copyWith(letterSpacing: 0);
    final appTextTheme = figtree.copyWith(
      displayLarge: sinEspaciado(outfit.displayLarge),
      displayMedium: sinEspaciado(outfit.displayMedium),
      displaySmall: sinEspaciado(outfit.displaySmall),
      headlineLarge: sinEspaciado(outfit.headlineLarge),
      headlineMedium: sinEspaciado(outfit.headlineMedium),
      headlineSmall: sinEspaciado(outfit.headlineSmall),
      titleLarge: sinEspaciado(outfit.titleLarge),
      titleMedium: sinEspaciado(outfit.titleMedium),
      titleSmall: sinEspaciado(outfit.titleSmall),
      bodyLarge: sinEspaciado(figtree.bodyLarge),
      bodyMedium: sinEspaciado(figtree.bodyMedium),
      bodySmall: sinEspaciado(figtree.bodySmall),
      labelLarge: sinEspaciado(outfit.labelLarge),
      labelMedium: sinEspaciado(outfit.labelMedium),
      labelSmall: sinEspaciado(outfit.labelSmall),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: isDark ? AppColors.fondoOscuro : AppColors.fondo,
      textTheme: appTextTheme,
      appBarTheme: AppBarTheme(
        centerTitle: true,
        backgroundColor: isDark ? AppColors.fondoOscuro : AppColors.fondo,
        foregroundColor: texto,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: GoogleFonts.outfit(
          color: texto,
          fontWeight: FontWeight.w900,
          fontSize: 20,
          letterSpacing: 0,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: isDark ? AppColors.superficieOscura : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: isDark
                ? AppColors.grisMedio.withValues(alpha: 0.3)
                : AppColors.linea,
            width: 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? AppColors.superficieOscura : Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 17,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(color: bordeInput),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: BorderSide(color: bordeInput),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: const BorderSide(color: AppColors.verde, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: const BorderSide(color: AppColors.rojo),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(20),
          borderSide: const BorderSide(color: AppColors.rojo, width: 1.5),
        ),
        labelStyle: TextStyle(
          color: suave,
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
        floatingLabelStyle: TextStyle(
          color: isDark ? AppColors.verde : AppColors.verdeOscuro,
          fontWeight: FontWeight.w800,
        ),
        hintStyle: TextStyle(color: suave, fontWeight: FontWeight.w600),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          backgroundColor: isDark ? AppColors.verdeOscuro : AppColors.verde,
          foregroundColor: Colors.white,
          disabledBackgroundColor: isDark ? Colors.white10 : AppColors.linea,
          disabledForegroundColor: isDark
              ? Colors.white38
              : AppColors.grisMedio,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: GoogleFonts.outfit(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            letterSpacing: 0,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: isDark ? AppColors.verdeOscuro : AppColors.verde,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
          textStyle: GoogleFonts.outfit(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            letterSpacing: 0,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.verde,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: GoogleFonts.outfit(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            letterSpacing: 0,
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: isDark ? AppColors.superficieOscura : Colors.white,
        height: 64,
        indicatorColor: isDark
            ? AppColors.verde.withValues(alpha: 0.22)
            : AppColors.verde.withValues(alpha: 0.14),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontWeight: FontWeight.w900,
            fontFamily: outfit.labelSmall?.fontFamily,
            fontSize: 10,
            letterSpacing: 0,
            color: states.contains(WidgetState.selected)
                ? AppColors.verde
                : (isDark ? Colors.white70 : AppColors.grisMedio),
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? AppColors.verde
                : (isDark ? Colors.white70 : AppColors.grisMedio),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(99),
          side: BorderSide.none,
        ),
        backgroundColor: isDark
            ? AppColors.verde.withValues(alpha: 0.2)
            : AppColors.verdeFondo,
        labelStyle: TextStyle(
          color: isDark ? AppColors.verde : AppColors.verdeOscuro,
          fontFamily: outfit.labelSmall?.fontFamily,
          fontWeight: FontWeight.w900,
          fontSize: 9,
          letterSpacing: 0,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: isDark ? Colors.white24 : AppColors.linea,
        thickness: 1,
        space: 1,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: isDark ? AppColors.verde : AppColors.verdeOscuro,
        unselectedLabelColor: suave,
        labelStyle: GoogleFonts.outfit(
          fontWeight: FontWeight.w800,
          fontSize: 14,
          letterSpacing: 0,
        ),
        unselectedLabelStyle: GoogleFonts.outfit(
          fontWeight: FontWeight.w700,
          fontSize: 14,
          letterSpacing: 0,
        ),
        indicatorColor: AppColors.verde,
        dividerColor: isDark ? Colors.white24 : AppColors.linea,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isDark ? AppColors.superficieOscura : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: GoogleFonts.outfit(
          color: texto,
          fontSize: 20,
          fontWeight: FontWeight.w900,
          letterSpacing: 0,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark
            ? AppColors.superficieOscura
            : AppColors.grisOscuro,
        contentTextStyle: GoogleFonts.figtree(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
        },
      ),
    );
  }
}
