import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pos_ims_crm/app.dart';
import 'package:pos_ims_crm/core/database/app_database.dart';
import 'package:pos_ims_crm/core/database/database_provider.dart';

void main() {
  testWidgets('App shows LoginScreen and signs in to Dashboard', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final db = AppDatabase.inMemory();
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const PosImsCrmApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Administrator Sign In'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(1), 'admin123');
    await tester.tap(find.text('Sign In to Workspace'));
    await tester.pumpAndSettle();

    expect(find.text('Business Dashboard'), findsOneWidget);
    expect(find.text("Today's Sales"), findsOneWidget);
  });
}
