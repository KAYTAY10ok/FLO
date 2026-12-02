import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/settings.dart';
import '../core/youtube.dart';

/// Connexion Google officielle (OAuth 2 + PKCE), dans le navigateur du système :
/// FLŌ ne voit jamais ton mot de passe.
/// - Windows : redirection vers un petit serveur local (127.0.0.1) ;
/// - iPhone : ASWebAuthenticationSession (fenêtre de connexion sécurisée d'Apple).
class GoogleSignIn {
  const GoogleSignIn._();

  static bool configured(Settings s) =>
      Platform.isIOS ? s.googleIosClientId.isNotEmpty : s.googleDesktopClientId.isNotEmpty;

  static Future<(YouTubeClient, YouTubeTokens)> signIn(Settings s) async {
    final (verifier, challenge) = pkcePair();
    final state = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    if (Platform.isIOS) {
      final scheme = GoogleOAuthConfig.reversedClientId(s.googleIosClientId);
      final client = YouTubeClient(GoogleOAuthConfig(clientId: s.googleIosClientId, redirectUri: '$scheme:/oauth2redirect'));
      final callback = await const MethodChannel('flo/system').invokeMethod<String>('webAuth', {
        'url': client.authorizationUrl(challenge: challenge, state: state).toString(),
        'scheme': scheme,
      });
      if (callback == null) throw YouTubeAuthException('Connexion annulée');
      return (client, await client.exchangeCode(_code(Uri.parse(callback), state), verifier));
    }

    // Bureau : serveur local éphémère qui reçoit la redirection.
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    try {
      final client = YouTubeClient(GoogleOAuthConfig(
        clientId: s.googleDesktopClientId,
        clientSecret: s.googleDesktopClientSecret,
        redirectUri: 'http://127.0.0.1:${server.port}',
      ));
      await launchUrl(client.authorizationUrl(challenge: challenge, state: state), mode: LaunchMode.externalApplication);
      final request = await server.first.timeout(const Duration(minutes: 5), onTimeout: () => throw YouTubeAuthException('Délai de connexion dépassé'));
      final uri = request.uri;
      request.response
        ..statusCode = 200
        ..headers.contentType = ContentType.html
        ..write('<html><body style="font-family:sans-serif;background:#0B0E1A;color:#E8ECFF;display:flex;align-items:center;justify-content:center;height:100vh">'
            '<div><h2>FLŌ est connecté à YouTube</h2><p>Tu peux fermer cette page et revenir dans FLŌ.</p></div></body></html>');
      await request.response.close();
      return (client, await client.exchangeCode(_code(uri, state), verifier));
    } finally {
      await server.close(force: true);
    }
  }

  static String _code(Uri uri, String state) {
    final error = uri.queryParameters['error'];
    if (error != null) throw YouTubeAuthException(error == 'access_denied' ? 'Connexion refusée' : error);
    if (uri.queryParameters['state'] != state) throw YouTubeAuthException('Réponse de connexion invalide');
    final code = uri.queryParameters['code'];
    if (code == null) throw YouTubeAuthException('Connexion annulée');
    return code;
  }

  /// Client correspondant à la plateforme courante (pour rafraîchir les jetons).
  static YouTubeClient clientFor(Settings s) => Platform.isIOS
      ? YouTubeClient(GoogleOAuthConfig(clientId: s.googleIosClientId, redirectUri: '${GoogleOAuthConfig.reversedClientId(s.googleIosClientId)}:/oauth2redirect'))
      : YouTubeClient(GoogleOAuthConfig(clientId: s.googleDesktopClientId, clientSecret: s.googleDesktopClientSecret, redirectUri: 'http://127.0.0.1'));
}
