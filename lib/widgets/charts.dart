import 'dart:math';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Número que se anima al cambiar de valor (cuenta ascendente/descendente).
class AnimatedNumber extends StatelessWidget {
  final int value;
  final TextStyle? style;
  final String? suffix;
  final String? prefix;

  const AnimatedNumber({
    super.key,
    required this.value,
    this.style,
    this.suffix,
    this.prefix,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.toDouble()),
      duration: const Duration(milliseconds: 800),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) {
        return Text('${prefix ?? ''}${v.round()}${suffix ?? ''}', style: style);
      },
    );
  }
}

/// Gráfica de barras animada e interactiva.
///
/// Toca una barra para ver su valor exacto con tooltip.
class BarChart extends StatefulWidget {
  final List<(DateTime, int)> data;
  final Color color;
  final Color trackColor;
  final double barHeight;
  final String Function(DateTime)? labelFor;
  final String Function(int)? valueLabel;
  final bool solidBars;
  final bool flatBottomBars;
  final bool showBaseline;
  final bool expandToFit;
  final double? slotWidth;
  final bool sparseLabels;

  /// Índice de la barra que representa el día de hoy (se resalta y se etiqueta
  /// como "Hoy"). Si es null, ninguna barra se resalta.
  final int? highlightIndex;

  const BarChart({
    super.key,
    required this.data,
    this.color = AppColors.verde,
    this.trackColor = AppColors.verdeFondo,
    this.barHeight = 90,
    this.labelFor,
    this.valueLabel,
    this.solidBars = false,
    this.flatBottomBars = false,
    this.showBaseline = false,
    this.expandToFit = false,
    this.slotWidth,
    this.sparseLabels = false,
    this.highlightIndex,
  });

  @override
  State<BarChart> createState() => _BarChartState();
}

class _BarChartState extends State<BarChart> {
  int? _seleccionado;
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    // Al cargar, lleva la vista al final (día de hoy) para que no haya que
    // hacer scroll manual para ver el día actual.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxVal = widget.data.fold<int>(1, (m, d) => max(m, d.$2));
        final slotDefault =
            widget.slotWidth ?? (widget.data.length > 14 ? 30.0 : 44.0);
        final responsive =
            widget.expandToFit &&
            widget.slotWidth == null &&
            widget.data.isNotEmpty &&
            constraints.maxWidth.isFinite;
        final slot = responsive
            ? constraints.maxWidth / widget.data.length
            : slotDefault;
        final total = responsive
            ? constraints.maxWidth
            : widget.data.length * slot;

