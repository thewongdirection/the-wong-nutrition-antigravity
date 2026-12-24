// A small check of the new Profile card and restore sheet: that they lay
// out on a narrow phone with large text, and that the sheet's main path
// works. The fuller widget suite is written separately.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/health/health_writer.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

import 'package:the_wong_nutrition/theme/app_theme.dart';
import 'package:the_wong_nutrition/widgets/google_health_backup_card.dart';

import '../health/health_write_service_test.dart' show FakeHealthWriter;
import '../regression/support.dart' as app;
import 'support.dart';

NutritionStore _store({FakeDrive? drive, FakeDriveAuth? auth, FakeHealthWriter? health}) {
  final store = NutritionStore(
    enableFirebase: false,
    driveAuth: auth ?? FakeDriveAuth(token: 'token-1'),
    driveClient: drive ?? FakeDrive(),
    healthWriter: health ?? FakeHealthWriter(),
    settingsStore: MemorySettingsStore(),
  );
  addTearDown(store.dispose);
  return store;
}

Future<void> _openProfile(
  WidgetTester tester,
  NutritionStore store, {
  Size size = const Size(412, 4400),
  double textScale = 1.0,
  bool reduceMotion = false,
}) async {
  await app.pumpApp(tester, store, size: size, textScale: textScale, reduceMotion: reduceMotion);
  await app.openTab(tester, 'Profile');
}

void main() {
  testWidgets('the card shows both switches off and a plain status', (tester) async {
    await _openProfile(tester, _store());
    expect(find.text('Google Health and backup'), findsOneWidget);
    final switches = tester.widgetList<SwitchListTile>(
      find.descendant(
        of: find.ancestor(
          of: find.text('Google Health and backup'),
          matching: find.byType(Card),
        ),
        matching: find.byType(SwitchListTile),
      ),
    );
    expect(switches.map((s) => s.value), [false, false]);
    expect(find.text('Backup is off.'), findsOneWidget);
    expect(find.text('Reconnect Google Drive'), findsNothing);
  });

  testWidgets('lays out at 320 dp wide with text at twice its size', (tester) async {
    // The card by itself: other Profile cards are outside this change.
    final store = _store(auth: FakeDriveAuth());
    await store.backup.setEnabled(true);
    app.setWindow(tester, const Size(320, 1400));
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(useGoogleFonts: false),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: GoogleHealthBackupCard(store: store),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(app.takeAllExceptions(tester), isEmpty);
    for (final label in ['Back up now', 'Restore from Google Drive']) {
      final button = find.ancestor(of: find.text(label), matching: find.byType(OutlinedButton));
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48), reason: label);
    }
    final reconnect = find.widgetWithText(FilledButton, 'Reconnect Google Drive');
    expect(tester.getSize(reconnect).height, greaterThanOrEqualTo(48));
    for (final title in ['Write meals and water to Health Connect', 'Back up to Google Drive']) {
      expect(
        tester.getSize(find.widgetWithText(SwitchListTile, title)).height,
        greaterThanOrEqualTo(48),
        reason: title,
      );
    }
  });

  testWidgets('the status line is announced to screen readers', (tester) async {
    final handle = tester.ensureSemantics();
    await _openProfile(tester, _store());
    expect(find.bySemanticsLabel('Backup status: Backup is off.'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('a declined Health Connect permission leaves the switch off', (tester) async {
    final health = FakeHealthWriter(access: HealthWriteAccess.denied);
    final store = _store(health: health);
    await _openProfile(tester, store);
    await tester.tap(find.text('Write meals and water to Health Connect'));
    await tester.pumpAndSettle();
    expect(store.healthWrite.enabled, isFalse);
    expect(find.textContaining('permission was not given'), findsOneWidget);
  });

  testWidgets('where there is no Health Connect the switch is disabled and says why', (
    tester,
  ) async {
    await _openProfile(tester, _store(health: FakeHealthWriter(supported: false)));
    expect(find.text('Health Connect is Android only.'), findsOneWidget);
    final tile = tester.widget<SwitchListTile>(
      find.widgetWithText(SwitchListTile, 'Write meals and water to Health Connect'),
    );
    expect(tile.onChanged, isNull);
  });

  testWidgets('without a token the card offers Reconnect, and it works', (tester) async {
    final auth = FakeDriveAuth();
    final store = _store(auth: auth);
    await _openProfile(tester, store);
    await tester.tap(find.text('Back up to Google Drive'));
    await tester.pumpAndSettle();
    expect(find.text('Reconnect Google Drive to back up.'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Reconnect Google Drive'));
    await tester.pumpAndSettle();
    expect(auth.reconnects, 1);
    expect(find.widgetWithText(FilledButton, 'Reconnect Google Drive'), findsNothing);
    // Let the backup the reconnect scheduled run, so no timer is left over.
    await tester.pump(const Duration(seconds: 21));
    await tester.pumpAndSettle();
  });

  testWidgets('Back up now writes a backup and says when', (tester) async {
    final drive = FakeDrive();
    final store = _store(drive: drive);
    await store.logFood(food: app.sampleFood(), mealType: MealType.lunch);
    await _openProfile(tester, store);
    await tester.tap(find.text('Back up to Google Drive'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Back up now'));
    await tester.pumpAndSettle();
    expect(drive.names, contains('nutrition-backup.json'));
    expect(find.textContaining('Last backed up'), findsOneWidget);
  });

  testWidgets('the restore sheet lists what was found and restores it', (tester) async {
    final drive = FakeDrive();
    final source = _store(drive: drive);
    await source.logFood(food: app.sampleFood(), mealType: MealType.lunch);
    await source.addWater(500);
    await source.backup.setEnabled(true);
    expect(await source.backup.backUpNow(), isTrue);

    final store = _store(drive: drive);
    await _openProfile(tester, store, reduceMotion: true);
    await tester.tap(find.text('Restore from Google Drive'));
    await tester.pumpAndSettle();
    expect(find.text('1 meal'), findsOneWidget);
    expect(find.text('1 day of water'), findsOneWidget);
    expect(find.text('Not now'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
    await tester.pumpAndSettle();
    expect(find.text('Restored 2 records.'), findsOneWidget);
    expect(store.allMeals, hasLength(1));
    expect(store.selectedDayWaterMl, 500);
  });

  testWidgets('a damaged backup says nothing was changed', (tester) async {
    final drive = FakeDrive()..put('nutrition-backup.json', '{"broken":');
    final store = _store(drive: drive);
    await _openProfile(tester, store);
    await tester.tap(find.text('Restore from Google Drive'));
    await tester.pumpAndSettle();
    expect(find.text('The backup could not be read, nothing was changed.'), findsOneWidget);
    expect(find.text('Restore'), findsNothing);
  });
}
