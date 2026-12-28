// The "Past data found" sheet: what it says, both choices, the gate on the
// destructive one, and its layout on a narrow phone with large text.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/backup/account_reset_service.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/device_settings.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';
import 'package:the_wong_nutrition/theme/app_theme.dart';
import 'package:the_wong_nutrition/widgets/past_data_sheet.dart';

import '../health/health_write_service_test.dart' show FakeHealthWriter;
import '../regression/support.dart' as app;
import 'support.dart';

const _local = 'local';

class _Device {
  _Device({String? token = 'token-1'}) : auth = FakeDriveAuth(token: token) {
    store = NutritionStore(
      enableFirebase: false,
      driveAuth: auth,
      driveClient: drive,
      healthWriter: FakeHealthWriter(),
      settingsStore: storage,
    );
    addTearDown(store.dispose);
  }

  final FakeDriveAuth auth;
  final FakeDrive drive = FakeDrive();
  final MemorySettingsStore storage = MemorySettingsStore();
  late final NutritionStore store;

  /// Two meals, a day of water and a saved food in the account.
  Future<void> addRecords() async {
    await store.logFood(food: app.sampleFood(), mealType: MealType.lunch);
    await store.logFood(food: app.sampleFood(name: 'Second Bowl'), mealType: MealType.dinner);
    await store.addWater(500);
    await store.saveCustomFood(app.sampleFood(id: 'bar', name: 'Oat Bar'));
  }

  /// A Drive backup with three meals the account lacks.
  void putBackup() => drive.put(
    DriveBackupFile.latestName,
    BackupCodec.encode(sampleSnapshot(
      meals: [
        for (var i = 1; i <= 3; i++) sampleMeal('$i', owner: _local, dateKey: '2026-11-0$i'),
      ],
    )),
  );
}

