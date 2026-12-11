import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart' as lucide;

import '../theme/app_theme.dart';

IconData _iconoInsignia(String icono) => switch (icono.toLowerCase()) {
  'military_tech' || 'medal' => lucide.LucideIcons.medal,
  'local_fire_department' || 'flame' => lucide.LucideIcons.flame,
  'flash_on' || 'zap' => lucide.LucideIcons.zap,
  'schedule' ||
  'calendar_month' ||
  'calendar_today' ||
  'clock' => lucide.LucideIcons.clock,
  'task_alt' || 'check_circle' || 'check' => lucide.LucideIcons.checkCircle,
  'groups' || 'usersround' => lucide.LucideIcons.usersRound,
  'cleaning_services' || 'broom' => lucide.LucideIcons.broom,
  'restaurant' || 'chefhat' || 'chef_hat' => lucide.LucideIcons.chefHat,
  'inventory_2' || 'package' => lucide.LucideIcons.package,
  'star' || 'estrella' => lucide.LucideIcons.star,
  'favorite' || 'corazon' || 'heart' => lucide.LucideIcons.heart,
  'school' || 'birrete' || 'graduationcap' => lucide.LucideIcons.graduationCap,
  'menu_book' || 'libro' || 'bookopen' => lucide.LucideIcons.bookOpen,
  'handshake' || 'apreton' => lucide.LucideIcons.handshake,
  'flag' || 'bandera' => lucide.LucideIcons.flag,
  'checklist' || 'listchecks' => lucide.LucideIcons.listChecks,
  'home' || 'house' || 'casita' => lucide.LucideIcons.house,
  'gift' || 'regalo' => lucide.LucideIcons.gift,
  'key' || 'llave' || 'keyround' => lucide.LucideIcons.keyRound,
  'park' || 'planta' || 'sprout' => lucide.LucideIcons.sprout,
  'crown' => lucide.LucideIcons.crown,
  'award' => lucide.LucideIcons.award,
  _ => lucide.LucideIcons.trophy,
};

/// Tarjeta de insignia con icono Lucide y estado bloqueado.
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
    final iconColor = lograda
        ? isDark
              ? AppColors.verde
              : AppColors.verdeProfundo
        : const Color(0xFF9CA3A0);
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
          width: 2,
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
                    size: size * 0.52,
                    color: iconColor,
                  ),
                ),
                if (!lograda)
                  const Positioned(
                    top: -1,
                    right: -2,
                    child: Icon(
                      lucide.LucideIcons.lockKeyhole,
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
              color: lograda ? textoTema(context) : const Color(0xFF9CA3AF),
            ),
          ),
        ],
      ),
    );
  }
}
