import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart' as lucide;

@immutable
class LucideIconOption {
  final String name;
  final IconData icon;

  const LucideIconOption(this.name, this.icon);
}

const List<LucideIconOption> lucideIconLibrary = [
  LucideIconOption('house', lucide.LucideIcons.house),
  LucideIconOption('circleCheck', lucide.LucideIcons.circleCheck),
  LucideIconOption('flag', lucide.LucideIcons.flag),
  LucideIconOption('sparkles', lucide.LucideIcons.sparkles),
  LucideIconOption('gift', lucide.LucideIcons.gift),
  LucideIconOption('userRound', lucide.LucideIcons.userRound),
  LucideIconOption('heart', lucide.LucideIcons.heart),
  LucideIconOption('clock3', lucide.LucideIcons.clock3),
  LucideIconOption('graduationCap', lucide.LucideIcons.graduationCap),
  LucideIconOption('brush', lucide.LucideIcons.brush),
  LucideIconOption('bookOpen', lucide.LucideIcons.bookOpen),
  LucideIconOption('handshake', lucide.LucideIcons.handshake),
  LucideIconOption('listChecks', lucide.LucideIcons.listChecks),
  LucideIconOption('tag', lucide.LucideIcons.tag),
  LucideIconOption('bubbles', lucide.LucideIcons.bubbles),
  LucideIconOption('utensils', lucide.LucideIcons.utensils),
  LucideIconOption('washingMachine', lucide.LucideIcons.washingMachine),
  LucideIconOption('scissors', lucide.LucideIcons.scissors),
  LucideIconOption('laptop', lucide.LucideIcons.laptop),
  LucideIconOption('hand', lucide.LucideIcons.hand),
  LucideIconOption('flower2', lucide.LucideIcons.flower2),
  LucideIconOption('trash2', lucide.LucideIcons.trash2),
  LucideIconOption('volleyball', lucide.LucideIcons.volleyball),
  LucideIconOption('keyRound', lucide.LucideIcons.keyRound),
  LucideIconOption('trophy', lucide.LucideIcons.trophy),
  LucideIconOption('medal', lucide.LucideIcons.medal),
  LucideIconOption('star', lucide.LucideIcons.star),
  LucideIconOption('flame', lucide.LucideIcons.flame),
  LucideIconOption('zap', lucide.LucideIcons.zap),
  LucideIconOption('calendarDays', lucide.LucideIcons.calendarDays),
  LucideIconOption('chefHat', lucide.LucideIcons.chefHat),
  LucideIconOption('package', lucide.LucideIcons.package),
  LucideIconOption('usersRound', lucide.LucideIcons.usersRound),
  LucideIconOption('award', lucide.LucideIcons.award),
  LucideIconOption('crown', lucide.LucideIcons.crown),
  LucideIconOption('target', lucide.LucideIcons.target),
  LucideIconOption('rocket', lucide.LucideIcons.rocket),
  LucideIconOption('shieldCheck', lucide.LucideIcons.shieldCheck),
  LucideIconOption('sprout', lucide.LucideIcons.sprout),
  LucideIconOption('bedDouble', lucide.LucideIcons.bedDouble),
  LucideIconOption('shirt', lucide.LucideIcons.shirt),
  LucideIconOption('shoppingBag', lucide.LucideIcons.shoppingBag),
  LucideIconOption('salad', lucide.LucideIcons.salad),
  LucideIconOption('pizza', lucide.LucideIcons.pizza),
  LucideIconOption('gamepad2', lucide.LucideIcons.gamepad2),
  LucideIconOption('music2', lucide.LucideIcons.music2),
  LucideIconOption('dog', lucide.LucideIcons.dog),
  LucideIconOption('bath', lucide.LucideIcons.bath),
  LucideIconOption('leaf', lucide.LucideIcons.leaf),
  LucideIconOption('sun', lucide.LucideIcons.sun),
];

const List<Color> _iconColors = [
  Color(0xFF0F9D78),
  Color(0xFF8B5CF6),
  Color(0xFFF97316),
  Color(0xFF2563EB),
  Color(0xFFDB2777),
  Color(0xFFCA8A04),
  Color(0xFF0891B2),
  Color(0xFFDC4C3E),
];

