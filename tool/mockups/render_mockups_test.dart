// Renders the screen mockups in docs/mockups/ from the real app.
//
// Run from the repository root after any significant UI change:
//
//   flutter test tool/mockups/render_mockups_test.dart --update-goldens
//
// It lives outside test/ so the normal `flutter test` run does not pick it up.
// Everything shown is sample data. The meal photo is a drawn stand-in
// (tool/mockups/sample_meal_drawing.jpg), not a real photograph.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:the_wong_nutrition/data/sg_food_id_catalog.dart';
import 'package:the_wong_nutrition/main.dart';
import 'package:the_wong_nutrition/models/nutrition_models.dart';
import 'package:the_wong_nutrition/screens/today_screen.dart';
import 'package:the_wong_nutrition/services/backup/backup_codec.dart';
import 'package:the_wong_nutrition/services/backup/drive_backup_client.dart';
import 'package:the_wong_nutrition/services/health/active_energy_reader.dart';
import 'package:the_wong_nutrition/services/local_settings_store.dart';
import 'package:the_wong_nutrition/services/nutrition_store.dart';

import '../../test/backup/support.dart';

/// One device the mockups are rendered for.
class _Device {
  const _Device(this.id, this.size, {this.pixelRatio = 1.25, this.hinge});

  final String id;

  /// Logical size in dp.
  final Size size;

  /// Rendering scale; narrow screens get more so their text stays sharp.
  final double pixelRatio;

  /// Bounds of a physical hinge, for an unfolded foldable.
  final Rect? hinge;
}

const _devices = <_Device>[
  _Device('phone', Size(412, 915), pixelRatio: 2),
  _Device('foldable_folded', Size(340, 800), pixelRatio: 2),
  _Device(
    'foldable_unfolded',
    Size(720, 840),
    hinge: Rect.fromLTWH(346, 0, 28, 840),
  ),
  _Device('tablet_portrait', Size(768, 1024)),
  _Device('tablet_landscape', Size(1024, 768)),
];

/// Tab label in the navigation bar or rail, and the file name it renders to.
const _screens = <String, String>{
  'Today': 'today',
  'Log': 'log',
  'Insights': 'insights',
  'Profile': 'profile',
};

const _toolDir = 'tool/mockups';
const _outputDir = 'docs/mockups';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    final bytes = File(path).readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

