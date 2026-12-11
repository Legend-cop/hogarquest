import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_provider.dart';
import '../services/google_auth_service.dart';
import '../theme/app_theme.dart';
import '../widgets/duo_widgets.dart';
import '../widgets/hq_logo.dart';

class HouseholdSetupScreen extends StatefulWidget {
  const HouseholdSetupScreen({super.key});

  @override
  State<HouseholdSetupScreen> createState() => _HouseholdSetupScreenState();
}

class _HouseholdSetupScreenState extends State<HouseholdSetupScreen> {
  final _householdName = TextEditingController();
  final _invitationCode = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _householdName.dispose();
    _invitationCode.dispose();
    super.dispose();
  }

  Future<void> _createHousehold(AppProvider app) async {
    final name = _householdName.text.trim();
    if (name.length < 2) {
      _showMessage('Escribe un nombre para tu hogar.');
      return;
    }
    setState(() => _sending = true);
    try {
      final token = await _idToken(app);
      if (token == null || !mounted) return;
      final result = await app.createFamilyWithFirebaseToken(
        idToken: token,
        userName: app.cuentaPendienteNombre!,
        familyName: name,
      );
      if (result?['ok'] != true && mounted) {
        _showMessage(
          result?['error'] as String? ?? 'No se pudo crear el hogar.',
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _joinHousehold(AppProvider app) async {
    final code = _invitationCode.text.trim();
    if (code.isEmpty) {
      _showMessage('Escribe el código de invitación que te compartieron.');
      return;
    }
    setState(() => _sending = true);
    try {
      final token = await _idToken(app);
      if (token == null || !mounted) return;
      final result = await app.joinFamily(
        invitationCode: code,
        userName: app.cuentaPendienteNombre!,
        idToken: token,
      );
      if (result?['ok'] != true && mounted) {
        _showMessage(
          result?['error'] as String? ?? 'No se pudo enviar la solicitud.',
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<String?> _idToken(AppProvider app) async {
    final savedToken = app.cuentaPendienteIdToken;
    if (savedToken != null) return savedToken;
    try {
      return (await GoogleAuthService.authenticate())?.idToken;
    } catch (error) {
      if (mounted) _showMessage('No se pudo iniciar con Google: $error');
      return null;
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final isAdmin = app.cuentaPendienteRol == 'admin';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isAdmin ? AppColors.verde : AppColors.azul;
    final heading = isAdmin
        ? 'Crea el hogar de tu familia'
        : 'Únete a tu hogar';

    return Scaffold(
      backgroundColor: isDark ? AppColors.fondoOscuro : const Color(0xFFFFFCF6),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: HqLogo(size: 76)),
                  const SizedBox(height: 22),
                  Text(
                    '¡Cuenta creada, ${app.cuentaPendienteNombre}!',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      color: textoTema(context),
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Ahora completa la configuración para empezar.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: textoSuaveTema(context),
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.superficieOscura : Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: accent.withValues(alpha: isDark ? 0.4 : 0.22),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: accent.withValues(alpha: 0.08),
                          blurRadius: 22,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(
                              isAdmin
                                  ? Icons.home_work_rounded
                                  : Icons.group_add_rounded,
                              color: accent,
                              size: 25,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                heading,
                                style: TextStyle(
                                  color: textoTema(context),
                                  fontSize: 19,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        if (isAdmin) ...[
                          TextField(
                            controller: _householdName,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'Nombre del hogar',
                              hintText: 'Por ejemplo, Familia López',
                              prefixIcon: Icon(Icons.cottage_outlined),
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 18),
                          DuoButton(
                            label: 'Crear hogar',
                            icon: Icons.arrow_forward_rounded,
                            loading: _sending,
                            onPressed: _sending
                                ? null
                                : () => _createHousehold(app),
                          ),
                        ] else ...[
                          Text(
                            'Pide a un adulto de tu familia el código de invitación.',
                            style: TextStyle(
                              color: textoSuaveTema(context),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextField(
                            controller: _invitationCode,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              labelText: 'Código de invitación',
                              prefixIcon: Icon(
                                Icons.confirmation_number_outlined,
                              ),
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 18),
                          DuoButton(
                            label: 'Enviar solicitud',
                            icon: Icons.send_rounded,
                            loading: _sending,
                            onPressed: _sending
                                ? null
                                : () => _joinHousehold(app),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: _sending ? null : app.salirDeConfiguracionHogar,
                    child: const Text('Continuar más tarde'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
