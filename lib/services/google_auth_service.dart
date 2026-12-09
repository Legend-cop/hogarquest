import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

class GoogleAuthService {
  GoogleAuthService._();

  static bool get isSupported =>
      kIsWeb || defaultTargetPlatform == TargetPlatform.android;

  static Future<String?> signInAndGetIdToken() async {
    if (!isSupported) {
      throw UnsupportedError(
        'El inicio con Google está disponible en Android y Web.',
      );
    }
    final firebaseAuth = FirebaseAuth.instance;
    if (kIsWeb) {
      final result = await firebaseAuth.signInWithPopup(GoogleAuthProvider());
      return result.user?.getIdToken();
    }

    final account = await GoogleSignIn().signIn();
    if (account == null) return null;
    final googleAuth = await account.authentication;
    final credential = GoogleAuthProvider.credential(
      idToken: googleAuth.idToken,
      accessToken: googleAuth.accessToken,
    );
    final result = await firebaseAuth.signInWithCredential(credential);
    return result.user?.getIdToken();
  }
}
