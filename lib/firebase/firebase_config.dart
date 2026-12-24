import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

class AppFirebaseConfig {
  AppFirebaseConfig._();

  static const String projectId = 'universal-sunspot-1m2sj';
  static const String firestoreDatabaseId = 'the-wong-nutrition-db';

  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        return web;
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyAbrK1G5NWx1OIyBCHo1E0ocY1WDoEjNJc',
    appId: '1:213156694721:web:135ff2385ab0f5367f6240',
    messagingSenderId: '213156694721',
    projectId: projectId,
    authDomain: 'universal-sunspot-1m2sj.firebaseapp.com',
    storageBucket: 'universal-sunspot-1m2sj.firebasestorage.app',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyDxpwKYgY0rTBv4Plqt75R0Y5l_1YCKoXg',
    appId: '1:213156694721:android:703a451d6e5d9b037f6240',
    messagingSenderId: '213156694721',
    projectId: projectId,
    storageBucket: 'universal-sunspot-1m2sj.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyDDFsOGvpC-iLITdEI3cwLW8EHRy5pINqs',
    appId: '1:213156694721:ios:e325de56913f1e707f6240',
    messagingSenderId: '213156694721',
    projectId: projectId,
    storageBucket: 'universal-sunspot-1m2sj.firebasestorage.app',
    iosBundleId: 'com.thewongnutrition.theWongNutrition',
  );
}

enum FirestoreOperationType { create, update, delete, list, get, write }

class FirestoreErrorInfo {
  const FirestoreErrorInfo({
    required this.error,
    required this.operationType,
    required this.path,
    required this.userId,
    required this.email,
    required this.emailVerified,
    required this.isAnonymous,
  });

  final String error;
  final FirestoreOperationType operationType;
  final String? path;
  final String? userId;
  final String? email;
  final bool? emailVerified;
  final bool? isAnonymous;

  Map<String, dynamic> toJson() => {
        'error': error,
        'operationType': operationType.name,
        'path': path,
        'authInfo': {
          'userId': userId,
          'email': email,
          'emailVerified': emailVerified,
          'isAnonymous': isAnonymous,
        },
      };

  static String logAndFormat(
    Object error,
    FirestoreOperationType operationType,
    String? path, {
    User? currentUser,
  }) {
    final info = FirestoreErrorInfo(
      error: error.toString(),
      operationType: operationType,
      path: path,
      userId: currentUser?.uid,
      email: kDebugMode ? currentUser?.email : null,
      emailVerified: currentUser?.emailVerified,
      isAnonymous: currentUser?.isAnonymous,
    );
    final payload = jsonEncode(info.toJson());
    if (kDebugMode) {
      // The log line names the operation and the kind of document only:
      // never the account, the email, a record id or the error's text.
      debugPrint('Firestore Error: ${operationType.name} ${pathShape(path)}');
    }
    return payload;
  }

  /// [path] with every document id replaced by `{id}`, for example
  /// `mealEntries/{id}`: enough to see which collection a failure was in
  /// without naming an account or a record.
  static String pathShape(String? path) {
    if (path == null || path.isEmpty) return '(no path)';
    final segments = path.split('/');
    return [
      for (var i = 0; i < segments.length; i++) i.isEven ? segments[i] : '{id}',
    ].join('/');
  }
}