const Map<String, String> _legacyIconNames = {
  'emoji_events': 'trophy',
  'military_tech': 'medal',
  'local_fire_department': 'flame',
  'flash_on': 'zap',
  'schedule': 'clock3',
  'clock': 'clock3',
  'reloj': 'clock3',
  'calendar_month': 'calendarDays',
  'calendar_today': 'calendarDays',
  'task_alt': 'circleCheck',
  'check_circle': 'circleCheck',
  'check': 'circleCheck',
  'checklist': 'listChecks',
  'favorite': 'heart',
  'corazon': 'heart',
  'school': 'graduationCap',
  'birrete': 'graduationCap',
  'menu_book': 'bookOpen',
  'libro': 'bookOpen',
  'groups': 'usersRound',
  'persona': 'userRound',
  'person': 'userRound',
  'home': 'house',
  'casita': 'house',
  'key': 'keyRound',
  'llave': 'keyRound',
  'park': 'sprout',
  'planta': 'sprout',
  'cleaning_services': 'brush',
  'broom': 'brush',
  'escoba': 'brush',
  'trapeo': 'brush',
  'restaurant': 'chefHat',
  'chef_hat': 'chefHat',
  'olla': 'chefHat',
  'inventory_2': 'package',
  'estrella': 'star',
  'regalo': 'gift',
  'bandera': 'flag',
  'apreton': 'handshake',
  'etiqueta': 'tag',
  'esponja': 'bubbles',
  'platos': 'utensils',
  'lavadora': 'washingMachine',
  'peinadora': 'scissors',
  'computadora': 'laptop',
  'basura': 'trash2',
  'mochila': 'shoppingBag',
  'balon': 'volleyball',
};

String canonicalLucideIconName(String savedName) {
  final normalized = savedName.trim().toLowerCase();
  if (normalized.isEmpty) return '';

  final legacyName = _legacyIconNames[normalized];
  if (legacyName != null) return legacyName;

  for (final option in lucideIconLibrary) {
    if (option.name.toLowerCase() == normalized) return option.name;
  }
  return 'trophy';
}

IconData lucideIconData(String savedName, {IconData? fallback}) {
  final name = canonicalLucideIconName(savedName);
  for (final option in lucideIconLibrary) {
    if (option.name == name) return option.icon;
  }
  return fallback ?? lucide.LucideIcons.trophy;
}

Color lucideIconColor(String savedName, {Color? fallback}) {
  final name = canonicalLucideIconName(savedName);
  for (var index = 0; index < lucideIconLibrary.length; index++) {
    if (lucideIconLibrary[index].name == name) {
      return _iconColors[index % _iconColors.length];
    }
  }
  return fallback ?? _iconColors[0];
}

class LucideIconSelector extends StatelessWidget {
  final String selectedIcon;
  final ValueChanged<String> onSelected;
  final bool showAuto;
  final IconData autoIcon;

  const LucideIconSelector({
    super.key,
    required this.selectedIcon,
    required this.onSelected,
    this.showAuto = false,
    this.autoIcon = lucide.LucideIcons.sparkles,
  });

  @override
  Widget build(BuildContext context) {
    final selectedName = canonicalLucideIconName(selectedIcon);
    final autoSelected = showAuto && selectedIcon.trim().isEmpty;
    final selectedColor = autoSelected
        ? const Color(0xFF8B5CF6)
        : lucideIconColor(selectedIcon);

    return Column(
      children: [
        Container(
          width: 60,
          height: 60,
          decoration: BoxDecoration(
            color: selectedColor.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Icon(
            autoSelected ? autoIcon : lucideIconData(selectedName),
            size: 32,
            color: selectedColor,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            if (showAuto)
              _IconOptionButton(
                name: 'Auto',
                icon: autoIcon,
                color: const Color(0xFF8B5CF6),
                selected: autoSelected,
                onTap: () => onSelected(''),
              ),
            for (var index = 0; index < lucideIconLibrary.length; index++)
              _IconOptionButton(
                name: lucideIconLibrary[index].name,
                icon: lucideIconLibrary[index].icon,
                color: _iconColors[index % _iconColors.length],
                selected: selectedName == lucideIconLibrary[index].name,
                onTap: () => onSelected(lucideIconLibrary[index].name),
              ),
          ],
        ),
      ],
    );
  }
}

class _IconOptionButton extends StatelessWidget {
  final String name;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _IconOptionButton({
    required this.name,
    required this.icon,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: name,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: selected
                  ? color.withValues(alpha: 0.14)
                  : Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected
                    ? color
                    : Theme.of(context).dividerColor.withValues(alpha: 0.4),
                width: selected ? 2 : 1,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: name == 'Auto' ? 20 : 24, color: color),
                if (name == 'Auto')
                  Text(
                    name,
                    style: TextStyle(
                      fontSize: 8,
                      fontWeight: FontWeight.w800,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
