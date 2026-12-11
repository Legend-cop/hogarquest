import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'charts.dart';

class AprobacionesChartCard extends StatelessWidget {
  final List<(DateTime, int)> data;
  final int puntosActuales;
  final int puntosAnteriores;

  const AprobacionesChartCard({
    super.key,
    required this.data,
    required this.puntosActuales,
    required this.puntosAnteriores,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: superficieTema(context),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: esOscuro(context) ? Colors.white24 : const Color(0xFFD6E6DA),
        width: 2,
      ),
      boxShadow: esOscuro(context)
          ? null
          : const [
              BoxShadow(
                color: Color(0xFFD6E6DA),
                offset: Offset(0, 4),
                blurRadius: 0,
              ),
              BoxShadow(
                color: Color(0x0D13322A),
                offset: Offset(0, 6),
                blurRadius: 18,
              ),
            ],
    ),
    child: Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Aprobaciones de tareas',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      fontFamily: Theme.of(
                        context,
                      ).textTheme.titleSmall?.fontFamily,
                      letterSpacing: 0,
                      color: textoTema(context),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Esta semana',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0,
                      color: textoSuaveTema(context),
                    ),
                  ),
                ],
              ),
            ),
            _TrendPill(
              puntosActuales: puntosActuales,
              puntosAnteriores: puntosAnteriores,
            ),
          ],
        ),
        const SizedBox(height: 8),
        BarChart(
          data: data,
          valueLabel: (cantidad) =>
              '$cantidad ${cantidad == 1 ? 'tarea' : 'tareas'}',
          labelFor: (fecha) =>
              const ['D', 'L', 'M', 'X', 'J', 'V', 'S'][fecha.weekday % 7],
          barHeight: 150,
          expandToFit: true,
          solidBars: true,
          flatBottomBars: true,
          showBaseline: true,
        ),
      ],
    ),
  );
}

class _TrendPill extends StatelessWidget {
  final int puntosActuales;
  final int puntosAnteriores;

  const _TrendPill({
    required this.puntosActuales,
    required this.puntosAnteriores,
  });

  @override
  Widget build(BuildContext context) {
    if (puntosAnteriores <= 0) {
      final texto = puntosActuales > 0 ? 'NUEVO' : 'SIN DATOS';
      return _pill(
        context,
        texto,
        esOscuro(context) ? AppColors.verde : AppColors.verdeOscuro,
        verdeFondoTema(context),
      );
    }

    final cambio =
        ((puntosActuales - puntosAnteriores) * 100 / puntosAnteriores).round();
    final positivo = cambio >= 0;
    final color = positivo ? AppColors.verdeOscuro : AppColors.rojo;
    return _pill(
      context,
      '${positivo ? '+' : ''}$cambio%',
      color,
      color.withValues(alpha: 0.12),
    );
  }

  Widget _pill(
    BuildContext context,
    String label,
    Color foreground,
    Color bg,
  ) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      label,
      style: TextStyle(
        color: foreground,
        fontWeight: FontWeight.w900,
        fontSize: 12,
        fontFamily: Theme.of(context).textTheme.labelSmall?.fontFamily,
        letterSpacing: 0,
      ),
    ),
  );
}
