import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_wong_nutrition/firebase/owner_records.dart';

void main() {
  // More than the limits the app once had (200 meals, 60 days of water, 90
  // body metrics, 200 saved foods, 60 alerts), which hid the newest records.
  const count = 450;

  String id(String uid, int n) => '${uid}_${n.toString().padLeft(6, '0')}';

  for (final collection in [
    'mealEntries',
    'hydrationLogs',
    'bodyMetrics',
    'customFoods',
    'macroAlerts',
  ]) {
    test('$collection: every record arrives, the newest included', () async {
      final db = FakeFirebaseFirestore();
      for (var n = 0; n < count; n++) {
        await db.collection(collection).doc(id('me', n)).set({'ownerId': 'me'});
      }
      await db.collection(collection).doc(id('other', 1)).set({'ownerId': 'other'});

      final snap = await ownerRecords(db, collection, 'me').snapshots().first;
      expect(snap.docs, hasLength(count));
      expect(snap.docs.map((d) => d.id), contains(id('me', count - 1)));
      expect(snap.docs.every((d) => d.data()['ownerId'] == 'me'), isTrue);
    });
  }

  test('a record added past the old limit shows up while listening', () async {
    final db = FakeFirebaseFirestore();
    for (var n = 0; n < 200; n++) {
      await db.collection('mealEntries').doc(id('me', n)).set({'ownerId': 'me'});
    }
    final sizes = ownerRecords(db, 'mealEntries', 'me').snapshots().map((s) => s.size);
    final sawNewMeal = expectLater(sizes, emitsThrough(201));
    await db.collection('mealEntries').doc(id('me', 200)).set({'ownerId': 'me'});
    await sawNewMeal;
  });
}
