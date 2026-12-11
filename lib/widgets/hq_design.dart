import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'icono3d.dart';
import 'playful_motion.dart';

/// Título de página estilo diseño de referencia: 26 w900 + subtítulo tenue,
/// con espacio inferior de 16. `actions` (iconos) va a la derecha.
class PageTitle extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  const PageTitle(
    this.title, {
    super.key,
    this.subtitle,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            fontSize: 24,
            fontWeight: FontWeight.w900,
            height: 1.33,
            letterSpacing: 0,
          ),
        ),
        if (subtitle != null)
          Text(
            subtitle!,
            style: TextStyle(
              color: textoSuaveTema(context),
              fontWeight: FontWeight.w700,
              fontSize: 14,
            ),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: actions.isEmpty
          ? column
          : Row(
              children: [
                Expanded(child: column),
                ...actions,
              ],
            ),
    );
  }
}

/// Tarjeta plana estilo diseño de referencia: fondo sólido (por defecto
/// blanco), radio 18, borde 2 px gris claro y margen inferior 12.
class CardBox extends StatelessWidget {
  final Widget child;
  final Color? color;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  const CardBox({
    super.key,
    required this.child,
    this.color,
    this.padding = const EdgeInsets.all(16),
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      margin: margin ?? const EdgeInsets.only(bottom: 12),
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? (isDark ? AppColors.superficieOscura : Colors.white),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDark
              ? AppColors.grisMedio.withValues(alpha: 0.3)
              : AppColors.linea,
          width: 2,
        ),
      ),
      child: child,
    );
  }
}

/// Métrica con fondo pastel, acento superior y texto alineado a la izquierda.
class MetricCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color bg;
  final Color accent;
  const MetricCard(
    this.label,
    this.value,
    this.icon,
    this.bg, {
    super.key,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final tinta = textoTema(context);
    return Container(
      height: 108,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.2)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14354D42),
            offset: Offset(0, 5),
            blurRadius: 0,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: 4,
              child: ColoredBox(color: accent),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: accent, size: 26),
                  const SizedBox(height: 2),
                  SizedBox(
                    width: double.infinity,
                    child: FittedBox(
                      alignment: Alignment.centerLeft,
                      fit: BoxFit.scaleDown,
                      child: Text(
                        value,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: tinta,
                        ),
                      ),
                    ),
                  ),
                  Text(
                    label.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: tinta,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Barra de progreso redondeada (radio 99, alto 12).
class ProgressLine extends StatelessWidget {
  final double value;
  final Color color;
  const ProgressLine(this.value, {super.key, this.color = AppColors.verde});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final target = value.clamp(0, 1).toDouble();
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: target),
      duration: Duration(milliseconds: hqReduceMotion(context) ? 0 : 800),
      curve: Curves.easeOutCubic,
      builder: (context, animatedValue, _) => ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: LinearProgressIndicator(
          value: animatedValue,
          minHeight: 12,
          color: color,
          backgroundColor: isDark ? Colors.white12 : AppColors.fondo,
        ),
      ),
    );
  }
}

/// Segmento pastilla idéntico al de la referencia: contenedor verde claro
/// con radio 16, pestaña activa en píldora blanca con icono + etiqueta.
class PillSegment extends StatelessWidget {
  final int index;
  final ValueChanged<int> onChanged;
  final List<({IconData icon, String label})> items;
  const PillSegment({
    super.key,
    required this.index,
    required this.onChanged,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: isDark
            ? AppColors.verde.withValues(alpha: 0.15)
            : AppColors.verdeFondo,
        borderRadius: BorderRadius.circular(16),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(i),
                    child: Container(
                      height: 60,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        color: index == i
                            ? (isDark
                                  ? AppColors.superficieOscura
                                  : Colors.white)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(items[i].icon, size: 20),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              items[i].label,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                fontFamily: Theme.of(
                                  context,
                                ).textTheme.labelLarge?.fontFamily,
                                letterSpacing: 0,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Encabezado de pantalla estilo referencia: eyebrow verde 11 + título 28.
class ReferenciaTitulo extends StatelessWidget {
  final String eyebrow;
  final String title;
  final List<Widget> actions;

  /// Ícono 3D infantil opcional junto al título.
  final Icono3DTipo? icono;
  final IconData? leadingIcon;

  const ReferenciaTitulo(
    this.eyebrow,
    this.title, {
    super.key,
    this.actions = const [],
    this.icono,
    this.leadingIcon,
  });

  @override
  Widget build(BuildContext context) {
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          eyebrow,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w900,
            color: AppColors.verde,
            fontFamily: Theme.of(context).textTheme.titleSmall?.fontFamily,
            letterSpacing: 0,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          title,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w900,
            color: textoTema(context),
            fontFamily: Theme.of(context).textTheme.titleLarge?.fontFamily,
            height: 1.33,
            letterSpacing: 0,
          ),
        ),
      ],
    );
    final conIcono = leadingIcon == null && icono == null
        ? column
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (leadingIcon != null)
                Icon(leadingIcon, size: 38, color: AppColors.amarillo)
              else
                Icono3D(tipo: icono!, size: 38),
              const SizedBox(width: 10),
              Expanded(child: column),
            ],
          );
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: actions.isEmpty
          ? conIcono
          : Row(
              children: [
                Expanded(child: conIcono),
                ...actions,
              ],
            ),
    );
  }
}

