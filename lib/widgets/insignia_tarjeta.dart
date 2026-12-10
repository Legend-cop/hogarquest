import 'package:flutter/material.dart';

IconData _iconoInsignia(String nombre) => switch (nombre) {
  'military_tech' => Icons.military_tech_rounded,
  'local_fire_department' => Icons.local_fire_department_rounded,
  'flash_on' => Icons.bolt_rounded,
  'schedule' => Icons.schedule_rounded,
  'task_alt' => Icons.task_alt_rounded,
  'groups' => Icons.groups_rounded,
  'cleaning_services' => Icons.cleaning_services_rounded,
  'restaurant' => Icons.restaurant_rounded,
  'inventory_2' => Icons.inventory_2_rounded,
  'star' || 'estrella' => Icons.star_rounded,
  'favorite' || 'corazon' => Icons.favorite_rounded,
  'school' || 'birrete' => Icons.school_rounded,
  'menu_book' || 'libro' => Icons.menu_book_rounded,
  'handshake' || 'apreton' => Icons.handshake_rounded,
  'flag' || 'bandera' => Icons.flag_rounded,
  'check_circle' || 'check' => Icons.check_circle_rounded,
  'checklist' => Icons.checklist_rounded,
  'home' || 'casita' => Icons.home_rounded,
  'gift' || 'regalo' => Icons.card_giftcard_rounded,
  'key' || 'llave' => Icons.key_rounded,
  'park' || 'planta' => Icons.local_florist_rounded,
  'calendar_month' || 'calendar_today' => Icons.calendar_month_rounded,
  _ => Icons.emoji_events_rounded,
};

/// Tarjeta de insignia con medallón, icono original y estado bloqueado.
class InsigniaTarjeta extends StatelessWidget {
  final String icono;
  final String nombre;
  final bool lograda;
  final double size;

  const InsigniaTarjeta({
    super.key,
    required this.icono,
    required this.nombre,
    required this.lograda,
    this.size = 60,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
      decoration: BoxDecoration(
        color: isDark
            ? theme.colorScheme.surface
            : lograda
            ? Colors.white
            : const Color(0xFFFAFAF8),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: lograda ? const Color(0xFFD4E7DC) : const Color(0xFFE9E9E5),
          width: 1.5,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14354D42),
            offset: Offset(0, 5),
            blurRadius: 0,
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: size,
            height: size,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: lograda
                          ? const Color(0xFFFFF0B0)
                          : isDark
                          ? Colors.white10
                          : const Color(0xFFF2F2EF),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Center(
                  child: Icon(
                    _iconoInsignia(icono),
                    size: size * 0.53,
                    color: lograda
                        ? const Color(0xFF173B33)
                        : const Color(0xFFB4B5B1),
                  ),
                ),
                if (!lograda)
                  const Positioned(
                    top: -1,
                    right: -2,
                    child: Icon(
                      Icons.lock_outline_rounded,
                      size: 16,
                      color: Color(0xFFB4B5B1),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            nombre,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              height: 1.1,
              fontWeight: FontWeight.w900,
              color: lograda
                  ? theme.colorScheme.onSurface
                  : const Color(0xFF9CA3AF),
            ),
          ),
        ],
      ),
    );
  }
}
