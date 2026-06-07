import 'package:flutter_test/flutter_test.dart';
import 'package:echolens/main.dart';

void main() {
  testWidgets('App renders EchoLensApp', (WidgetTester tester) async {
    await tester.pumpWidget(const EchoLensApp());
    expect(find.text('EchoLens'), findsOneWidget);
  });
}
