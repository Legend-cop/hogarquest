import 'package:flutter/material.dart';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../providers/app_provider.dart';
import '../services/biometria_service.dart';
import '../services/firebase_auth_service.dart';
import '../services/google_auth_service.dart';
import '../theme/app_theme.dart';
import '../widgets/duo_widgets.dart';
import '../widgets/hq_design.dart';
import '../widgets/hq_logo.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _usuario = TextEditingController();
  final _email = TextEditingController();
  final _nombreRegistro = TextEditingController();
  final _password = TextEditingController();
  final _familyCode = TextEditingController();
  bool _ocultar = true;
  bool _enviando = false;
  bool _modoRegistro = false;
  bool _modoAccesoLocal = false;
  String? _rolRegistro;

  bool get _usaAccesoLocal =>
      _modoAccesoLocal || !GoogleAuthService.isSupported;

  @override
  void dispose() {
    _usuario.dispose();
    _email.dispose();
    _nombreRegistro.dispose();
    _password.dispose();
    _familyCode.dispose();
    super.dispose();
  }

  Future<void> _ingresar() async {
    if (_enviando) return;
    if (_usuario.text.trim().isEmpty || _password.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Escribe usuario y contraseña.')),
      );
      return;
    }
    setState(() => _enviando = true);
    final app = context.read<AppProvider>();
    try {
      final ok = await app.login(
        _usuario.text.trim(),
        _password.text,
        familyCode: _familyCode.text.trim(),
      );
      if (mounted && !ok) {
        setState(() => _enviando = false);
      }
      // Recordatorio biométrico tras el primer login de un niño.
      if (mounted && ok) {
        final u = app.usuarioActual;
        if (u != null && !u.esAdmin) {
          final sin = await BiometriaService.sinPreferencia(u.id!);
          if (sin && BiometriaService.disponible.value && mounted) {
            final activar = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('¿Usar tu huella?'),
                content: const Text(
                  'Puedes entrar la próxima vez con tu huella o rostro, '
                  'sin escribir la contraseña. Siempre podrás usar la '
                  'contraseña como respaldo.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('No, gracias'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Sí, activar'),
                  ),
                ],
              ),
            );
            if (activar == true) {
              await BiometriaService.setActivaPara(u.id!, true);
              // Evita que el gate se muestre en esta misma sesión.
              if (mounted) context.read<AppProvider>().desbloquearNino();
            } else if (activar == false) {
              // Se marca como respondido para no volver a preguntar.
              await BiometriaService.setActivaPara(u.id!, false);
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Error al iniciar sesión: $e');
      if (mounted) {
        setState(() => _enviando = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error al iniciar sesión: $e')));
      }
    }
  }

  Future<void> _submitForm() async {
    if (_modoRegistro) {
      await _crearCuenta();
    } else if (_usaAccesoLocal) {
      await _ingresar();
    } else {
      await _entrarConEmail();
    }
  }

  Future<void> _entrarConEmail() async {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      _mostrarMensaje('Escribe tu correo y contraseña.');
      return;
    }
    setState(() => _enviando = true);
    try {
      final token = await FirebaseAuthService.signIn(
        email: _email.text,
        password: _password.text,
      );
      if (token == null || !mounted) {
        _mostrarMensaje('Firebase no devolvió una sesión válida.');
        return;
      }
      final result = await context.read<AppProvider>().loginWithFirebaseToken(
        token,
      );
      if (result?['ok'] != true && mounted) {
        _mostrarMensaje(
          result?['error'] as String? ??
              'No se pudo iniciar sesión con esta cuenta.',
        );
      }
    } on FirebaseAuthException catch (error) {
      if (mounted) _mostrarMensaje(FirebaseAuthService.errorMessage(error));
    } catch (error) {
      if (mounted) _mostrarMensaje('No se pudo iniciar sesión: $error');
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _restablecerContrasena() async {
    if (_email.text.trim().isEmpty) {
      _mostrarMensaje('Escribe tu correo para enviarte el enlace.');
      return;
    }
    try {
      await FirebaseAuthService.sendPasswordReset(_email.text);
      if (mounted) {
        _mostrarMensaje(
          'Te enviamos un enlace para restablecer tu contraseña.',
        );
      }
    } on FirebaseAuthException catch (error) {
      if (mounted) _mostrarMensaje(FirebaseAuthService.errorMessage(error));
    }
  }

  void _mostrarMensaje(String mensaje) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(mensaje)));
  }

  Future<GoogleAuthResult?> _googleAuth() async {
    try {
      return await GoogleAuthService.authenticate();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo iniciar con Google: $error')),
        );
      }
      return null;
    }
  }

  Future<void> _entrarConGoogle() async {
    if (_enviando) return;
    if (_modoRegistro &&
        (_rolRegistro == null || _nombreRegistro.text.trim().length < 2)) {
      _mostrarMensaje('Escribe tu nombre y selecciona tu rol.');
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _enviando = true);
    try {
      final googleAuth = await _googleAuth();
      if (googleAuth?.idToken == null || !mounted) return;
      if (!_modoRegistro && googleAuth!.isNewUser) {
        await GoogleAuthService.signOut();
        if (mounted) {
          _mostrarMensaje(
            'Primero crea tu cuenta: selecciona “Crear cuenta” y regístrate con Google.',
          );
        }
        return;
      }
      final app = context.read<AppProvider>();
      final result = _modoRegistro
          ? await app.registerAccountWithFirebase(
              idToken: googleAuth!.idToken!,
              userName: _nombreRegistro.text.trim(),
              role: _rolRegistro!,
            )
          : await app.loginWithFirebaseToken(googleAuth!.idToken!);
      if (result?['ok'] != true && mounted) {
        final error = result?['error'] as String?;
        final cuentaNoRegistrada =
            result?['status'] == 404 ||
            error?.contains('no está vinculada') == true;
        if (!_modoRegistro) await GoogleAuthService.signOut();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              cuentaNoRegistrada
                  ? 'Esta cuenta aún no está registrada. Selecciona “Crear cuenta” para registrarte primero con Google.'
                  : error ?? 'No se pudo completar el acceso con Google.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _vincularGoogle() async {
    if (_enviando) return;
    if (_usuario.text.trim().isEmpty || _password.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Primero escribe tu usuario y contraseña actuales.'),
        ),
      );
      return;
    }
    setState(() => _enviando = true);
    final app = context.read<AppProvider>();
    try {
      final googleAuth = await _googleAuth();
      if (googleAuth?.idToken == null) return;
      final loginOk = await app.login(
        _usuario.text.trim(),
        _password.text,
        familyCode: _familyCode.text.trim(),
      );
      if (!loginOk) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(app.error ?? 'No se pudo validar la cuenta.'),
            ),
          );
        }
        return;
      }
      final result = await app.linkGoogleToCurrentAccount(googleAuth!.idToken!);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result?['ok'] == true
                  ? 'Cuenta de Google vinculada.'
                  : result?['error'] as String? ??
                        'No se pudo vincular la cuenta.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _crearCuenta() async {
    if (_nombreRegistro.text.trim().length < 2) {
      _mostrarMensaje('Escribe un nombre de usuario válido.');
      return;
    }
    if (_rolRegistro == null) {
      _mostrarMensaje('Selecciona el rol de esta cuenta.');
      return;
    }
    if (_email.text.trim().isEmpty || _password.text.length < 6) {
      _mostrarMensaje(
        'Escribe un correo y una contraseña de al menos 6 caracteres.',
      );
      return;
    }
    setState(() => _enviando = true);
    try {
      final token = await FirebaseAuthService.createAccount(
        email: _email.text,
        password: _password.text,
      );
      if (token == null || !mounted) return;
      final result = await context
          .read<AppProvider>()
          .registerAccountWithFirebase(
            idToken: token,
            userName: _nombreRegistro.text.trim(),
            role: _rolRegistro!,
          );
      if (result?['ok'] != true && mounted) {
        _mostrarMensaje(
          result?['error'] as String? ?? 'No se pudo crear la cuenta.',
        );
      }
    } on FirebaseAuthException catch (error) {
      if (mounted) {
        _mostrarMensaje(FirebaseAuthService.errorMessage(error));
      }
    } catch (error) {
      if (mounted) {
        _mostrarMensaje('No se pudo crear la cuenta: $error');
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  void _cambiarModo({required bool registro, bool accesoLocal = false}) {
    setState(() {
      _modoRegistro = registro;
      _modoAccesoLocal = accesoLocal;
    });
  }

  Future<void> _unirse() async {
    final invitation = TextEditingController();
    final name = TextEditingController();
    final pin = TextEditingController();
    final inputs = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) {
        final isDark = Theme.of(dialogContext).brightness == Brightness.dark;
        return AlertDialog(
          scrollable: true,
          backgroundColor: isDark
              ? AppColors.superficieOscura
              : AppColors.superficie,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
          title: _tituloDialogo(
            dialogContext,
            icon: Icons.group_add_rounded,
            color: AppColors.azul,
            background: isDark
                ? AppColors.azulFondoOscuro
                : AppColors.azulFondo,
            title: 'Cuenta de hijo/a',
            subtitle: 'Usa una invitación compartida por tu familia.',
          ),
          contentPadding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _campoAcceso(
                  dialogContext,
                  controller: invitation,
                  hint: 'Código de invitación',
                  icon: Icons.confirmation_number_outlined,
                  iconColor: AppColors.azulOscuro,
                  iconBackground: isDark
                      ? AppColors.azulFondoOscuro
                      : AppColors.azulFondo,
                  textCapitalization: TextCapitalization.characters,
                ),
                const SizedBox(height: 14),
                _campoAcceso(
                  dialogContext,
                  controller: name,
                  hint: 'Nombre de usuario',
                  icon: Icons.badge_outlined,
                  iconColor: AppColors.verdeOscuro,
                  iconBackground: isDark
                      ? AppColors.verdeFondoOscuro
                      : AppColors.verdeFondo,
                  textCapitalization: TextCapitalization.words,
                ),
                const SizedBox(height: 14),
                _campoAcceso(
                  dialogContext,
                  controller: pin,
                  hint: 'PIN (solo para acceso sin Google)',
                  icon: Icons.pin_outlined,
                  iconColor: AppColors.amarilloOscuro,
                  iconBackground: isDark
                      ? AppColors.amarilloFondoOscuro
                      : AppColors.amarilloFondo,
                  obscureText: true,
                ),
              ],
            ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          actions: [
            DialogActions(
              primary: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (GoogleAuthService.isSupported) ...[
                    DuoButton(
                      label: 'Unirme con Google',
                      icon: Icons.login_rounded,
                      onPressed: () => Navigator.pop(dialogContext, {
                        'invitation': invitation.text.trim(),
                        'name': name.text.trim(),
                        'google': 'true',
                      }),
                    ),
                    const SizedBox(height: 10),
                  ],
                  OutlinedButton.icon(
                    onPressed: () => Navigator.pop(dialogContext, {
                      'invitation': invitation.text.trim(),
                      'name': name.text.trim(),
                      'pin': pin.text,
                      'google': 'false',
                    }),
                    icon: const Icon(Icons.pin_rounded),
                    label: const Text('Unirme con PIN'),
                  ),
                ],
              ),
              onCancel: () => Navigator.pop(dialogContext),
            ),
          ],
        );
      },
    );
    invitation.dispose();
    name.dispose();
    pin.dispose();
    if (inputs == null || !mounted) return;
    setState(() => _enviando = true);
    try {
      final useGoogle = inputs['google'] == 'true';
      final googleAuth = useGoogle ? await _googleAuth() : null;
      if ((useGoogle && googleAuth?.idToken == null) || !mounted) return;
      final result = await context.read<AppProvider>().joinFamily(
        invitationCode: inputs['invitation'] ?? '',
        userName: inputs['name'] ?? '',
        pin: useGoogle ? null : inputs['pin'],
        idToken: googleAuth?.idToken,
      );
      if (result?['ok'] == true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Solicitud enviada. Espera la aprobación del adulto.',
            ),
          ),
        );
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result?['error'] as String? ??
                  'No se pudo completar la solicitud.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Widget _tituloDialogo(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required Color background,
    required String title,
    required String subtitle,
  }) {
    return Row(
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(16),
          ),
          alignment: Alignment.center,
          child: Icon(icon, color: color, size: 25),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.4,
                  height: 1.05,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                maxLines: 2,
                style: TextStyle(
                  color: textoSuaveTema(context),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _comprobarAprobacion() async {
    final app = context.read<AppProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final aprobado = await app.refreshPendingApproval();
    if (!aprobado && mounted) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Todavía está pendiente.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Theme(
      data: theme.copyWith(
        textTheme: GoogleFonts.figtreeTextTheme(theme.textTheme),
        primaryTextTheme: GoogleFonts.figtreeTextTheme(theme.primaryTextTheme),
      ),
      child: Scaffold(
        backgroundColor: isDark
            ? AppColors.fondoOscuro
            : const Color(0xFFFFFCF6),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(26, 22, 26, 28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Text(
                          'HogarQuest',
                          style: TextStyle(
                            color: textoTema(context),
                            fontSize: 23,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Center(
                      child: Container(
                        width: 132,
                        height: 132,
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppColors.verdeFondoOscuro
                              : AppColors.verdeFondo,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.verde.withValues(alpha: 0.18),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.verde.withValues(alpha: 0.12),
                              blurRadius: 22,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        alignment: Alignment.center,
                        child: const HqLogo(size: 94),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'TU AVENTURA FAMILIAR',
                      style: TextStyle(
                        color: AppColors.verde,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.7,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _modoRegistro ? 'Crea tu cuenta' : '¡Qué bueno verte!',
                      style: GoogleFonts.outfit(
                        color: isDark ? Colors.white : const Color(0xFF17352D),
                        fontSize: 30,
                        height: 1.12,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.7,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _modoRegistro
                          ? 'Un hogar en equipo empieza aquí.'
                          : 'Entra y sigamos sumando momentos juntos.',
                      style: TextStyle(
                        color: textoSuaveTema(context),
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 26),
                    if (_modoRegistro) ...[
                      _campoEtiqueta(context, 'Tu nombre'),
                      const SizedBox(height: 8),
                      _campoAcceso(
                        context,
                        controller: _nombreRegistro,
                        hint: '¿Cómo te llamas?',
                        icon: Icons.badge_outlined,
                        iconColor: AppColors.verdeOscuro,
                        iconBackground: isDark
                            ? AppColors.verdeFondoOscuro
                            : AppColors.verdeFondo,
                        textCapitalization: TextCapitalization.words,
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        initialValue: _rolRegistro,
                        decoration: const InputDecoration(
                          labelText: 'Rol de la cuenta',
                          prefixIcon: Icon(Icons.family_restroom_rounded),
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'admin',
                            child: Text('Padre / Madre'),
                          ),
                          DropdownMenuItem(
                            value: 'integrante',
                            child: Text('Hijo / Integrante'),
                          ),
                        ],
                        onChanged: (role) => setState(() {
                          _rolRegistro = role;
                        }),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_usaAccesoLocal) ...[
                      _campoEtiqueta(context, 'Usuario'),
                      const SizedBox(height: 8),
                      _campoAcceso(
                        context,
                        controller: _usuario,
                        hint: 'Tu nombre de usuario',
                        icon: Icons.badge_outlined,
                        iconColor: AppColors.verdeOscuro,
                        iconBackground: isDark
                            ? AppColors.verdeFondoOscuro
                            : AppColors.verdeFondo,
                        textCapitalization: TextCapitalization.words,
                      ),
                      const SizedBox(height: 14),
                      _campoEtiqueta(context, 'Código de familia (opcional)'),
                      const SizedBox(height: 8),
                      _campoAcceso(
                        context,
                        controller: _familyCode,
                        hint: 'Código de 6 caracteres',
                        icon: Icons.home_work_outlined,
                        iconColor: AppColors.azulOscuro,
                        iconBackground: isDark
                            ? AppColors.azulFondoOscuro
                            : AppColors.azulFondo,
                        textCapitalization: TextCapitalization.characters,
                      ),
                    ] else ...[
                      _campoEtiqueta(context, 'Correo electrónico'),
                      const SizedBox(height: 8),
                      _campoAcceso(
                        context,
                        controller: _email,
                        hint: 'tu@correo.com',
                        icon: Icons.mail_outline_rounded,
                        iconColor: AppColors.azulOscuro,
                        iconBackground: isDark
                            ? AppColors.azulFondoOscuro
                            : AppColors.azulFondo,
                        textCapitalization: TextCapitalization.none,
                      ),
                    ],
                    const SizedBox(height: 14),
                    _campoEtiqueta(
                      context,
                      _usaAccesoLocal ? 'Contraseña o PIN' : 'Contraseña',
                    ),
                    const SizedBox(height: 8),
                    _campoAcceso(
                      context,
                      controller: _password,
                      hint: _usaAccesoLocal
                          ? 'Escribe tu contraseña o PIN'
                          : _modoRegistro
                          ? 'Mínimo 6 caracteres'
                          : 'Escribe tu contraseña',
                      icon: Icons.key_rounded,
                      iconColor: AppColors.amarilloOscuro,
                      iconBackground: isDark
                          ? AppColors.amarilloFondoOscuro
                          : AppColors.amarilloFondo,
                      obscureText: _ocultar,
                      onSubmitted: (_) => _submitForm(),
                      suffix: IconButton(
                        tooltip: _ocultar
                            ? 'Mostrar contraseña'
                            : 'Ocultar contraseña',
                        icon: Icon(
                          _ocultar
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          color: textoSuaveTema(context),
                        ),
                        onPressed: () => setState(() => _ocultar = !_ocultar),
                      ),
                    ),
                    if (!_modoRegistro)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: _usaAccesoLocal
                              ? () => _mostrarMensaje(
                                  'Si eres administrador, restablécela desde "Gestionar integrantes".',
                                )
                              : _restablecerContrasena,
                          style: TextButton.styleFrom(
                            foregroundColor: textoSuaveTema(context),
                            padding: const EdgeInsets.symmetric(vertical: 8),
                          ),
                          child: const Text('¿Olvidaste tu contraseña?'),
                        ),
                      ),
                    if (_modoRegistro) const SizedBox(height: 14),
                    if (_usaAccesoLocal &&
                        !_modoRegistro &&
                        app.error != null) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.rojo.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppColors.rojo.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.error_outline,
                              color: AppColors.rojo,
                              size: 22,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                app.error!,
                                style: const TextStyle(
                                  color: AppColors.rojo,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    DuoButton(
                      label: _enviando
                          ? 'Un momento…'
                          : _modoRegistro
                          ? 'Crear cuenta'
                          : 'Entrar',
                      icon: _enviando ? null : Icons.arrow_forward_rounded,
                      loading: _enviando,
                      onPressed: _enviando ? null : _submitForm,
                    ),
                    if (GoogleAuthService.isSupported) ...[
                      const SizedBox(height: 14),
                      OutlinedButton(
                        onPressed: _enviando ? null : _entrarConGoogle,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(54),
                          foregroundColor: textoTema(context),
                          side: BorderSide(
                            color: isDark
                                ? Colors.white24
                                : AppColors.verde.withValues(alpha: 0.3),
                            width: 1.2,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                          backgroundColor: isDark
                              ? AppColors.superficieOscura
                              : Colors.white,
                          textStyle: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 30,
                              height: 30,
                              decoration: BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: const Color(0xFFE5E7EB),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: const CustomPaint(
                                size: Size(20, 20),
                                painter: _GoogleLogoPainter(),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              _modoRegistro
                                  ? 'Crear cuenta con Google'
                                  : 'Iniciar sesión con Google',
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    if (GoogleAuthService.isSupported) ...[
                      if (_modoRegistro) ...[
                        TextButton(
                          onPressed: _enviando
                              ? null
                              : () => _cambiarModo(registro: false),
                          child: const Text('¿Ya tienes cuenta? Inicia sesión'),
                        ),
                      ] else ...[
                        TextButton(
                          onPressed: _enviando
                              ? null
                              : () => _cambiarModo(registro: true),
                          child: const Text(
                            '¿Aún no tienes cuenta? Regístrate',
                          ),
                        ),
                        if (!_modoAccesoLocal)
                          TextButton(
                            onPressed: _enviando
                                ? null
                                : () => _cambiarModo(
                                    registro: false,
                                    accesoLocal: true,
                                  ),
                            child: const Text('Entrar con usuario familiar'),
                          ),
                      ],
                      if (_modoAccesoLocal) const SizedBox(height: 10),
                      if (_modoAccesoLocal)
                        OutlinedButton(
                          onPressed: _enviando ? null : _vincularGoogle,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(58),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            foregroundColor: isDark
                                ? Colors.white
                                : const Color(0xFF1A73E8),
                            side: BorderSide(
                              color: isDark
                                  ? const Color(
                                      0xFF4285F4,
                                    ).withValues(alpha: 0.7)
                                  : const Color(
                                      0xFF4285F4,
                                    ).withValues(alpha: 0.4),
                              width: 1.2,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                            backgroundColor: isDark
                                ? AppColors.azulFondoOscuro
                                : const Color(0xFFEAF2FF),
                            textStyle: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: const Color(0xFFD8E5FA),
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: const Icon(
                                  Icons.link_rounded,
                                  size: 18,
                                  color: Color(0xFF4285F4),
                                ),
                              ),
                              const SizedBox(width: 10),
                              const Flexible(
                                child: Text(
                                  'Vincular Google a una cuenta existente',
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ] else ...[
                      DuoButton(
                        label: 'Unirme con invitación y PIN',
                        icon: Icons.group_add_rounded,
                        onPressed: _enviando ? null : _unirse,
                      ),
                    ],
                    if (app.aprobacionPendiente) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: amarilloFondoTema(context),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Tu solicitud espera aprobación del adulto.',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            TextButton(
                              onPressed: _enviando
                                  ? null
                                  : _comprobarAprobacion,
                              child: const Text('Comprobar aprobación'),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(
                          Icons.auto_awesome_rounded,
                          color: AppColors.amarillo,
                          size: 16,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Un hogar en equipo empieza con una cuenta.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: textoSuaveTema(context),
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Icon(
                          Icons.auto_awesome_rounded,
                          color: AppColors.amarillo,
                          size: 16,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _campoEtiqueta(BuildContext context, String label) => Text(
    label,
    style: TextStyle(
      color: textoTema(context),
      fontSize: 14,
      fontWeight: FontWeight.w800,
    ),
  );

  Widget _campoAcceso(
    BuildContext context, {
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    required Color iconColor,
    required Color iconBackground,
    TextCapitalization textCapitalization = TextCapitalization.none,
    bool obscureText = false,
    ValueChanged<String>? onSubmitted,
    Widget? suffix,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      constraints: const BoxConstraints(minHeight: 58),
      decoration: BoxDecoration(
        color: isDark ? AppColors.superficieOscura : Colors.white,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: isDark ? Colors.white24 : const Color(0xFFD8E1DD),
        ),
      ),
      child: TextField(
        controller: controller,
        textCapitalization: textCapitalization,
        obscureText: obscureText,
        onSubmitted: onSubmitted,
        style: TextStyle(
          color: textoTema(context),
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
        decoration: InputDecoration(
          hintText: hint,
          filled: false,
          fillColor: Colors.transparent,
          hintStyle: TextStyle(
            color: textoSuaveTema(context).withValues(alpha: 0.8),
            fontWeight: FontWeight.w600,
          ),
          prefixIcon: Padding(
            padding: const EdgeInsets.only(left: 12, right: 10),
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: iconBackground,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(icon, color: iconColor, size: 19),
            ),
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 56,
            minHeight: 56,
          ),
          suffixIcon: suffix,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 18),
        ),
      ),
    );
  }
}

class _GoogleLogoPainter extends CustomPainter {
  const _GoogleLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 120, size.height / 120);
    final segments = [
      (
        Path()
          ..moveTo(117.6, 61.36)
          ..cubicTo(117.6, 57.11, 117.22, 53.02, 116.51, 49.09)
          ..lineTo(60, 49.09)
          ..lineTo(60, 72.3)
          ..lineTo(92.29, 72.3)
          ..cubicTo(90.9, 79.8, 86.67, 86.15, 80.32, 90.41)
          ..lineTo(80.32, 105.46)
          ..lineTo(99.71, 105.46)
          ..cubicTo(111.05, 95.02, 117.6, 79.64, 117.6, 61.36)
          ..close(),
        const Color(0xFF4285F4),
      ),
      (
        Path()
          ..moveTo(60, 120)
          ..cubicTo(76.2, 120, 89.78, 114.63, 99.71, 105.46)
          ..lineTo(80.32, 90.41)
          ..cubicTo(74.95, 94.01, 68.07, 96.14, 60, 96.14)
          ..cubicTo(44.37, 96.14, 31.15, 85.58, 26.43, 71.4)
          ..lineTo(6.38, 71.4)
          ..lineTo(6.38, 86.95)
          ..cubicTo(16.25, 106.55, 36.55, 120, 60, 120)
          ..close(),
        const Color(0xFF34A853),
      ),
      (
        Path()
          ..moveTo(26.43, 71.4)
          ..cubicTo(25.23, 67.8, 24.55, 63.95, 24.55, 60)
          ..cubicTo(24.55, 56.05, 25.23, 52.2, 26.43, 48.6)
          ..lineTo(26.43, 33.05)
          ..lineTo(6.38, 33.05)
          ..cubicTo(2.32, 41.15, 0, 50.32, 0, 60)
          ..cubicTo(0, 69.68, 2.32, 78.85, 6.38, 86.95)
          ..lineTo(26.43, 71.4)
          ..close(),
        const Color(0xFFFBBC05),
      ),
      (
        Path()
          ..moveTo(60, 23.86)
          ..cubicTo(68.81, 23.86, 76.72, 26.89, 82.94, 32.84)
          ..lineTo(100.15, 15.63)
          ..cubicTo(89.75, 5.95, 76.17, 0, 60, 0)
          ..cubicTo(36.55, 0, 16.25, 13.45, 6.38, 33.05)
          ..lineTo(26.43, 48.6)
          ..cubicTo(31.15, 34.42, 44.37, 23.86, 60, 23.86)
          ..close(),
        const Color(0xFFEA4335),
      ),
    ];

    for (final (path, color) in segments) {
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.fill
          ..isAntiAlias = true,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GoogleLogoPainter oldDelegate) => false;
}
