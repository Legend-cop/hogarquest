import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_provider.dart';
import '../services/biometria_service.dart';
import '../services/google_auth_service.dart';
import '../theme/app_theme.dart';
import '../widgets/duo_widgets.dart';
import '../widgets/hq_logo.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _usuario = TextEditingController();
  final _password = TextEditingController();
  final _familyCode = TextEditingController();
  bool _ocultar = true;
  bool _enviando = false;

  @override
  void dispose() {
    _usuario.dispose();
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

  Future<String?> _googleIdToken() async {
    try {
      return await GoogleAuthService.signInAndGetIdToken();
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
    setState(() => _enviando = true);
    try {
      final token = await _googleIdToken();
      if (token == null || !mounted) return;
      final result = await context.read<AppProvider>().loginWithGoogle(token);
      if (result?['ok'] != true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result?['error'] as String? ??
                  'Vincula primero tu cuenta de Google desde tu cuenta actual.',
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
      final token = await _googleIdToken();
      if (token == null) return;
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
      final result = await app.linkGoogleToCurrentAccount(token);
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

  Future<void> _crearHogar() async {
    final inputs = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) {
        final name = TextEditingController();
        final family = TextEditingController();
        return AlertDialog(
          title: const Text('Crear un hogar'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Tu nombre de usuario',
                ),
              ),
              TextField(
                controller: family,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nombre del hogar',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, {
                'name': name.text.trim(),
                'family': family.text.trim(),
              }),
              child: const Text('Continuar con Google'),
            ),
          ],
        );
      },
    );
    if (inputs == null || !mounted) return;
    if ((inputs['name'] ?? '').length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Escribe un nombre de usuario válido.')),
      );
      return;
    }
    setState(() => _enviando = true);
    try {
      final token = await _googleIdToken();
      if (token == null || !mounted) return;
      final result = await context.read<AppProvider>().createFamilyWithGoogle(
        idToken: token,
        userName: inputs['name']!,
        familyName: inputs['family']!,
      );
      if (result?['ok'] != true && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result?['error'] as String? ?? 'No se pudo crear el hogar.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _unirse() async {
    final inputs = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) {
        final invitation = TextEditingController();
        final name = TextEditingController();
        final pin = TextEditingController();
        return AlertDialog(
          title: const Text('Unirme a un hogar'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: invitation,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Código de invitación',
                ),
              ),
              TextField(
                controller: name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nombre de usuario',
                ),
              ),
              TextField(
                controller: pin,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'PIN (solo para acceso sin Google)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, {
                'invitation': invitation.text.trim(),
                'name': name.text.trim(),
                'pin': pin.text,
                'google': 'false',
              }),
              child: const Text('Unirme con PIN'),
            ),
            if (GoogleAuthService.isSupported)
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, {
                  'invitation': invitation.text.trim(),
                  'name': name.text.trim(),
                  'google': 'true',
                }),
                child: const Text('Unirme con Google'),
              ),
          ],
        );
      },
    );
    if (inputs == null || !mounted) return;
    setState(() => _enviando = true);
    try {
      final useGoogle = inputs['google'] == 'true';
      final token = useGoogle ? await _googleIdToken() : null;
      if ((useGoogle && token == null) || !mounted) return;
      final result = await context.read<AppProvider>().joinFamily(
        invitationCode: inputs['invitation'] ?? '',
        userName: inputs['name'] ?? '',
        pin: useGoogle ? null : inputs['pin'],
        idToken: token,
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: isDark ? AppColors.fondoOscuro : const Color(0xFFFFFCF6),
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
                    '¡Qué bueno verte!',
                    style: TextStyle(
                      color: isDark ? Colors.white : const Color(0xFF17352D),
                      fontSize: 30,
                      height: 1.12,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.7,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Entra y sigamos sumando momentos juntos.',
                    style: TextStyle(
                      color: textoSuaveTema(context),
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 26),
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
                  const SizedBox(height: 18),
                  _campoEtiqueta(context, 'Contraseña o PIN'),
                  const SizedBox(height: 8),
                  _campoAcceso(
                    context,
                    controller: _password,
                    hint: 'Escribe tu contraseña o PIN',
                    icon: Icons.key_rounded,
                    iconColor: AppColors.amarilloOscuro,
                    iconBackground: isDark
                        ? AppColors.amarilloFondoOscuro
                        : AppColors.amarilloFondo,
                    obscureText: _ocultar,
                    onSubmitted: (_) => _ingresar(),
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
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Si eres el administrador, restablécela desde "Gestionar integrantes".',
                          ),
                        ),
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: textoSuaveTema(context),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                      ),
                      child: const Text('¿Olvidaste tu contraseña?'),
                    ),
                  ),
                  if (app.error != null) ...[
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
                    label: _enviando ? 'Ingresando…' : 'Entrar',
                    icon: _enviando ? null : Icons.arrow_forward_rounded,
                    loading: _enviando,
                    onPressed: _enviando ? null : _ingresar,
                  ),
                  if (GoogleAuthService.isSupported) ...[
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: _enviando ? null : _entrarConGoogle,
                      icon: const Icon(Icons.account_circle_outlined),
                      label: const Text('Continuar con Google'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(50),
                        foregroundColor: textoTema(context),
                        side: BorderSide(
                          color: isDark
                              ? Colors.white24
                              : const Color(0xFFD8E1DD),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (GoogleAuthService.isSupported)
                        Expanded(
                          child: TextButton.icon(
                            onPressed: _enviando ? null : _crearHogar,
                            icon: const Icon(Icons.add_home_outlined, size: 19),
                            label: const Text('Crear hogar'),
                          ),
                        ),
                      Expanded(
                        child: TextButton.icon(
                          onPressed: _enviando ? null : _unirse,
                          icon: const Icon(Icons.group_add_outlined, size: 19),
                          label: const Text('Tengo invitación'),
                        ),
                      ),
                    ],
                  ),
                  if (GoogleAuthService.isSupported)
                    TextButton(
                      onPressed: _enviando ? null : _vincularGoogle,
                      child: const Text('Vincular Google a mi cuenta actual'),
                    ),
                  if (app.aprobacionPendiente) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.amarilloFondo,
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
                            onPressed: _enviando ? null : _comprobarAprobacion,
                            child: const Text('Comprobar aprobación'),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Center(
                    child: Text(
                      'Un hogar en equipo empieza aquí.',
                      style: TextStyle(
                        color: textoSuaveTema(context),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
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
