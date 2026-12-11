import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hogarquest/widgets/insignia_tarjeta.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart' as lucide;

void main() {
  testWidgets('earned badge uses its Lucide icon without a lock', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: InsigniaTarjeta(
            icono: 'park',
            nombre: 'Primer paso',
            lograda: true,
          ),
        ),
      ),
    );

    expect(find.byIcon(lucide.LucideIcons.sprout), findsOneWidget);
    expect(find.byIcon(lucide.LucideIcons.lockKeyhole), findsNothing);
  });

  testWidgets('locked badge uses its Lucide icon and displays a lock', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: InsigniaTarjeta(
            icono: 'restaurant',
            nombre: 'Chef veloz',
            lograda: false,
          ),
        ),
      ),
    );

    expect(find.byIcon(lucide.LucideIcons.chefHat), findsOneWidget);
    expect(find.byIcon(lucide.LucideIcons.lockKeyhole), findsOneWidget);
  });
}
