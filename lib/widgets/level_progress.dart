import 'package:flutter/material.dart';

import '../services/gamification_service.dart';
import '../theme/app_theme.dart';

class LevelProgress extends StatelessWidget {
  final int puntos;
  final int nivel;

  const LevelProgress({super.key, required this.puntos, required this.nivel});

  @override
  Widget build(BuildContext context) {
    final progreso = GamificationService.progresoNivel(puntos, nivel);
    final restantes = GamificationService.puntosParaSiguiente(puntos, nivel);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'NIVEL $nivel',
                    style: const TextStyle(
                      color: AppColors.verde,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    GamificationService.nombreNivel(nivel),
                    style: TextStyle(
                      color: textoTema(context),
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
            if (restantes > 0)
              Text(
                '$restantes XP para subir',
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: textoTema(context),
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              )
            else
              const Text(
                '¡Nivel máximo!',
                style: TextStyle(
                  color: AppColors.amarilloOscuro,
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: progreso.clamp(0.0, 1.0)),
            duration: Duration(
              milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 700,
            ),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => LinearProgressIndicator(
              value: value,
              minHeight: 10,
              backgroundColor: isDark
                  ? Colors.white.withValues(alpha: 0.12)
                  : const Color(0xFFE6F0EA),
              valueColor: const AlwaysStoppedAnimation(AppColors.verde),
            ),
          ),
        ),
      ],
    );
  }
}
