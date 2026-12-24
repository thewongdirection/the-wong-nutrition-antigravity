// The Profile card, the restore sheet and Today's calorie figures on a
// 320 dp wide phone with text at twice its size, in light and dark, with
// touch targets of at least 48 dp and labels a screen reader can use.
// Sample data only.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/backup/restore_planner.dart';
import 'package:the_wong_nutrition/services/backup/restore_service.dart';
import 'package:the_wong_nutrition/services/health/active_energy_reader.dart';
import 'package:the_wong_nutrition/services/health/burned_calories_service.dart';
import 'package:the_wong_nutrition/services/health/calorie_budget.dart';
import 'package:the_wong_nutrition/services/health/health_writer.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';
import 'package:the_wong_nutrition/theme/app_theme.dart';
import 'package:the_wong_nutrition/widgets/calorie_figures.dart';
import 'package:the_wong_nutrition/widgets/google_health_backup_card.dart';
import 'package:the_wong_nutrition/widgets/restore_sheet.dart';

import '../regression/support.dart' as app;
import 'support.dart';

const _narrow = Size(320, 2400);

/// The phone settings each layout is tried with.
const _looks = <({Brightness brightness, double scale})>[
  (brightness: Brightness.light, scale: 2.0),
  (brightness: Brightness.dark, scale: 2.0),
  (brightness: Brightness.light, scale: 1.0),
  (brightness: Brightness.dark, scale: 1.0),
];

String _lookName(({Brightness brightness, double scale}) look) =>
    '${look.brightness.name}, text x${look.scale}';

