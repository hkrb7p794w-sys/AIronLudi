import 'dart:convert';
import 'dart:math';

import 'package:coach_core/coach_core.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

/// Anbieter, mit deren Konto man sich anmelden kann; [name] steht so auch in der Anfrage an den Worker.
enum SsoProvider {
  apple('Apple'),
  google('Google');

  const SsoProvider(this.title);

  final String title;
}

/// Bestätigung eines Anbieters für den Worker (`worker/src/sso.ts`).
@immutable
final class SsoCredential {
  const SsoCredential({
    required this.provider,
    required this.idToken,
    required this.nonce,
    this.displayName = '',
    this.authorizationCode,
  });

  final SsoProvider provider;
  final String idToken;

  /// Zufallszahl dieser Anmeldung; der Anbieter kennt nur ihren SHA-256.
  final String nonce;

  /// Name als Vorschlag für das neue Konto; Apple nennt ihn nur beim ersten Mal.
  final String displayName;

  /// Einmal-Code von Apple (fünf Minuten gültig); der Worker widerruft damit beim Löschen die Anmeldung.
  final String? authorizationCode;

  Map<String, Object?> toJson() => {'provider': provider.name, 'idToken': idToken, 'nonce': nonce};
}

final class SsoException implements Exception {
  const SsoException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Angaben des Store-Builds (`--dart-define=…`). Es sind öffentliche Kennungen, keine Geheimnisse.
@immutable
final class SsoConfig {
  const SsoConfig({this.server = '', this.apple = false, this.googleServerClientId = '', this.googleIosClientId = ''});

  static const fromBuild = SsoConfig(
    server: String.fromEnvironment('SSO_SERVER'),
    apple: bool.fromEnvironment('SSO_APPLE'),
    googleServerClientId: String.fromEnvironment('SSO_GOOGLE_SERVER_CLIENT_ID'),
    googleIosClientId: String.fromEnvironment('SSO_GOOGLE_IOS_CLIENT_ID'),
  );

  /// Adresse des Workers, an dem sich alle anmelden.
  final String server;

  /// Der Build trägt die Berechtigung „Sign in with Apple“.
  final bool apple;
  final String googleServerClientId;

  /// Nur iOS; braucht zusätzlich das Link-Schema mit der umgedrehten Kennung in `Info.plist`.
  final String googleIosClientId;

  /// Womit man sich in diesem Build anmelden kann. Ohne Server oder in der privaten App: nichts, dann gelten Benutzername
  /// und Einladung.
  Set<SsoProvider> providers({required AppEdition edition, required TargetPlatform platform}) => {
    if (edition.hasOpenSignIn && server.isNotEmpty) ...[
      if (apple && platform == TargetPlatform.iOS) SsoProvider.apple,
      if (googleServerClientId.isNotEmpty &&
          (platform == TargetPlatform.android || (platform == TargetPlatform.iOS && googleIosClientId.isNotEmpty)))
        SsoProvider.google,
    ],
  };
}

/// Fragt Apple bzw. Google nach einer Bestätigung; in Tests ersetzt.
abstract interface class SsoSignIn {
  Set<SsoProvider> get providers;

  String get server;

  /// `null`, wenn die Person abbricht; sonst [SsoException] mit einem Text für die Anzeige.
  Future<SsoCredential?> signIn(SsoProvider provider);
}

final class PlatformSsoSignIn implements SsoSignIn {
  PlatformSsoSignIn({required AppEdition edition, this._config = SsoConfig.fromBuild})
    : providers = _config.providers(edition: edition, platform: defaultTargetPlatform);

  final SsoConfig _config;

  @override
  final Set<SsoProvider> providers;

  @override
  String get server => _config.server;

  // Google lässt sich je App-Start nur einmal einrichten, die Zufallszahl gilt deshalb bis zum Neustart. Auch nach einem
  // Benutzerwechsel mit neuem Dienst darf es nicht noch einmal geschehen.
  static final String _googleNonce = newNonce();
  static Future<void>? _googleReady;

  static String newNonce() {
    final random = Random.secure();
    return base64UrlEncode([for (var i = 0; i < 32; i++) random.nextInt(256)]).replaceAll('=', '');
  }

  static String nonceHash(String nonce) => sha256.convert(utf8.encode(nonce)).toString();

  static const _failed = 'Die Anmeldung hat nicht geklappt. Bitte versuche es noch einmal.';

  @override
  Future<SsoCredential?> signIn(SsoProvider provider) => switch (provider) {
    SsoProvider.apple => _apple(),
    SsoProvider.google => _google(),
  };

  Future<SsoCredential?> _apple() async {
    final nonce = newNonce();
    try {
      // Nur der Name; die E-Mail braucht die App nicht.
      final credential = await SignInWithApple.getAppleIDCredential(
        scopes: [AppleIDAuthorizationScopes.fullName],
        nonce: nonceHash(nonce),
      );
      final token = credential.identityToken;
      if (token == null) throw const SsoException(_failed);
      return SsoCredential(
        provider: SsoProvider.apple,
        idToken: token,
        nonce: nonce,
        displayName: [credential.givenName, credential.familyName].nonNulls.join(' ').trim(),
        authorizationCode: credential.authorizationCode,
      );
    } on SignInWithAppleAuthorizationException catch (error) {
      if (error.code == AuthorizationErrorCode.canceled) return null;
      throw const SsoException(_failed);
    } on SignInWithAppleException {
      throw const SsoException(_failed);
    }
  }

  Future<SsoCredential?> _google() async {
    try {
      await _prepareGoogle();
      final account = await GoogleSignIn.instance.authenticate();
      final token = account.authentication.idToken;
      if (token == null) throw const SsoException(_failed);
      return SsoCredential(
        provider: SsoProvider.google,
        idToken: token,
        nonce: _googleNonce,
        displayName: account.displayName ?? '',
      );
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return null;
      throw const SsoException(_failed);
    }
  }

  Future<void> _prepareGoogle() async {
    final ready = _googleReady ??= GoogleSignIn.instance.initialize(
      clientId: defaultTargetPlatform == TargetPlatform.iOS ? _config.googleIosClientId : null,
      serverClientId: _config.googleServerClientId,
      nonce: nonceHash(_googleNonce),
    );
    try {
      await ready;
    } on Object {
      _googleReady = null;
      rethrow;
    }
  }
}
