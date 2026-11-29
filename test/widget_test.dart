import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:wms_mobile/core/constants/app_strings.dart';
import 'package:wms_mobile/main.dart';

void main() {
  testWidgets('TULSI SPARE app boots with expected title', (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: WmsApp()));
    await tester.pump();
    expect(AppStrings.appName, 'TULSI SPARE');
  });
}
