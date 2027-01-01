import 'package:flutter_test/flutter_test.dart';
import 'package:iraqi_accounting_system/main.dart';

void main() {
  testWidgets('dashboard loads in Arabic', (WidgetTester tester) async {
    await tester.pumpWidget(const AccountingApp());
    expect(find.text('نظام المحاسبة والإدارة'), findsOneWidget);
    expect(find.text('لوحة التحكم'), findsOneWidget);
  });
}
