import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nfcc_mobile/models/conectr_log.dart';
import 'package:nfcc_mobile/services/conectr_service.dart';
import 'package:nfcc_mobile/ui/screens/conectr_log_editor_screen.dart';
import 'package:nfcc_mobile/ui/theme/app_theme.dart';
import 'package:nfcc_mobile/utils/conectr_templates.dart';

void main() {
  const status = ConectrStatus(
    available: true,
    installed: true,
    xpencInstalled: true,
    xpencSharing: true,
    xpencCanSuggest: true,
    accounts: [XpencAccount(2, 'Cash', 'cash', 'INR')],
    categories: [XpencCategory(20, 'Tea', 'expense', null)],
    fitnsInstalled: true,
    fitnsSharing: true,
  );

  /// Opens the editor from a button and returns what it pops with.
  Future<ConectrLog?> Function() open(WidgetTester tester,
      {LogTemplate? template}) {
    ConectrLog? popped;
    return () async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.dark,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              popped = await Navigator.push<ConectrLog>(
                context,
                MaterialPageRoute(
                  builder: (_) => ConectrLogEditorScreen(
                      status: status, template: template),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return popped;
    };
  }

  testWidgets('a template opens filled in and saves as it is',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    ConectrLog? saved;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.dark,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            saved = await Navigator.push<ConectrLog>(
              context,
              MaterialPageRoute(
                builder: (_) => ConectrLogEditorScreen(
                    status: status, template: LogTemplate.all.first),
              ),
            );
          },
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('New CONECTR log'), findsOneWidget);
    expect(find.text('Money in XPENC'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(saved, isNotNull);
    expect(saved!.name, 'Chai');
    expect(saved!.expense!.amountMinor, 1500);
    expect(saved!.expense!.accountId, 2);
    expect(saved!.expense!.categoryId, 20);
    expect(saved!.food!.kcal, 100);
    expect(saved!.waterMl, isNull);
  });

  testWidgets('nothing turned on: it says what to do and stays open',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

    await open(tester)();
    await tester.enterText(find.byType(TextField).first, 'Gym');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Turn on at least one of expense, food or water.'),
        findsOneWidget);
    expect(find.text('New CONECTR log'), findsOneWidget);
  });
}
