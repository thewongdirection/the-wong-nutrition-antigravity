import 'package:cloud_firestore/cloud_firestore.dart';

/// Every record of [collection] that belongs to the account [uid].
///
/// There is no limit on purpose. Firestore answers in document id order, so
/// a limit keeps the oldest records and hides each new one once it is
/// reached, and a Drive backup made from the answer would miss them too.
/// Filtering on the owner alone also matches the security rules and needs no
/// composite index.
Query<Map<String, dynamic>> ownerRecords(
  FirebaseFirestore db,
  String collection,
  String uid,
) =>
    db.collection(collection).where('ownerId', isEqualTo: uid);
