// What a failed Firestore write prints in a debug build. Sample data only.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/firebase/firebase_config.dart';

void main() {
  group('FirestoreErrorInfo.pathShape', () {
    test('keeps the collection and hides every document id', () {
      expect(FirestoreErrorInfo.pathShape('mealEntries/sampleUid_meal_1'), 'mealEntries/{id}');
      expect(FirestoreErrorInfo.pathShape('userProfiles/sampleUid'), 'userProfiles/{id}');
      expect(FirestoreErrorInfo.pathShape('customFoods'), 'customFoods');
      expect(
        FirestoreErrorInfo.pathShape('userProfiles/sampleUid/notes/n1'),
        'userProfiles/{id}/notes/{id}',
      );
    });

    test('a missing path is said, not printed as null', () {
      expect(FirestoreErrorInfo.pathShape(null), '(no path)');
      expect(FirestoreErrorInfo.pathShape(''), '(no path)');
    });
  });

  test('the debug line holds the operation and the collection, and nothing else', () {
    final lines = <String>[];
    runZoned(
      () => FirestoreErrorInfo.logAndFormat(
        StateError('permission-denied for sampleUid0123456789'),
        FirestoreOperationType.delete,
        'mealEntries/sampleUid0123456789_meal_1',
      ),
      zoneSpecification: ZoneSpecification(print: (_, _, _, line) => lines.add(line)),
    );
    expect(lines, ['Firestore Error: delete mealEntries/{id}']);
  });
}
