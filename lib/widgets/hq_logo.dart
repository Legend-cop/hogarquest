import 'package:flutter/material.dart';

/// Icono oficial de HogarQuest como widget reutilizable.
class HqLogo extends StatelessWidget {
  const HqLogo({super.key, this.size = 40});

  /// Lado del icono en píxeles.
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * 0.22),
    child: Image.asset(
      'assets/branding/hogarquest_app_icon_1024.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
    ),
  );
}