/// Shows the sheet from a bare page, as the Profile entry does.
Future<void> _open(
  WidgetTester tester,
  NutritionStore store, {
  Size size = const Size(412, 915),
  double textScale = 1.0,
  Brightness brightness = Brightness.dark,
  bool reduceMotion = false,
  bool settle = true,
}) async {
  app.setWindow(tester, size);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  if (reduceMotion) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  await tester.pumpWidget(
    MaterialApp(
      theme: brightness == Brightness.dark
          ? AppTheme.dark(useGoogleFonts: false)
          : AppTheme.light(useGoogleFonts: false),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPastDataSheet(context, store),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }
}

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

FilledButton _deleteButton(WidgetTester tester) =>
    tester.widget(find.widgetWithText(FilledButton, 'Delete and start fresh'));

void main() {
  testWidgets('says what the account and its Drive backup hold', (tester) async {
    final device = _Device();
    await device.addRecords();
    device.putBackup();
    await _open(tester, device.store);

    expect(find.text('Past data found'), findsOneWidget);
    expect(find.text('In your account'), findsOneWidget);
    expect(find.text('2 meals'), findsOneWidget);
    expect(find.text('1 day of water'), findsOneWidget);
    expect(find.text('1 saved food'), findsOneWidget);
    expect(find.text('In your Google Drive backup'), findsOneWidget);
    expect(find.textContaining('Backup made 2'), findsOneWidget);
    expect(find.text('3 meals'), findsOneWidget);
    expect(find.text('Dated from 1 Nov to 3 Nov.'), findsOneWidget);
    expect(
      find.text(
        '3 records in it are missing from your account, or newer than your account\'s copy.',
      ),
      findsOneWidget,
    );
    expect(find.text('Restore past data'), findsOneWidget);
    expect(find.text('Not now'), findsOneWidget);
    expect(find.text('Start fresh'), findsOneWidget);
    expect(app.takeAllExceptions(tester), isEmpty);
  });

  testWidgets('the destructive choice is set apart and never the primary button', (tester) async {
    final device = _Device();
    await device.addRecords();
    await _open(tester, device.store, brightness: Brightness.light);
    final colors = tester.element(find.text('Start fresh')).colors;

    expect(find.widgetWithText(FilledButton, 'Restore past data'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Start fresh'), findsNothing);
    final startFresh = find.ancestor(
      of: find.text('Start fresh'),
      matching: find.bySubtype<OutlinedButton>(),
    );
    final style = tester.widget<OutlinedButton>(startFresh).style!;
    expect(style.foregroundColor!.resolve({}), colors.danger);
    expect(style.side!.resolve({})!.color, colors.danger);
    // Below the other two, after a divider and a warning line.
    final restoreY = tester.getTopLeft(find.text('Restore past data')).dy;
    final notNowY = tester.getTopLeft(find.text('Not now')).dy;
    final dividerY = tester.getTopLeft(find.byType(Divider)).dy;
    final startFreshY = tester.getTopLeft(find.text('Start fresh')).dy;
    expect(restoreY < notNowY && notNowY < dividerY && dividerY < startFreshY, isTrue);
    expect(
      find.text('Or delete everything and begin again. This cannot be undone.'),
      findsOneWidget,
    );
  });

  testWidgets('Restore past data keeps the account and brings in the backup', (tester) async {
    final device = _Device();
    await device.addRecords();
    device.putBackup();
    await _open(tester, device.store);
    await _tap(tester, 'Restore past data');

    expect(
      find.text('Restored 3 records. Everything your account already had is kept.'),
      findsOneWidget,
    );
    expect(device.store.allMeals, hasLength(5));
    expect(await _choice(device), 'restored');
    await _tap(tester, 'Done');
    expect(find.text('Past data found'), findsNothing);
  });

  testWidgets('with nothing in Drive to bring in, Restore only confirms', (tester) async {
    final device = _Device();
    await device.addRecords();
    await _open(tester, device.store);
    expect(find.text('No backup with records was found.'), findsOneWidget);
    await _tap(tester, 'Restore past data');
    expect(
      find.text(
        'Your account\'s records are kept. There was nothing to bring in from Google Drive.',
      ),
      findsOneWidget,
    );
    expect(device.store.allMeals, hasLength(2));
    expect(await _choice(device), 'restored');
  });

  testWidgets('Not now closes and changes nothing', (tester) async {
    final device = _Device();
    await device.addRecords();
    device.putBackup();
    final files = Map.of(device.drive.files);
    await _open(tester, device.store);
    await _tap(tester, 'Not now');
    expect(find.text('Past data found'), findsNothing);
    expect(device.store.allMeals, hasLength(2));
    expect(device.drive.files, files);
    expect(await _choice(device), '');
  });

  testWidgets('Start fresh lists what goes and waits for a deliberate confirmation', (
    tester,
  ) async {
    final device = _Device();
    await device.addRecords();
    device.putBackup();
    await _open(tester, device.store);
    await _tap(tester, 'Start fresh');

    expect(find.text('Delete everything and start fresh?'), findsOneWidget);
    expect(find.text('Permanently removed from your Google account'), findsOneWidget);
    expect(find.text('2 meals'), findsOneWidget);
    expect(find.text('1 day of water'), findsOneWidget);
    expect(find.text('1 saved food'), findsOneWidget);
    expect(find.text('Permanently removed from Google Drive'), findsOneWidget);
    expect(find.textContaining('with 3 records. It is replaced with an empty one.'), findsOneWidget);
    expect(find.textContaining('First, a safety copy of everything is saved'), findsOneWidget);
    expect(find.text('Delete without a safety copy'), findsNothing);

    // Nothing has changed yet, and the button is off until the box is ticked.
    expect(_deleteButton(tester).onPressed, isNull);
    expect(device.store.allMeals, hasLength(2));
    expect(device.drive.names, [DriveBackupFile.latestName]);
    final colors = tester.element(find.text('Delete and start fresh')).colors;
    expect(_deleteButton(tester).style!.backgroundColor!.resolve({}), colors.danger);

    await _tap(tester, 'I understand this cannot be undone');
    expect(_deleteButton(tester).onPressed, isNotNull);
    await _tap(tester, 'Delete and start fresh');

    expect(find.text('Done'), findsWidgets);
    expect(find.textContaining('Everything was deleted. You are starting fresh.'), findsOneWidget);
    expect(find.textContaining('A safety copy named nutrition-backup-before-reset-'), findsOneWidget);
    expect(find.textContaining('The backup in Google Drive was replaced.'), findsOneWidget);
    expect(device.store.allMeals, isEmpty);
    expect(device.store.savedFoods, isEmpty);
    expect(device.store.selectedDayWaterMl, 0);
    expect(await _choice(device), 'startedFresh');
  });

  testWidgets('Go back from the confirmation changes nothing and clears the tick', (tester) async {
    final device = _Device();
    await device.addRecords();
    await _open(tester, device.store);
    await _tap(tester, 'Start fresh');
    await _tap(tester, 'I understand this cannot be undone');
    await _tap(tester, 'Go back');
    expect(find.text('Past data found'), findsOneWidget);
    expect(device.store.allMeals, hasLength(2));
    await _tap(tester, 'Start fresh');
    expect(_deleteButton(tester).onPressed, isNull);
  });

  testWidgets('without Google Drive it says so and needs a second tick', (tester) async {
    final device = _Device(token: null);
    await device.addRecords();
    await _open(tester, device.store);
    expect(
      find.text('Google Drive was not checked, because it is not connected.'),
      findsOneWidget,
    );
    await _tap(tester, 'Start fresh');
    expect(
      find.text('Google Drive is not connected, so no safety copy can be saved first.'),
      findsOneWidget,
    );
    expect(find.text('Reconnect Google Drive'), findsOneWidget);

    await _tap(tester, 'I understand this cannot be undone');
    expect(_deleteButton(tester).onPressed, isNull, reason: 'the second tick is missing');
    await _tap(tester, 'Delete without a safety copy');
    expect(_deleteButton(tester).onPressed, isNotNull);
    await _tap(tester, 'Delete and start fresh');

    expect(find.textContaining('No safety copy was saved.'), findsOneWidget);
    expect(find.textContaining('Google Drive is not connected, so a backup there'), findsOneWidget);
    expect(device.store.allMeals, isEmpty);
    expect(device.drive.calls, isEmpty);
  });

  testWidgets('Reconnect on the confirmation brings the safety copy back', (tester) async {
    final device = _Device(token: null);
    await device.addRecords();
    await _open(tester, device.store);
    await _tap(tester, 'Start fresh');
    await _tap(tester, 'Reconnect Google Drive');
    expect(device.auth.reconnects, 1);
    expect(find.text('Delete everything and start fresh?'), findsOneWidget);
    expect(find.textContaining('First, a safety copy of everything is saved'), findsOneWidget);
    expect(find.text('Delete without a safety copy'), findsNothing);
  });

  testWidgets('a safety copy that fails deletes nothing and offers a way on', (tester) async {
    final device = _Device();
    await device.addRecords();
    await _open(tester, device.store);
    await _tap(tester, 'Start fresh');
    await _tap(tester, 'I understand this cannot be undone');
    device.drive.failNext['upload'] = DriveFailure.offline;
    await _tap(tester, 'Delete and start fresh');

    expect(find.text('Delete everything and start fresh?'), findsOneWidget);
    expect(
      find.text(
        'The safety copy could not be saved, so nothing was deleted. '
        'No connection. Try again when you are online.',
      ),
      findsOneWidget,
    );
    expect(device.store.allMeals, hasLength(2));
    expect(_deleteButton(tester).onPressed, isNull);
    expect(find.text('Delete without a safety copy'), findsOneWidget);
  });

  testWidgets('an account with nothing anywhere is told so and offered no choice', (tester) async {
    final device = _Device();
    await _open(tester, device.store);
    expect(find.text('No past data found'), findsOneWidget);
    expect(find.text('Nothing saved yet.'), findsOneWidget);
    expect(find.text('Restore past data'), findsNothing);
    expect(find.text('Start fresh'), findsNothing);
    expect(find.text('Close'), findsOneWidget);
  });

  testWidgets('while looking it says so; with reduced motion there is no spinner', (tester) async {
    final device = _Device();
    device.putBackup();
    device.drive.gate = Completer<void>();
    await _open(tester, device.store, reduceMotion: true, settle: false);
    expect(find.text('Looking for past data in your Google account…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    device.drive.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Past data found'), findsOneWidget);
  });

  testWidgets('headings and outcomes are announced to screen readers', (tester) async {
    final handle = tester.ensureSemantics();
    final device = _Device();
    await device.addRecords();
    await _open(tester, device.store);
    for (final heading in ['Past data found', 'In your account', 'In your Google Drive backup']) {
      expect(
        tester.getSemantics(find.text(heading)),
        isSemantics(isHeader: true, label: heading),
        reason: heading,
      );
    }
    await _tap(tester, 'Start fresh');
    expect(find.bySemanticsLabel('I understand this cannot be undone'), findsOneWidget);
    handle.dispose();
  });

  for (final brightness in Brightness.values) {
    testWidgets('fits 320 dp at twice the text size (${brightness.name})', (tester) async {
      final device = _Device(token: null);
      await device.addRecords();
      await _open(
        tester,
        device.store,
        size: const Size(320, 640),
        textScale: 2.0,
        brightness: brightness,
      );
      expect(app.takeAllExceptions(tester), isEmpty);
      for (final label in ['Restore past data', 'Not now', 'Start fresh', 'Reconnect Google Drive']) {
        final button = find.ancestor(of: find.text(label), matching: find.bySubtype<ButtonStyleButton>());
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48), reason: label);
        expect(tester.getSize(button).width, lessThanOrEqualTo(320), reason: label);
      }

      await _tap(tester, 'Start fresh');
      expect(app.takeAllExceptions(tester), isEmpty);
      for (final label in ['I understand this cannot be undone', 'Delete without a safety copy']) {
        final tile = find.widgetWithText(CheckboxListTile, label);
        expect(tester.getSize(tile).height, greaterThanOrEqualTo(48), reason: label);
      }
      for (final label in ['Delete and start fresh', 'Go back', 'Reconnect Google Drive']) {
        final button = find.ancestor(of: find.text(label), matching: find.bySubtype<ButtonStyleButton>());
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48), reason: label);
      }
      await _tap(tester, 'I understand this cannot be undone');
      await _tap(tester, 'Delete without a safety copy');
      await _tap(tester, 'Delete and start fresh');
      expect(find.textContaining('Everything was deleted.'), findsOneWidget);
      expect(app.takeAllExceptions(tester), isEmpty);
    });
  }

  group('in the app', () {
    testWidgets('a sign-in check that finds past data opens the sheet once', (tester) async {
      final device = _Device();
      await device.addRecords();
      await app.pumpApp(tester, device.store);
      await device.store.checkForPastData();
      await tester.pumpAndSettle();
      expect(find.text('Past data found'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(device.store.pastData.pending.value, isNull);
      await _tap(tester, 'Not now');

      // Not now is not remembered: the next sign-in asks again.
      await device.store.checkForPastData();
      await tester.pumpAndSettle();
      expect(find.text('Past data found'), findsOneWidget);
    });

    testWidgets('an account with no past data sees nothing after sign-in', (tester) async {
      final device = _Device();
      await app.pumpApp(tester, device.store);
      await device.store.checkForPastData();
      await tester.pumpAndSettle();
      expect(find.byType(PastDataSheet), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('Profile has an entry that opens the same sheet on demand', (tester) async {
      final device = _Device();
      await device.addRecords();
      await device.store.pastData.restorePastData((await device.store.pastData.look())!);
      await app.pumpApp(tester, device.store, size: const Size(412, 4400));
      await app.openTab(tester, 'Profile');
      expect(
        find.textContaining('See what your account and its Drive backup hold'),
        findsOneWidget,
      );
      final entry = find.widgetWithText(ListTile, 'Past data in your Google account');
      expect(tester.getSize(entry).height, greaterThanOrEqualTo(48));
      await tester.tap(entry);
      await tester.pumpAndSettle();
      expect(find.text('Past data found'), findsOneWidget);
      expect(find.text('Start fresh'), findsOneWidget);
    });
  });

  group('how Start fresh ended, in words', () {
    test('a failure while deleting says how far it got', () {
      expect(
        describeResetOutcome(const ResetOutcome(
          ResetEnd.failed,
          failedStep: ResetStep.deleting,
          deleted: 3,
          total: 8,
          safetyCopy: SafetyCopyState.saved,
          safetyCopyName: 'nutrition-backup-before-reset-20261228T101500Z.json',
        )),
        'Start fresh stopped after deleting 3 of 8 records. Run it again to continue. '
        'A safety copy named nutrition-backup-before-reset-20261228T101500Z.json is in the '
        'folder The Wong Nutrition in your Google Drive.',
      );
    });

    test('a sign-out, a backup that was not replaced, and records still loading', () {
      expect(
        describeResetOutcome(const ResetOutcome(ResetEnd.cancelled, deleted: 1, total: 8)),
        'Start fresh stopped because the account signed out. 1 of 8 records were deleted. '
        'Nothing more was changed.',
      );
      expect(
        describeResetOutcome(const ResetOutcome(
          ResetEnd.failed,
          failedStep: ResetStep.backup,
          deleted: 8,
          total: 8,
          safetyCopy: SafetyCopyState.nothingToSave,
        )),
        'Your records were deleted, but the backup in Google Drive could not be replaced, '
        'so it still holds the old ones. Run Start fresh again to finish.',
      );
      expect(
        describeResetOutcome(const ResetOutcome(ResetEnd.notLoaded)),
        'Your records have not finished loading, so nothing was changed. Try again in a moment.',
      );
    });

    test('Health Connect is mentioned only when its switch was on', () {
      String text(HealthCleanup health) => describeResetOutcome(ResetOutcome(
        ResetEnd.completed,
        safetyCopy: SafetyCopyState.nothingToSave,
        health: health,
      ));
      expect(text(HealthCleanup.off), 'Everything was deleted. You are starting fresh.');
      expect(text(HealthCleanup.removed), endsWith('The Health Connect records were removed too.'));
      expect(text(HealthCleanup.incomplete), contains('did not accept every removal'));
    });
  });
}

Future<String> _choice(_Device device) => DeviceSettings(device.storage).pastDataChoice(_local);
