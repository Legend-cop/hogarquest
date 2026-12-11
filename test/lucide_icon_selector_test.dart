import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hogarquest/widgets/lucide_icon_selector.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart' as lucide;

void main() {
  test('icon library contains 50 unique options', () {
    expect(lucideIconLibrary, hasLength(50));
    expect(
      lucideIconLibrary.map((option) => option.name).toSet(),
      hasLength(50),
    );
  });

  test('legacy saved icons resolve to their Lucide equivalents', () {
    expect(lucideIconData('emoji_events'), lucide.LucideIcons.trophy);
    expect(lucideIconData('cleaning_services'), lucide.LucideIcons.brush);
    expect(lucideIconData('casita'), lucide.LucideIcons.house);
  });

  testWidgets('selector includes Auto and reports the chosen icon', (
    tester,
  ) async {
    var selected = '';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LucideIconSelector(
              selectedIcon: selected,
              showAuto: true,
              onSelected: (value) => selected = value,
            ),
          ),
        ),
      ),
    );

    expect(find.byTooltip('Auto'), findsOneWidget);
    await tester.tap(find.byTooltip('house'));
    expect(selected, 'house');
  });
}