/// Shows [child] by itself on a 320 dp wide phone.
Future<void> _show(
  WidgetTester tester,
  Widget child, {
  required Brightness brightness,
  required double scale,
  double padding = 16,
}) async {
  app.setWindow(tester, _narrow);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: brightness == Brightness.dark
          ? AppTheme.dark(useGoogleFonts: false)
          : AppTheme.light(useGoogleFonts: false),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: EdgeInsets.all(padding),
          child: child,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Every button and switch inside [scope] is at least 48 dp tall and wide.
void _expectTouchTargets(WidgetTester tester, Finder scope) {
  var checked = 0;
  for (final type in [FilledButton, OutlinedButton, TextButton, SwitchListTile]) {
    final controls = find.descendant(of: scope, matching: find.bySubtype<Widget>()).evaluate().where(
          (e) => e.widget.runtimeType == type || _isButtonOf(e.widget, type),
        );
    for (final element in controls) {
      final size = (element.renderObject! as RenderBox).size;
      expect(size.height, greaterThanOrEqualTo(48), reason: '${element.widget}');
      expect(size.width, greaterThanOrEqualTo(48), reason: '${element.widget}');
      checked++;
    }
  }
  expect(checked, greaterThan(0), reason: 'no control found to measure');
}

bool _isButtonOf(Widget widget, Type type) =>
    (type == FilledButton && widget is FilledButton) ||
    (type == OutlinedButton && widget is OutlinedButton) ||
    (type == TextButton && widget is TextButton);

/// No text inside [scope] is painted wider than the window.
void _expectTextInsideWindow(WidgetTester tester, Finder scope) {
  for (final element in find.descendant(of: scope, matching: find.byType(Text)).evaluate()) {
    // The painted edges: a figure may be scaled down to fit its column.
    final box = element.renderObject! as RenderBox;
    final left = box.localToGlobal(Offset.zero).dx;
    final right = box.localToGlobal(Offset(box.size.width, 0)).dx;
    expect(left, greaterThanOrEqualTo(-0.5), reason: '${element.widget}');
    expect(right, lessThanOrEqualTo(_narrow.width + 0.5), reason: '${element.widget}');
  }
}

RestoreOffer _sampleOffer({bool earlierCopy = false}) {
  final backup = sampleSnapshot(
    profile: sampleProfile(),
    meals: [
      sampleMeal('1', owner: 'local', dateKey: '2026-11-03'),
      sampleMeal('2', owner: 'local', dateKey: '2026-12-24'),
    ],
    hydration: [sampleWater('2026-12-20', 750), sampleWater('2026-12-21', 500)],
    bodyMetrics: [sampleMetric('1', owner: 'local')],
    savedFoods: [sampleFood('1', owner: 'local')],
  );
  return RestoreOffer(
    RestoreOfferKind.available,
    ownerId: 'local',
    backup: backup,
    plan: RestorePlan(
      backupChecksum: 'abcd1234',
      backupCreatedAtUtc: backup.createdAtUtc,
      profile: backup.profile,
      meals: backup.meals,
      hydration: backup.hydration,
      bodyMetrics: backup.bodyMetrics,
      savedFoods: backup.savedFoods,
    ),
    latestWasUnreadable: earlierCopy,
    copyDateKey: earlierCopy ? '2026-12-23' : null,
  );
}

void main() {
  group('the Profile card', () {
    /// The card in each of its states, by name.
    final states = <String, Future<NutritionStore> Function()>{
      'both switches off': () async {
        final store = appStore();
        await store.loadDeviceSettings();
        return store;
      },
      'both on, backed up': () async {
        final store = appStore();
        await store.loadDeviceSettings();
        await store.healthWrite.enable();
        await store.backup.setEnabled(true);
        await store.logFood(food: bowl(), mealType: MealType.lunch);
        await store.backup.backUpNow();
        return store;
      },
      'Health Connect refusing writes, Drive needing a reconnect': () async {
        final writer = RecordingHealthWriter();
        final store = appStore(health: writer, auth: FakeDriveAuth());
        await store.loadDeviceSettings();
        await store.healthWrite.enable();
        writer.permitted = false;
        await store.logFood(food: bowl(), mealType: MealType.lunch);
        await store.backup.setEnabled(true);
        return store;
      },
      'backup failed, Drive not allowed': () async {
        final drive = FakeDrive()..failNext['folder'] = DriveFailure.forbidden;
        final store = appStore(drive: drive);
        await store.loadDeviceSettings();
        await store.backup.setEnabled(true);
        await store.backup.backUpNow();
        return store;
      },
      'not an Android phone': () async {
        final store = appStore(health: RecordingHealthWriter(supported: false));
        await store.loadDeviceSettings();
        return store;
      },
    };

    for (final state in states.entries) {
      for (final look in _looks) {
        testWidgets('${state.key}: 320 dp, ${_lookName(look)}', (tester) async {
          final store = await state.value();
          await _show(
            tester,
            GoogleHealthBackupCard(store: store),
            brightness: look.brightness,
            scale: look.scale,
          );
          expect(app.takeAllExceptions(tester), isEmpty);
          final card = find.byType(GoogleHealthBackupCard);
          _expectTouchTargets(tester, card);
          _expectTextInsideWindow(tester, card);
          expect(find.text('Google Health and backup'), findsOneWidget);
          expect(find.text('Write meals and water to Health Connect'), findsOneWidget);
          expect(find.text('Back up to Google Drive'), findsOneWidget);
        });
      }
    }

    testWidgets('a backup running shows "Backing up…" and lays out', (tester) async {
      final drive = FakeDrive();
      final store = appStore(drive: drive);
      await store.loadDeviceSettings();
      await store.backup.setEnabled(true);
      drive.gate = Completer<void>();
      final running = store.backup.backUpNow();
      await _show(tester, GoogleHealthBackupCard(store: store),
          brightness: Brightness.light, scale: 2.0);
      expect(find.text('Backing up…'), findsOneWidget);
      expect(app.takeAllExceptions(tester), isEmpty);
      final backUpNow = tester.widget<OutlinedButton>(
        find.ancestor(of: find.text('Back up now'), matching: find.byType(OutlinedButton)),
      );
      expect(backUpNow.onPressed, isNull, reason: 'no second backup while one runs');
      drive.gate!.complete();
      await running;
      await tester.pump();
      expect(find.textContaining('Last backed up on '), findsOneWidget);
    });

    testWidgets('a screen reader hears the switches, their state and the backup status',
        (tester) async {
      final handle = tester.ensureSemantics();
      final store = appStore(auth: FakeDriveAuth());
      await store.loadDeviceSettings();
      await store.backup.setEnabled(true);
      await _show(tester, GoogleHealthBackupCard(store: store),
          brightness: Brightness.dark, scale: 2.0);

      expect(
        find.bySemanticsLabel('Backup status: Reconnect Google Drive to back up.'),
        findsOneWidget,
      );
      final health = tester.getSemantics(
        find.widgetWithText(SwitchListTile, 'Write meals and water to Health Connect'),
      );
      expect(health.label, contains('Write meals and water to Health Connect'));
      expect(health.label, contains('Health Connect'));
      expect(
        health,
        isSemantics(hasToggledState: true, isToggled: false, hasTapAction: true),
      );
      final backup = tester.getSemantics(
        find.widgetWithText(SwitchListTile, 'Back up to Google Drive'),
      );
      expect(backup, isSemantics(hasToggledState: true, isToggled: true));
      for (final label in ['Reconnect Google Drive', 'Back up now', 'Restore from Google Drive']) {
        expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
      }
      expect(
        tester.getSemantics(find.bySemanticsLabel('Back up now')),
        isSemantics(isButton: true, isEnabled: false),
      );
      handle.dispose();
    });

    testWidgets('Health Connect declined: the switch goes back off with a plain message, '
        'and nothing is written', (tester) async {
      final writer = RecordingHealthWriter(access: HealthWriteAccess.denied);
      final store = appStore(health: writer);
      await store.loadDeviceSettings();
      await _show(tester, GoogleHealthBackupCard(store: store),
          brightness: Brightness.light, scale: 2.0);
      expect(writer.accessRequests, 0, reason: 'showing the card asks for nothing');

      final tile = find.widgetWithText(SwitchListTile, 'Write meals and water to Health Connect');
      await tester.tap(tile);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(writer.accessRequests, 1);
      expect(tester.widget<SwitchListTile>(tile).value, isFalse);
      expect(
        find.text('Health Connect permission was not given, so this stays off.'),
        findsOneWidget,
      );
      await store.logFood(food: bowl(), mealType: MealType.lunch);
      expect(writer.calls, isEmpty);
      expect(app.takeAllExceptions(tester), isEmpty);
    });

    testWidgets('Health Connect allowed: on, with a confirmation; off again without asking',
        (tester) async {
      final writer = RecordingHealthWriter();
      final store = appStore(health: writer);
      await store.loadDeviceSettings();
      await _show(tester, GoogleHealthBackupCard(store: store),
          brightness: Brightness.dark, scale: 1.0);
      final tile = find.widgetWithText(SwitchListTile, 'Write meals and water to Health Connect');
      await tester.tap(tile);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.widget<SwitchListTile>(tile).value, isTrue);
      expect(find.text('Meals and water will now be saved to Health Connect.'), findsOneWidget);
      await tester.tap(tile);
      await tester.pump();
      expect(tester.widget<SwitchListTile>(tile).value, isFalse);
      expect(writer.accessRequests, 1);
    });

    testWidgets('switching backup on without a Drive connection asks to reconnect; only the '
        'button starts the Google flow', (tester) async {
      final auth = FakeDriveAuth();
      final drive = FakeDrive();
      final store = appStore(auth: auth, drive: drive);
      await store.loadDeviceSettings();
      await _show(tester, GoogleHealthBackupCard(store: store),
          brightness: Brightness.light, scale: 1.0);
      expect(find.text('Backup is off.'), findsOneWidget);
      expect(find.text('Reconnect Google Drive'), findsNothing);

      await tester.tap(find.widgetWithText(SwitchListTile, 'Back up to Google Drive'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 30));
      expect(auth.reconnects, 0);
      expect(drive.calls, isEmpty);
      expect(find.text('Reconnect Google Drive to back up.'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Reconnect Google Drive'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(auth.reconnects, 1);
      expect(find.text('Google Drive connected.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 30));
      await tester.pump();
      expect(drive.calls.where((c) => c.startsWith('upload')), isNotEmpty,
          reason: 'once connected, the backup that was waiting runs');
    });

    for (final failure in DriveFailure.values) {
      testWidgets('"Back up now" failing with ${failure.name} shows plain words and no error',
          (tester) async {
        final drive = FakeDrive();
        final store = appStore(drive: drive);
        await store.loadDeviceSettings();
        await store.backup.setEnabled(true);
        await _show(tester, GoogleHealthBackupCard(store: store),
            brightness: Brightness.light, scale: 2.0);
        drive.failNext['folder'] = failure;
        await tester.tap(find.text('Back up now'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(app.takeAllExceptions(tester), isEmpty);
        expect(find.text('Backed up to Google Drive.'), findsNothing);
        final status = tester
            .widgetList<Text>(find.descendant(
              of: find.byType(GoogleHealthBackupCard),
              matching: find.byType(Text),
            ))
            .map((t) => t.data ?? '')
            .firstWhere((t) => t.startsWith('Backup failed') || t.startsWith('Reconnect Google Drive to'));
        expect(status, isNot(matches(RegExp(r'\d{3}|Exception|DriveFailure|null'))));
        _expectTextInsideWindow(tester, find.byType(GoogleHealthBackupCard));
      });
    }

    testWidgets('"Back up now" working says so once', (tester) async {
      final store = appStore();
      await store.loadDeviceSettings();
      await store.backup.setEnabled(true);
      await _show(tester, GoogleHealthBackupCard(store: store),
          brightness: Brightness.light, scale: 1.0);
      await tester.tap(find.text('Back up now'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Backed up to Google Drive.'), findsOneWidget);
      expect(find.textContaining('Last backed up on '), findsOneWidget);
    });

    testWidgets('with no Google sign-in on this build the Drive controls are off, and say why',
        (tester) async {
      final store = NutritionStore(
        enableFirebase: false,
        settingsStore: MemorySettingsStore(),
        healthWriter: RecordingHealthWriter(),
        activeEnergyReader: ScriptedEnergyReader(),
        healthConnect: NoBodySync(),
      );
      addTearDown(store.dispose);
      await store.loadDeviceSettings();
      await _show(tester, GoogleHealthBackupCard(store: store),
          brightness: Brightness.light, scale: 2.0);
      expect(find.text('Google Drive backup needs cloud sync, which is off here.'), findsOneWidget);
      final tile = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Back up to Google Drive'),
      );
      expect(tile.onChanged, isNull);
      expect(tile.value, isFalse);
      expect(app.takeAllExceptions(tester), isEmpty);
    });
  });

  group('the restore sheet', () {
    final offers = <String, RestoreOffer>{
      'records to restore': _sampleOffer(),
      'an earlier copy after a damaged backup': _sampleOffer(earlierCopy: true),
      'up to date': const RestoreOffer(RestoreOfferKind.upToDate),
      'no backup': const RestoreOffer(RestoreOfferKind.noBackup),
      'unreadable': const RestoreOffer(RestoreOfferKind.unreadable),
      'needs reconnect': const RestoreOffer(RestoreOfferKind.needsReconnect),
      'signed out': const RestoreOffer(RestoreOfferKind.unavailable),
      for (final failure in DriveFailure.values)
        'could not check (${failure.name})': RestoreOffer(RestoreOfferKind.failed, failure: failure),
    };

    for (final offer in offers.entries) {
      for (final look in _looks.take(2)) {
        testWidgets('${offer.key}: 320 dp, ${_lookName(look)}', (tester) async {
          final store = appStore();
          await _show(
            tester,
            RestoreSheet(store: store, initialOffer: offer.value),
            brightness: look.brightness,
            scale: look.scale,
            padding: 0,
          );
          expect(app.takeAllExceptions(tester), isEmpty);
          final sheet = find.byType(RestoreSheet);
          _expectTouchTargets(tester, sheet);
          _expectTextInsideWindow(tester, sheet);
          expect(find.text('Restore from Google Drive'), findsOneWidget);
          for (final text in tester.widgetList<Text>(
            find.descendant(of: sheet, matching: find.byType(Text)),
          )) {
            expect(text.data, isNot(matches(RegExp(r'Exception|DriveFailure|null|Instance of'))));
          }
        });
      }
    }

    testWidgets('touch targets at ordinary text size too', (tester) async {
      final store = appStore();
      await _show(tester, RestoreSheet(store: store, initialOffer: _sampleOffer()),
          brightness: Brightness.light, scale: 1.0, padding: 0);
      _expectTouchTargets(tester, find.byType(RestoreSheet));
    });

    testWidgets('says what the backup holds, in counts and dates only', (tester) async {
      final store = appStore();
      await _show(tester, RestoreSheet(store: store, initialOffer: _sampleOffer()),
          brightness: Brightness.light, scale: 1.0, padding: 0);
      for (final line in [
        '2 meals', '2 days of water', '1 body measurement', '1 saved food',
        'Profile and goals', 'Dated from 3 Nov to 24 Dec.', 'It has records your account does not:', //
      ]) {
        expect(find.text(line), findsOneWidget, reason: line);
      }
      expect(find.textContaining('Backup made '), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Restore'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Not now'), findsOneWidget);
      // Counts, not contents.
      for (final secret in ['Chicken Rice', 'Oat Bar', '500', '750', '70']) {
        expect(find.textContaining(secret), findsNothing, reason: secret);
      }
    });

    testWidgets('a damaged backup: "nothing was changed", and the earlier copy by its date',
        (tester) async {
      final store = appStore();
      await _show(
        tester,
        RestoreSheet(store: store, initialOffer: _sampleOffer(earlierCopy: true)),
        brightness: Brightness.light,
        scale: 1.0,
        padding: 0,
      );
      expect(find.text('The backup could not be read, nothing was changed.'), findsOneWidget);
      expect(find.text('An earlier copy from 23 Dec can be restored instead.'), findsOneWidget);

      await _show(
        tester,
        RestoreSheet(
          key: UniqueKey(),
          store: store,
          initialOffer: const RestoreOffer(RestoreOfferKind.unreadable),
        ),
        brightness: Brightness.light,
        scale: 1.0,
        padding: 0,
      );
      expect(find.text('The backup could not be read, nothing was changed.'), findsOneWidget);
      expect(find.text('Restore'), findsNothing);
    });

    testWidgets('a screen reader hears the heading, the progress and the result',
        (tester) async {
      final handle = tester.ensureSemantics();
      final drive = FakeDrive()
        ..put(
          latestFile,
          BackupCodec.encode(sampleSnapshot(meals: [
            for (var i = 0; i < 3; i++) sampleMeal('m$i', owner: 'local'),
          ])),
        );
      final store = appStore(drive: drive);
      await _show(tester, RestoreSheet(store: store), brightness: Brightness.dark, scale: 2.0, padding: 0);
      await tester.pump();
      expect(
        tester.getSemantics(find.text('Restore from Google Drive')),
        isSemantics(isHeader: true),
      );
      expect(find.text('3 meals'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Restored 3 records.'), findsOneWidget);
      expect(
        tester.getSemantics(find.text('Restored 3 records.')),
        isSemantics(isLiveRegion: true),
      );
      expect(store.allMeals, hasLength(3));
      expect(find.widgetWithText(FilledButton, 'Done'), findsOneWidget);
      expect(app.takeAllExceptions(tester), isEmpty);
      handle.dispose();
    });

    testWidgets('opened from Profile: "Not now" closes it, changes nothing, and is remembered',
        (tester) async {
      final settings = MemorySettingsStore();
      final drive = FakeDrive()
        ..put(latestFile, BackupCodec.encode(sampleSnapshot(meals: [sampleMeal('1', owner: 'local')])));
      final store = appStore(drive: drive, settings: settings);
      await store.loadDeviceSettings();
      await _show(tester, GoogleHealthBackupCard(store: store),
          brightness: Brightness.light, scale: 2.0);
      await tester.tap(find.text('Restore from Google Drive'));
      await tester.pumpAndSettle();
      expect(find.text('1 meal'), findsOneWidget);
      expect(app.takeAllExceptions(tester), isEmpty);
      _expectTouchTargets(tester, find.byType(RestoreSheet));

      await tester.tap(find.widgetWithText(OutlinedButton, 'Not now'));
      await tester.pumpAndSettle();
      expect(find.byType(RestoreSheet), findsNothing);
      expect(store.allMeals, isEmpty);
      await store.restore.checkAfterSignIn();
      expect(store.restore.pendingOffer.value, isNull);
      expect(drive.calls.any((c) => c.startsWith('upload') || c.startsWith('delete')), isFalse);
    });

    testWidgets('Restore pressed on an offer that belongs to another account writes nothing '
        'and says it stopped', (tester) async {
      final store = appStore();
      final offer = _sampleOffer();
      final foreign = RestoreOffer(
        RestoreOfferKind.available,
        ownerId: 'someone-else',
        backup: offer.backup,
        plan: offer.plan,
      );
      await _show(tester, RestoreSheet(store: store, initialOffer: foreign),
          brightness: Brightness.light, scale: 2.0, padding: 0);
      await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('The restore stopped because the account signed out.'),
          findsOneWidget);
      expect(store.allMeals, isEmpty);
      expect(store.savedFoods, isEmpty);
      expect(store.bodyMetrics, isEmpty);
      expect(store.selectedDayWaterMl, 0);
      expect(app.takeAllExceptions(tester), isEmpty);
      _expectTextInsideWindow(tester, find.byType(RestoreSheet));
    });
  });

  group('Today\'s calorie figures', () {
    CalorieBudget budget({double eaten = 600, double? burned = 320, bool includes = false}) =>
        CalorieBudget.of(
          goal: 2000,
          eaten: eaten,
          burned: burned,
          goalIncludesActivity: includes,
        );

    Future<void> showFigures(
      WidgetTester tester,
      CalorieBudget budget,
      BurnedStatus status, {
      required Brightness brightness,
      required double scale,
      VoidCallback? onAllow,
    }) =>
        _show(
          tester,
          CalorieFigures(budget: budget, status: status, onAllowActivityData: onAllow ?? () {}),
          brightness: brightness,
          scale: scale,
          // The Today card's own padding on a 320 dp phone.
          padding: 34,
        );

    for (final status in BurnedStatus.values) {
      for (final look in _looks) {
        testWidgets('${status.name}: 320 dp, ${_lookName(look)}', (tester) async {
          final noFigure = status != BurnedStatus.ready && status != BurnedStatus.failed;
          await showFigures(
            tester,
            budget(eaten: 12345, burned: noFigure ? null : 9876),
            status,
            brightness: look.brightness,
            scale: look.scale,
          );
          expect(app.takeAllExceptions(tester), isEmpty);
          _expectTextInsideWindow(tester, find.byType(CalorieFigures));
          for (final label in ['Eaten', 'Burned']) {
            expect(find.text(label), findsOneWidget);
          }
          expect(find.text('Allow activity data'),
              status == BurnedStatus.needsPermission ? findsOneWidget : findsNothing);
          if (status == BurnedStatus.needsPermission) {
            _expectTouchTargets(tester, find.byType(CalorieFigures));
          }
        });
      }
    }

    testWidgets('three separate figures with their labels', (tester) async {
      await showFigures(tester, budget(), BurnedStatus.ready,
          brightness: Brightness.light, scale: 1.0);
      expect(find.text('Eaten'), findsOneWidget);
      expect(find.text('Burned'), findsOneWidget);
      expect(find.text('Left'), findsOneWidget);
      expect(find.text('600'), findsOneWidget);
      expect(find.text('320'), findsOneWidget);
      expect(find.text('1,720'), findsOneWidget);
    });

    testWidgets('what a screen reader hears for each figure', (tester) async {
      final handle = tester.ensureSemantics();
      await showFigures(tester, budget(), BurnedStatus.ready,
          brightness: Brightness.light, scale: 2.0);
      expect(find.bySemanticsLabel('Eaten 600 kilocalories'), findsOneWidget);
      expect(find.bySemanticsLabel('Burned 320 kilocalories from activity'), findsOneWidget);
      expect(find.bySemanticsLabel('Left 1,720 kilocalories'), findsOneWidget);

      await showFigures(tester, budget(eaten: 2500, burned: null), BurnedStatus.needsPermission,
          brightness: Brightness.light, scale: 2.0);
      expect(find.bySemanticsLabel('Burned calories not available'), findsOneWidget);
      expect(find.bySemanticsLabel('Over by 500 kilocalories'), findsOneWidget);
      expect(find.text('—'), findsOneWidget);
      final allow = tester.getSemantics(find.widgetWithText(TextButton, 'Allow activity data'));
      expect(allow, isSemantics(isButton: true, hasTapAction: true));
      expect(allow.label, 'Allow activity data');
      handle.dispose();
    });

    testWidgets('no permission: "not available", a dash, and a button that only asks when '
        'pressed', (tester) async {
      var asked = 0;
      await showFigures(
        tester,
        budget(burned: null),
        BurnedStatus.needsPermission,
        brightness: Brightness.dark,
        scale: 2.0,
        onAllow: () => asked++,
      );
      expect(asked, 0);
      expect(find.text('—'), findsOneWidget);
      expect(find.text('1,400'), findsOneWidget, reason: 'Left = Goal - Eaten without burned');
      await tester.tap(find.text('Allow activity data'));
      expect(asked, 1);
    });

    testWidgets('no data is a 0, not a dash; the goal that already allows for activity is '
        'explained', (tester) async {
      await showFigures(tester, budget(burned: 0), BurnedStatus.ready,
          brightness: Brightness.light, scale: 1.0);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('—'), findsNothing);
      expect(find.text('2,000'), findsNothing);

      await showFigures(tester, budget(includes: true), BurnedStatus.ready,
          brightness: Brightness.light, scale: 1.0);
      expect(
        find.text('Your goal already allows for activity, so burned is not added to left.'),
        findsOneWidget,
      );
      expect(find.text('1,400'), findsOneWidget);
      expect(find.text('320'), findsOneWidget);
    });

    testWidgets('burned larger than the goal, and the largest figures, still fit',
        (tester) async {
      await showFigures(tester, budget(eaten: 0, burned: 10000), BurnedStatus.ready,
          brightness: Brightness.light, scale: 2.0);
      expect(find.text('12,000'), findsOneWidget);
      expect(app.takeAllExceptions(tester), isEmpty);
      await showFigures(tester, budget(eaten: 999999, burned: 70000), BurnedStatus.ready,
          brightness: Brightness.dark, scale: 2.0);
      expect(app.takeAllExceptions(tester), isEmpty);
      _expectTextInsideWindow(tester, find.byType(CalorieFigures));
    });

    testWidgets('figures that are not numbers never break the Today card', (tester) async {
      for (final eaten in [double.nan, double.infinity, double.negativeInfinity]) {
        await showFigures(tester, budget(eaten: eaten), BurnedStatus.ready,
            brightness: Brightness.light, scale: 1.0);
        // BUG: lib/widgets/calorie_figures.dart:45 (`budget.left.round()`)
        // and :58 (`budget.eaten.round()`) throw UnsupportedError for NaN
        // and infinity; lib/services/health/calorie_budget.dart:23-36 lets
        // them through. Expected: the card shows a usable figure or a
        // dash. Actual: the Today screen fails to build.
        expect(app.takeAllExceptions(tester), isEmpty, reason: 'eaten $eaten');
      }
    });
  });

  group('Today, the whole screen', () {
    testWidgets('shows the goal with eaten, burned and left as separate figures', (tester) async {
      final store = appStore(energy: ScriptedEnergyReader(kcal: 320));
      await store.saveProfile(UserProfile.defaults().copyWith(
        dailyCalorieGoal: 2000,
        weeklyCalorieGoal: 14000,
        healthConnectAutoAdapt: false,
      ));
      await store.logFood(food: bowl(calories: 600), mealType: MealType.lunch);
      await app.pumpApp(tester, store, size: const Size(412, 2400));
      final figures = find.byType(CalorieFigures);
      expect(figures, findsOneWidget);
      for (final text in ['Eaten', 'Burned', 'Left', '600', '320', '1,720']) {
        expect(find.descendant(of: figures, matching: find.text(text)), findsOneWidget, reason: text);
      }
      expect(find.text('of 2,000 kcal'), findsOneWidget, reason: 'the goal stays visible');
    });

    for (final look in _looks.take(2)) {
      testWidgets('320 dp, ${_lookName(look)}: the calorie figures lay out inside the screen',
          (tester) async {
        final store = appStore(
          energy: ScriptedEnergyReader(access: ActiveEnergyAccess.denied),
        );
        await store.logFood(food: bowl(calories: 600), mealType: MealType.lunch);
        await app.pumpApp(
          tester,
          store,
          size: _narrow,
          textScale: look.scale,
          brightness: look.brightness,
        );
        // Other parts of Today at this size are outside these features:
        // only errors raised inside the figures count here.
        final errors = app.takeAllExceptions(tester).where((e) => '$e'.contains('CalorieFigures'));
        expect(errors, isEmpty);
        final figures = find.byType(CalorieFigures);
        expect(figures, findsOneWidget);
        _expectTextInsideWindow(tester, figures);
        _expectTouchTargets(tester, figures);
        final box = tester.renderObject<RenderBox>(figures);
        expect(box.size.width, lessThanOrEqualTo(_narrow.width));
        expect(box.localToGlobal(Offset.zero).dx, greaterThanOrEqualTo(0));
      });
    }

    testWidgets('opening Today never asks for the activity permission; the button does',
        (tester) async {
      final reader = ScriptedEnergyReader(access: ActiveEnergyAccess.denied);
      final store = appStore(energy: reader);
      await app.pumpApp(tester, store, size: const Size(412, 2400));
      await tester.pump(const Duration(minutes: 20));
      expect(reader.requests, 0);
      expect(reader.reads, isEmpty);
      expect(find.text('Burned calories come from Health Connect.'), findsOneWidget);

      await tester.tap(find.text('Allow activity data'));
      await tester.pumpAndSettle();
      expect(reader.requests, 1);
      expect(reader.reads, hasLength(1));
      expect(find.text('Allow activity data'), findsNothing);
      expect(
        find.descendant(of: find.byType(CalorieFigures), matching: find.text('320')),
        findsOneWidget,
      );
    });

    testWidgets('left open for 14 minutes it reads once; coming back to the app reads again',
        (tester) async {
      final reader = ScriptedEnergyReader();
      final store = appStore(energy: reader);
      await app.pumpApp(tester, store, size: const Size(412, 2400));
      expect(reader.reads, hasLength(1));
      for (var minute = 0; minute < 14; minute++) {
        await tester.pump(const Duration(minutes: 1));
      }
      expect(reader.reads, hasLength(1));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(minutes: 5));
      expect(reader.reads, hasLength(1), reason: 'nothing is read in the background');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(reader.reads, hasLength(2));
    });
  });
}