/// The app's fonts. The test environment's default family is Roboto, so the
/// app font is registered under that name.
Future<void> _loadFonts() async {
  await _loadFont('Roboto', [
    for (final weight in [400, 500, 600, 700, 800])
      '$_toolDir/fonts/PlusJakartaSans-$weight.ttf',
  ]);
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot == null) {
    fail('FLUTTER_ROOT is not set; run this through `flutter test`.');
  }
  await _loadFont('MaterialIcons', [
    '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  ]);
}

/// Sample burned calories, standing in for Health Connect.
class _SampleActiveEnergy implements ActiveEnergyReader {
  @override
  bool get isSupported => true;

  @override
  Future<ActiveEnergyAccess> checkAccess() async => ActiveEnergyAccess.granted;

  @override
  Future<ActiveEnergyAccess> requestAccess() async => ActiveEnergyAccess.granted;

  @override
  Future<double?> readKcal(DateTime start, DateTime end) async => 320;
}

/// The devices and themes the "Past data found" sheet is rendered for.
const _pastDataSheetMockups = {'phone_dark', 'phone_light', 'foldable_folded_dark'};

/// A sample Google Drive with one backup: meals the account does not hold.
FakeDrive _sampleDrive() => FakeDrive()
  ..put(
    DriveBackupFile.latestName,
    BackupCodec.encode(sampleSnapshot(
      meals: [
        for (var day = 1; day <= 9; day++)
          sampleMeal('$day', owner: 'local', dateKey: '2026-11-0$day'),
      ],
      hydration: [sampleWater('2026-11-03', 1500), sampleWater('2026-11-04', 2000)],
    )),
  );

/// The sample account. With [drive] it is connected to that Google Drive.
Future<NutritionStore> _sampleStore({FakeDrive? drive}) async {
  final store = NutritionStore(
    enableFirebase: false,
    activeEnergyReader: _SampleActiveEnergy(),
    settingsStore: MemorySettingsStore(),
    driveAuth: drive == null ? null : FakeDriveAuth(token: 'sample-token'),
    driveClient: drive,
  );
  await store.saveProfile(UserProfile.defaults());
  final photo =
      'data:image/jpeg;base64,'
      '${base64Encode(File('$_toolDir/sample_meal_drawing.jpg').readAsBytesSync())}';

  Future<void> log(String query, MealType type, {String photoDataUrl = ''}) =>
      store.logFood(
        food: SgFoodIdCatalog.search(query).first,
        mealType: type,
        photoDataUrl: photoDataUrl,
      );

  // Six earlier days, so the Insights charts have a week to show.
  final today = DateTime.now();
  const earlier = ['Nasi Lemak', 'Fish Soup', 'Chicken Rice', 'Kaya Toast'];
  for (var daysAgo = 6; daysAgo >= 1; daysAgo--) {
    store.selectDate(DateTime(today.year, today.month, today.day - daysAgo));
    await log(earlier[daysAgo % earlier.length], MealType.lunch);
    await log(earlier[(daysAgo + 1) % earlier.length], MealType.dinner);
    if (daysAgo.isEven) await log('Kaya Toast', MealType.breakfast);
  }
  store.selectDate(today);

  await log('Kaya Toast', MealType.breakfast);
  await log('Chicken Rice', MealType.lunch, photoDataUrl: photo);
  await log('Fish Soup', MealType.dinner);
  await store.addWater(1250);
  return store;
}

void main() {
  for (final brightness in Brightness.values) {
    for (final device in _devices) {
      testWidgets('mockups: ${device.id}, ${brightness.name}', (tester) async {
        await _loadFonts();
        debugDisableShadows = false;
        addTearDown(() => debugDisableShadows = true);

        tester.view.physicalSize = device.size * device.pixelRatio;
        tester.view.devicePixelRatio = device.pixelRatio;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final hinge = device.hinge;
        if (hinge != null) {
          tester.view.displayFeatures = [
            // Display features are given in dp, not physical pixels.
            DisplayFeature(
              bounds: hinge,
              type: DisplayFeatureType.hinge,
              state: DisplayFeatureState.postureFlat,
            ),
          ];
          addTearDown(tester.view.resetDisplayFeatures);
        }
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

        final store = (await tester.runAsync(_sampleStore))!;
        addTearDown(store.dispose);
        await tester.pumpWidget(
          TheWongNutritionApp(store: store, useGoogleFonts: false),
        );
        await tester.pumpAndSettle();

        Future<void> capture(String name) async {
          // Decode any photos before the picture is taken.
          await tester.runAsync(() async {
            for (final element in find.byType(Image).evaluate()) {
              await precacheImage((element.widget as Image).image, element);
            }
          });
          await tester.pumpAndSettle();
          final file = File(
            '$_outputDir/${name}_${device.id}_${brightness.name}.png',
          ).absolute;
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(file.uri),
          );
        }

        // Meal groups start closed. Lunch (the meal with a photo) is opened
        // so the pictures show both a closed group's preview and an open
        // group's cards.
        Future<void> openLunchGroup() async {
          // Scroll in two steps: the list builds its rows as they come near.
          await tester.ensureVisible(find.text("Today's Meals"));
          await tester.pumpAndSettle();
          final lunch = find.descendant(
            of: find.byType(TodayScreen),
            matching: find.text('Lunch'),
          );
          await tester.ensureVisible(lunch);
          await tester.pumpAndSettle();
          await tester.tap(lunch);
          await tester.pumpAndSettle();
          Scrollable.of(tester.element(lunch)).position.jumpTo(0);
          await tester.pumpAndSettle();
        }

        for (final screen in _screens.entries) {
          await tester.tap(find.text(screen.key).last);
          await tester.pumpAndSettle();
          if (screen.value == 'today') await openLunchGroup();
          await capture(screen.value);

          // On one-column screens the meals sit below the first screenful.
          if (screen.value == 'today' && device.size.width < 600) {
            await tester.ensureVisible(find.text("Today's Meals"));
            await tester.pumpAndSettle();
            await capture('today_meals');
          }
        }

        if (_pastDataSheetMockups.contains('${device.id}_${brightness.name}')) {
          // The sheet a sign-in opens when the account and its Drive
          // backup both hold past data.
          final signedIn = (await tester.runAsync(() => _sampleStore(drive: _sampleDrive())))!;
          addTearDown(signedIn.dispose);
          await tester.pumpWidget(
            TheWongNutritionApp(key: UniqueKey(), store: signedIn, useGoogleFonts: false),
          );
          await tester.pumpAndSettle();
          await tester.runAsync(signedIn.checkForPastData);
          await tester.pumpAndSettle();
          await capture('past_data_sheet');
          await tester.tap(find.text('Start fresh'));
          await tester.pumpAndSettle();
          await capture('past_data_sheet_confirm');
        }
      });
    }
  }
}
