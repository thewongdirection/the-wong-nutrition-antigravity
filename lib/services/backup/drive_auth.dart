import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// How an attempt to connect Google Drive ended.
enum DriveConnectResult {
  connected,

  /// The person closed the Google window.
  cancelled,

  /// Google signed in but gave no Drive access, or the sign-in failed.
  failed,

  /// There is no Google sign-in on this build (cloud sync is off).
  unsupported,
}

/// Holds the Google OAuth access token that lets the app reach the Drive
/// files it created. The token lives in memory only: it is never written to
/// device storage, to Firestore or into a backup, and never logged.
abstract class DriveAuth {
  /// Whether this build can get a Drive token at all.
  bool get isSupported;

  /// The current token, or null when there is none or it has expired.
  String? get accessToken;

  /// Keeps the token a Google sign-in returned. Null or empty clears it.
  void acceptToken(String? token);

  /// Forgets the token: on sign-out, account change, or when Drive refuses it.
  void clear();

  /// Runs the Google flow again for the signed-in account to get a token.
  /// Only ever called from a button; nothing prompts by itself.
  Future<DriveConnectResult> reconnect();
}

/// The in-memory token and its age, shared by every [DriveAuth].
abstract class DriveTokenHolder implements DriveAuth {
  DriveTokenHolder({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  /// Google access tokens last an hour; one is treated as expired a little
  /// early so a backup never starts with a token about to lapse.
  static const Duration tokenLifetime = Duration(minutes: 55);

  final DateTime Function() _clock;
  String? _token;
  DateTime? _obtainedAt;

  /// When the current token was obtained, for the expiry check.
  @visibleForTesting
  DateTime? get obtainedAt => _obtainedAt;

  @override
  String? get accessToken {
    final obtainedAt = _obtainedAt;
    if (_token == null || obtainedAt == null) return null;
    if (_clock().difference(obtainedAt) >= tokenLifetime) {
      clear();
      return null;
    }
    return _token;
  }

  @override
  void acceptToken(String? token) {
    if (token == null || token.isEmpty) {
      clear();
      return;
    }
    _token = token;
    _obtainedAt = _clock();
  }

  @override
  void clear() {
    _token = null;
    _obtainedAt = null;
  }
}

/// Gets the token from the app's existing Google sign-in (Firebase Auth).
class FirebaseDriveAuth extends DriveTokenHolder {
  FirebaseDriveAuth(this._auth, {super.clock});

  /// Per-file access: only files and folders this app created.
  static const String driveFileScope = 'https://www.googleapis.com/auth/drive.file';

  final FirebaseAuth? Function() _auth;

  /// The Google provider used for sign-in and for reconnecting, with the
  /// Drive scope added.
  static GoogleAuthProvider provider({bool chooseAccount = false}) {
    final provider = GoogleAuthProvider()..addScope(driveFileScope);
    if (chooseAccount) provider.setCustomParameters({'prompt': 'select_account'});
    return provider;
  }

  @override
  bool get isSupported => true;

  @override
  Future<DriveConnectResult> reconnect() async {
    final user = _auth()?.currentUser;
    if (user == null) return DriveConnectResult.failed;
    try {
      final result = kIsWeb
          ? await user.reauthenticateWithPopup(provider())
          : await user.reauthenticateWithProvider(provider());
      if (_auth()?.currentUser?.uid != user.uid) return DriveConnectResult.failed;
      acceptToken(result.credential?.accessToken);
      return accessToken == null ? DriveConnectResult.failed : DriveConnectResult.connected;
    } on FirebaseAuthException catch (e) {
      const cancelCodes = {
        'popup-closed-by-user',
        'cancelled-popup-request',
        'web-context-cancelled',
        'web-context-canceled',
        'canceled',
      };
      return cancelCodes.contains(e.code)
          ? DriveConnectResult.cancelled
          : DriveConnectResult.failed;
    } catch (_) {
      return DriveConnectResult.failed;
    }
  }
}

/// Used when cloud sync is off: there is no Google account to back up to.
class UnsupportedDriveAuth implements DriveAuth {
  const UnsupportedDriveAuth();

  @override
  bool get isSupported => false;

  @override
  String? get accessToken => null;

  @override
  void acceptToken(String? token) {}

  @override
  void clear() {}

  @override
  Future<DriveConnectResult> reconnect() async => DriveConnectResult.unsupported;
}
