import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hogarquest/widgets/color_avatar_picker.dart';
import 'package:hogarquest/widgets/user_avatar.dart';

void main() {
  testWidgets(
    'new avatar colors are selectable and resolve to palette colors',
    (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ColorAvatarPicker(controller: controller),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Azul marino'));
      expect(controller.text, 'azul_marino');
      expect(UserAvatar.colorPorClave(controller.text), isNotNull);
    },
  );
}
