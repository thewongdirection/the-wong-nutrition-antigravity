// Log screen, kept in a file of its own: a live answer that repeats a product.
// A failure here can leave the widget tree in a broken state, which would
// make every later test in the same file fail for no reason of its own.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

import 'support.dart';

const _tall = Size(412, 2600);

NutritionStore _store({http.Client? foodClient}) {
  final store = localStore(foodClient: foodClient);
  addTearDown(store.dispose);
  return store;
}

Future<void> _openLog(WidgetTester tester, NutritionStore store) async {
  await pumpApp(tester, store, size: _tall);
  await openTab(tester, 'Log');
  await tester.tap(find.widgetWithText(ChoiceChip, 'Lunch'));
  await tester.pumpAndSettle();
}

Finder get _search => find.byType(TextField).first;

Future<void> _type(WidgetTester tester, String query) async {
  await tester.enterText(_search, query);
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
}

http.Response _products(List<Map<String, dynamic>> products) => http.Response(
  jsonEncode({'products': products}),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

List<Map<String, dynamic>> _six(String prefix) => [
  for (var i = 0; i < 6; i++) offProduct(code: '9000000$i', name: '$prefix $i'),
];

void main() {
  // BUG: result rows are keyed by the food's id. Two live products with
  // the same barcode in one answer get the same id, and the list throws
  // "Duplicate keys found", replacing the results with an error.
  testWidgets('an answer that repeats a product does not break the list', (tester) async {
    final store = _store(
      foodClient: MockClient(
        (_) async => _products([
          ..._six('Remote Milo'),
          offProduct(code: '90000000', name: 'Remote Milo 0 again'),
        ]),
      ),
    );
    await _openLog(tester, store);
    await tester.tap(find.text('Global / Barcode'));
    await tester.pumpAndSettle();
    await _type(tester, 'milo');
    expect(tester.takeException(), isNull);
    expect(find.text('Remote Milo 1'), findsOneWidget);
  });
}