/// Pestañas segmentadas estilo diseño de referencia (SegmentedButton M3).
class SegmentTabs extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  const SegmentTabs(this.labels, this.index, this.onChanged, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: SegmentedButton<int>(
      showSelectedIcon: false,
      segments: [
        for (var i = 0; i < labels.length; i++)
          ButtonSegment(value: i, label: Text(labels[i])),
      ],
      selected: {index},
      onSelectionChanged: (s) => onChanged(s.first),
    ),
  );
}

/// Chip de dificultad estilo referencia: fondo pastel (verde/amarillo/rosa)
/// y etiqueta en formato normal, tamaño de chip por defecto.
Widget difChip(BuildContext context, String dificultad) {
  final bg = switch (dificultad) {
    'facil' => verdeFondoTema(context),
    'media' => amarilloFondoTema(context),
    'dificil' => rojoFondoTema(context),
    _ => azulFondoTema(context),
  };
  final label = dificultad == 'facil'
      ? 'FÁCIL'
      : dificultad == 'media'
      ? 'MEDIA'
      : 'DIFÍCIL';
  return Chip(
    label: Text(label),
    backgroundColor: bg,
    labelStyle: TextStyle(
      color: textoTema(context),
      fontSize: 14,
      fontWeight: FontWeight.w700,
    ),
  );
}

/// Botón "Cancelar" unificado para diálogos: fondo suave, borde redondeado,
/// icono ✕ y rebote al presionar. Sustituye a los TextButton planos.
/// Botón "Cancelar" con el mismo lenguaje visual que [DuoButton]: radio 16,
/// sombra dura inferior, texto en mayúsculas w900 y rebote al presionar.
class CancelarButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final String label;
  final bool fullWidth;

  const CancelarButton({
    super.key,
    this.onPressed,
    this.label = 'Cancelar',
    this.fullWidth = true,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tinta = textoTema(context);
    final bg = dark ? AppColors.superficieOscura : const Color(0xFFF1F5F9);
    final sombra = dark ? Colors.white24 : AppColors.linea;
    return Semantics(
      button: true,
      child: BouncyTap(
        onTap: onPressed,
        child: Container(
          width: fullWidth ? double.infinity : null,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [BoxShadow(color: sombra, offset: const Offset(0, 4))],
          ),
          child: Row(
            mainAxisSize: fullWidth ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.close_rounded, size: 18, color: tinta),
              const SizedBox(width: 6),
              Text(
                label.toUpperCase(),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.3,
                  color: tinta,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Acciones de diálogo apiladas en vertical y a lo ancho: la acción
/// principal arriba y Cancelar debajo, ambas ocupando todo el ancho.
class DialogActions extends StatelessWidget {
  final Widget primary;
  final VoidCallback? onCancel;
  final String cancelLabel;

  const DialogActions({
    super.key,
    required this.primary,
    this.onCancel,
    this.cancelLabel = 'Cancelar',
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          primary,
          const SizedBox(height: 10),
          CancelarButton(onPressed: onCancel, label: cancelLabel),
        ],
      ),
    );
  }
}

class HqFormDialog extends StatelessWidget {
  final Widget title;
  final Widget content;
  final List<Widget> actions;

  const HqFormDialog({
    super.key,
    required this.title,
    required this.content,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      backgroundColor: esOscuro(context)
          ? AppColors.superficieOscura
          : Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titlePadding: const EdgeInsets.fromLTRB(26, 22, 26, 12),
      contentPadding: const EdgeInsets.fromLTRB(26, 0, 26, 8),
      actionsPadding: const EdgeInsets.fromLTRB(26, 0, 26, 20),
      title: DefaultTextStyle.merge(
        style: TextStyle(
          color: textoTema(context),
          fontSize: 24,
          fontWeight: FontWeight.w900,
        ),
        child: title,
      ),
      content: content,
      actions: actions,
    );
  }
}