        Widget barra(int i) => SizedBox(
          width: slot,
          child: GestureDetector(
            onTap: () =>
                setState(() => _seleccionado = _seleccionado == i ? null : i),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                // tooltip
                SizedBox(
                  height: 24,
                  child: _seleccionado == i
                      ? AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            widget.valueLabel?.call(widget.data[i].$2) ??
                                '${widget.data[i].$2} pts',
                            style: TextStyle(
                              fontFamily: Theme.of(
                                context,
                              ).textTheme.titleSmall?.fontFamily,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0,
                              color:
                                  Theme.of(
                                    context,
                                  ).textTheme.titleLarge?.color ??
                                  AppColors.grisOscuro,
                            ),
                          ),
                        )
                      : null,
                ),
                // barra
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: widget.data[i].$2 / maxVal),
                      duration: Duration(milliseconds: 600 + i * 60),
                      curve: Curves.easeOutBack,
                      builder: (context, v, _) {
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          width: responsive
                              ? min(44.0, max(8.0, slot * 0.43))
                              : _barWidth(slot),
                          height: max(4, v * widget.barHeight),
                          decoration: BoxDecoration(
                            color: _seleccionado == i
                                ? widget.color
                                : (widget.solidBars
                                      ? widget.color
                                      : i == widget.highlightIndex
                                      ? widget.color.withValues(alpha: 0.9)
                                      : widget.color.withValues(alpha: 0.5)),
                            borderRadius: widget.flatBottomBars
                                ? const BorderRadius.vertical(
                                    top: Radius.circular(6),
                                  )
                                : BorderRadius.circular(6),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

        Widget etiqueta(int i) => SizedBox(
          width: slot,
          child: Text(
            widget.sparseLabels &&
                    i != 0 &&
                    i != widget.data.length ~/ 2 &&
                    i != widget.data.length - 1
                ? ''
                : i == widget.highlightIndex
                ? 'Hoy'
                : (widget.labelFor?.call(widget.data[i].$1) ??
                      widget.data[i].$1.day.toString()),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: Theme.of(context).textTheme.labelSmall?.fontFamily,
              fontSize: 10,
              fontWeight: FontWeight.w900,
              letterSpacing: 0,
              color: i == widget.highlightIndex
                  ? AppColors.verde
                  : (_seleccionado == i
                        ? (Theme.of(context).textTheme.titleLarge?.color ??
                              AppColors.grisOscuro)
                        : textoSuaveTema(context)),
            ),
          ),
        );

        return SingleChildScrollView(
          controller: _scroll,
          physics: responsive ? const NeverScrollableScrollPhysics() : null,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: total,
            child: Column(
              children: [
                SizedBox(
                  height: widget.barHeight + 28,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < widget.data.length; i++) barra(i),
                    ],
                  ),
                ),
                if (widget.showBaseline)
                  Container(
                    height: 1,
                    color: Theme.of(context).brightness == Brightness.dark
                        ? Colors.white24
                        : const Color(0xFFD6E6DA),
                  ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    for (var i = 0; i < widget.data.length; i++) etiqueta(i),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  double _barWidth(double slot) {
    return min(22.0, max(8.0, slot - 8));
  }
}

/// Anillo de progreso tipo dona con animación (para porcentajes).
class DonutChart extends StatelessWidget {
  final double progress; // 0..1
  final Color color;

  /// Pista del anillo; si es null se usa el verde pastel del tema activo.
  final Color? trackColor;
  final double size;
  final double strokeWidth;
  final String? centerText;
  final String? centerSub;

  const DonutChart({
    super.key,
    required this.progress,
    this.color = AppColors.verde,
    this.trackColor,
    this.size = 96,
    this.strokeWidth = 12,
    this.centerText,
    this.centerSub,
  });

  @override
  Widget build(BuildContext context) {
    final track = trackColor ?? verdeFondoTema(context);
    return SizedBox(
      width: size,
      height: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: progress.clamp(0, 1)),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) {
          return Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: size,
                height: size,
                child: CircularProgressIndicator(
                  value: v,
                  strokeWidth: strokeWidth,
                  strokeCap: StrokeCap.round,
                  backgroundColor: track,
                  color: color,
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (centerText != null)
                    Text(
                      centerText!,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color:
                            Theme.of(context).textTheme.titleLarge?.color ??
                            AppColors.grisOscuro,
                      ),
                    ),
                  if (centerSub != null)
                    Text(
                      centerSub!,
                      style: TextStyle(
                        fontSize: 10,
                        color: textoSuaveTema(context),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Mapa de calor tipo "racha" (estilo GitHub) que muestra la actividad
/// (puntos) día a día durante las últimas [semanas] semanas.
class StreakHeatmap extends StatelessWidget {
  final List<(DateTime, int)> data;
  final int semanas;
  final Color color;
  final bool mostrarLeyenda;
  final bool mostrarDias;
  final double tamanoCelda;
  final double espacioCeldas;

  const StreakHeatmap({
    super.key,
    required this.data,
    this.semanas = 12,
    this.color = AppColors.verde,
    this.mostrarLeyenda = true,
    this.mostrarDias = true,
    this.tamanoCelda = 13,
    this.espacioCeldas = 1.5,
  });

  static int _nivel(int p) {
    if (p <= 0) return 0;
    if (p < 5) return 1;
    if (p < 15) return 2;
    if (p < 30) return 3;
    return 4;
  }

  Color _colorNivel(int n) {
    if (n == 0) return color.withValues(alpha: 0.1);
    return color.withValues(alpha: 0.3 + n * 0.18);
  }

  @override
  Widget build(BuildContext context) {
    final map = <DateTime, int>{};
    for (final d in data) {
      map[DateTime(d.$1.year, d.$1.month, d.$1.day)] = d.$2;
    }

    final hoy = DateTime.now();
    final hoyD = DateTime(hoy.year, hoy.month, hoy.day);
    final inicioSemana = hoyD.subtract(Duration(days: hoyD.weekday - 1));
    final start = inicioSemana.subtract(Duration(days: 7 * (semanas - 1)));

    final columnas = <Widget>[];
    DateTime cur = start;
    while (!cur.isAfter(hoyD)) {
      final celdas = <Widget>[];
      for (int i = 0; i < 7; i++) {
        final fecha = cur.add(Duration(days: i));
        final despues = fecha.isAfter(hoyD);
        final p = map[fecha] ?? 0;
        final n = despues ? -1 : _nivel(p);
        celdas.add(
          Container(
            width: tamanoCelda,
            height: tamanoCelda,
            margin: EdgeInsets.all(espacioCeldas / 2),
            decoration: BoxDecoration(
              color: n < 0 ? Colors.transparent : _colorNivel(n),
              borderRadius: BorderRadius.circular(
                (tamanoCelda * 0.22).clamp(3.0, 9.0),
              ),
            ),
          ),
        );
      }
      columnas.add(Column(children: celdas));
      cur = cur.add(const Duration(days: 7));
    }

    final dias = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (mostrarDias)
              Column(
                children: dias
                    .map(
                      (l) => SizedBox(
                        width: 14,
                        height: 16,
                        child: Center(
                          child: Text(
                            l,
                            style: TextStyle(
                              fontSize: 9,
                              color: textoSuaveTema(context),
                            ),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              ),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: columnas),
              ),
            ),
          ],
        ),
        if (mostrarLeyenda) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                'Menos',
                style: TextStyle(fontSize: 10, color: textoSuaveTema(context)),
              ),
              const SizedBox(width: 6),
              for (int n = 0; n <= 4; n++)
                Container(
                  width: 12,
                  height: 12,
                  margin: const EdgeInsets.only(left: 3),
                  decoration: BoxDecoration(
                    color: _colorNivel(n),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              const SizedBox(width: 6),
              Text(
                'Más',
                style: TextStyle(fontSize: 10, color: textoSuaveTema(context)),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
