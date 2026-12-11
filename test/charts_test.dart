import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hogarquest/widgets/charts.dart';

void main() {
  final data = List.generate(
    7,
    (index) => (DateTime(2026, 12, 6 + index), index),
  );

  testWidgets('responsive weekly chart uses the available width', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 700,
            child: BarChart(data: data, expandToFit: true),
          ),
        ),
      ),
    );

    final content = tester.widget<SizedBox>(
      find
          .descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byWidgetPredicate(
              (widget) => widget is SizedBox && widget.width != null,
            ),
          )
          .first,
    );
    expect(content.width, 700);
  });

  testWidgets('chart keeps its fixed slots unless asked to expand', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 700, child: BarChart(data: data)),
        ),
      ),
    );

    final content = tester.widget<SizedBox>(
      find
          .descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byWidgetPredicate(
              (widget) => widget is SizedBox && widget.width != null,
            ),
          )
          .first,
    );
    expect(content.width, 308);
  });
}
