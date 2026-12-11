import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

class GoogleAuthResult {
  final String? idToken;
  final bool isNewUser;

  const GoogleAuthResult({required this.idToken, required this.isNewUser});
}

class GoogleAuthService {
  GoogleAuthService._();

  static bool get isSupported =>
      kIsWeb || defaultTargetPlatform == TargetPlatform.android;

  static Future<GoogleAuthResult?> authenticate() async {
    if (!isSupported) {
      throw UnsupportedError(
        'El inicio con Google está disponible en Android y Web.',
      );
    }
    final firebaseAuth = FirebaseAuth.instance;
    if (kIsWeb) {
      final result = await firebaseAuth.signInWithPopup(GoogleAuthProvider());
      final user = result.user;
      if (user == null) return null;
      return GoogleAuthResult(
        idToken: await user.getIdToken(),
        isNewUser: result.additionalUserInfo?.isNewUser ?? false,
      );
    }

    final account = await GoogleSignIn().signIn();
    if (account == null) return null;
    final googleAuth = await account.authentication;
    final credential = GoogleAuthProvider.credential(
      idToken: googleAuth.idToken,
      accessToken: googleAuth.accessToken,
    );
    final result = await firebaseAuth.signInWithCredential(credential);
    final user = result.user;
    if (user == null) return null;
    return GoogleAuthResult(
      idToken: await user.getIdToken(),
      isNewUser: result.additionalUserInfo?.isNewUser ?? false,
    );
  }

  static Future<void> signOut() => FirebaseAuth.instance.signOut();
}
