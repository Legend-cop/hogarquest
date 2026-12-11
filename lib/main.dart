import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import 'firebase_options.dart';
import 'providers/app_provider.dart';
import 'providers/theme_controller.dart';
import 'screens/integrantes_screen.dart';
import 'screens/navegacion_principal.dart';
import 'screens/nino_gate_screen.dart';
import 'screens/login_screen.dart';
import 'screens/household_setup_screen.dart';
import 'screens/demo_preview_screen.dart';
import 'screens/pin_gate_screen.dart';
import 'screens/splash_screen.dart';
import 'services/biometria_service.dart';
import 'services/celebration_service.dart';
import 'services/haptics_service.dart';
import 'services/mascota_service.dart';
import 'services/push_service.dart';
import 'theme/app_theme.dart';
import 'widgets/duo_widgets.dart';

/// Llave global para poder mostrar diálogos de error sin un BuildContext a mano.
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (const bool.fromEnvironment('HQ_LOCAL_DEMO')) {
    runApp(const DemoPreviewApp());
    return;
  }
  LucideIcons.forceCompileTimeTreeShaking();
  // Captura errores de construcción/layout y los muestra en pantalla.
  FlutterError.onError = (details) {
    _reportarError(details.exceptionAsString(), details.stack);
  };
  // Captura errores asíncronos no manejados.
  ui.PlatformDispatcher.instance.onError = (error, stack) {
    _reportarError(error.toString(), stack);
    return true;
  };
  try {
    await Firebase.initializeApp(
      options: kIsWeb ? DefaultFirebaseOptions.web : null,
    );
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    unawaited(PushService.instance.inicializar());
  } catch (e) {
    // Sin config de Firebase (aún) la app funciona con notificaciones locales.
    debugPrint('[Firebase] init omitido: $e');
  }
  await CelebrationService.instance.cargar();
  await HapticsService.cargar();
  await MascotaService.cargar();
  await BiometriaService.cargar();
  // Precarga las tipografías de la app para evitar el flash con la fuente fallback.
  try {
    GoogleFonts.getFont('Figtree');
    GoogleFonts.getFont('Outfit');
  } catch (_) {
    // Sin conexión: la app arranca igual con la fuente por defecto.
  }
  runApp(const HogarQuestApp());
}

/// Muestra un diálogo con el error para que el usuario pueda leerlo o copiarlo.
void _reportarError(String mensaje, StackTrace? stack) {
  final context = navigatorKey.currentContext;
  if (context == null) return;
  final texto = '$mensaje\n\n${stack ?? ''}';
  showDialog(
    context: context,
    builder: (_) => AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.bug_report, color: Colors.red),
          SizedBox(width: 8),
          Text('Error detectado'),
        ],
      ),
      content: SingleChildScrollView(
        child: SelectableText(texto, style: const TextStyle(fontSize: 12)),
      ),
      actions: [
        TextButton(
          onPressed: () => Clipboard.setData(ClipboardData(text: texto)),
          child: const Text('Copiar'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cerrar'),
        ),
      ],
    ),
  );
}

class HogarQuestApp extends StatelessWidget {
  const HogarQuestApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppProvider()..init()),
        ChangeNotifierProvider(create: (_) => ThemeController()..cargar()),
      ],
      child: const _AppRoot(),
    );
  }
}

class _AppRoot extends StatelessWidget {
  const _AppRoot();

  @override
  Widget build(BuildContext context) {
    final themeController = context.watch<ThemeController>();
    return MaterialApp(
      title: 'HogarQuest',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeController.mode,
      home: const _Root(),
      routes: {'/admin/usuarios': (_) => const IntegrantesScreen()},
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    if (app.huboErrorInicializacion && app.usuarioActual == null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, size: 56, color: Colors.red),
                const SizedBox(height: 12),
                Text(
                  'No se pudo inicializar la base de datos.\n\n${app.error}',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                DuoButton(
                  label: 'Reintentar',
                  fullWidth: false,
                  onPressed: () => app.init(),
                ),
              ],
            ),
          ),
        ),
      );
    }
    if (app.cargando) return const SplashScreen();
    if (app.requiereConfigurarHogar) {
      return const HouseholdSetupScreen();
    }
    final u = app.usuarioActual;
    if (u == null) return const LoginScreen();
    if (u.esAdmin && u.pin.isNotEmpty && !app.adminDesbloqueado) {
      return const PinGateScreen();
    }
    // Niños con desbloqueo biométrico activo: piden huella/rostro antes
    // de entrar (la contraseña es el respaldo vía "Entrar con contraseña").
    if (!u.esAdmin &&
        BiometriaService.activa.value &&
        BiometriaService.disponible.value &&
        !app.ninoDesbloqueado) {
      return const NinoGateScreen();
    }
    return NavegacionPrincipal();
  }
}
