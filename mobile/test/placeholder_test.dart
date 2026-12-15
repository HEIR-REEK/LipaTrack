import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lipatrack_mobile/features/shell/placeholder_screen.dart';

void main() {
  testWidgets('placeholder explains the upcoming module', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: PlaceholderScreen(
          title: 'Customers',
          icon: Icons.people_outline,
          description: 'Customer profiles and history.',
          upcoming: ['Add and edit customers'],
        ),
      ),
    );
    expect(find.text('Customers'), findsOneWidget);
    expect(find.text('Coming next'), findsOneWidget);
    expect(find.text('Add and edit customers'), findsOneWidget);
  });
}
