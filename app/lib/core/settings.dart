import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../player/crossfade.dart';

enum FloThemeMode { adaptive, dark, oled, light, glass, system }

enum ImportMode { copy, reference }

enum EqPreset { flat, bass, vocal, treble, rock, electronic, acoustic, night, custom }

/// Réglages persistants. Chaque valeur a un défaut et peut être réinitialisée.
class Settings extends ChangeNotifier {
  Settings(this._prefs);

  final SharedPreferences _prefs;

  static Future<Settings> load() async => Settings(await SharedPreferences.getInstance());

  T _enum<T extends Enum>(String key, List<T> values, T def) {
    final name = _prefs.getString(key);
    return values.firstWhere((v) => v.name == name, orElse: () => def);
  }

  Future<void> _set(String key, Object value) async {
    switch (value) {
      case bool b:
        await _prefs.setBool(key, b);
      case int i:
        await _prefs.setInt(key, i);
      case double d:
        await _prefs.setDouble(key, d);
      case String s:
        await _prefs.setString(key, s);
      case Enum e:
        await _prefs.setString(key, e.name);
    }
    notifyListeners();
  }

  // ------------------------------------------------------------ Apparence
  FloThemeMode get themeMode => _enum('themeMode', FloThemeMode.values, FloThemeMode.glass);
  set themeMode(FloThemeMode v) => _set('themeMode', v);

  /// Intensité des animations, du flou et des couleurs (0..1).
  double get animationIntensity => _prefs.getDouble('animationIntensity') ?? 1.0;
  set animationIntensity(double v) => _set('animationIntensity', v);
  double get blurIntensity => _prefs.getDouble('blurIntensity') ?? 1.0;
  set blurIntensity(double v) => _set('blurIntensity', v);
  double get colorIntensity => _prefs.getDouble('colorIntensity') ?? 1.0;
  set colorIntensity(double v) => _set('colorIntensity', v);
  bool get reduceMotion => _prefs.getBool('reduceMotion') ?? false;
  set reduceMotion(bool v) => _set('reduceMotion', v);
  double get textScale => _prefs.getDouble('textScale') ?? 1.0;
  set textScale(double v) => _set('textScale', v);

  /// 'fr', 'en' ou 'system'.
  String get language => _prefs.getString('language') ?? 'system';
  set language(String v) => _set('language', v);

  // ---------------------------------------------------------------- Audio
  RemixMode get remixMode => _enum('remixMode', RemixMode.values, RemixMode.smooth);
  set remixMode(RemixMode v) => _set('remixMode', v);
  int get crossfadeSeconds => _prefs.getInt('crossfadeSeconds') ?? 6;
  set crossfadeSeconds(int v) => _set('crossfadeSeconds', v.clamp(0, 20));
  bool get normalize => _prefs.getBool('normalize') ?? false;
  set normalize(bool v) => _set('normalize', v);
  bool get limiter => _prefs.getBool('limiter') ?? true;
  set limiter(bool v) => _set('limiter', v);
  EqPreset get eqPreset => _enum('eqPreset', EqPreset.values, EqPreset.flat);
  set eqPreset(EqPreset v) => _set('eqPreset', v);

  /// Gains (dB) de l'égaliseur personnalisé, une valeur par bande.
  List<double> get customEq {
    final raw = _prefs.getString('customEq');
    final values = raw?.split(',').map(double.tryParse).whereType<double>().toList() ?? const <double>[];
    return values.length == 5 ? values : List.filled(5, 0);
  }

  set customEq(List<double> v) => _set('customEq', v.map((g) => g.clamp(-12, 12).toStringAsFixed(1)).join(','));
  /// Analyse audio en arrière-plan (tempo, tonalité, énergie) pour AutoRemix.
  bool get autoAnalyze => _prefs.getBool('autoAnalyze') ?? true;
  set autoAnalyze(bool v) => _set('autoAnalyze', v);

  bool get smartQueue => _prefs.getBool('smartQueue') ?? true;
  set smartQueue(bool v) => _set('smartQueue', v);
  bool get skipMissing => _prefs.getBool('skipMissing') ?? true;
  set skipMissing(bool v) => _set('skipMissing', v);
  double get volume => _prefs.getDouble('volume') ?? 1.0;
  set volume(double v) => _prefs.setDouble('volume', v); // sans notification (fréquent)

  // ------------------------------------------------------------ Bibliothèque
  ImportMode get importMode =>
      _enum('importMode', ImportMode.values, defaultTargetPlatform == TargetPlatform.iOS ? ImportMode.copy : ImportMode.reference);
  set importMode(ImportMode v) => _set('importMode', v);
  /// Limite d'espace pour la musique stockée par FLŌ, en Go (0 = illimitée).
  int get storageLimitGb => _prefs.getInt('storageLimitGb') ?? 10;
  set storageLimitGb(int v) => _set('storageLimitGb', v < 0 ? 0 : v);

  // ----------------------------------------------------- Comptes et téléchargements

  /// Identifiants OAuth Google (Google Cloud Console, gratuits) pour YouTube.
  String get googleDesktopClientId => _prefs.getString('googleDesktopClientId') ?? '';
  set googleDesktopClientId(String v) => _set('googleDesktopClientId', v.trim());
  String get googleDesktopClientSecret => _prefs.getString('googleDesktopClientSecret') ?? '';
  set googleDesktopClientSecret(String v) => _set('googleDesktopClientSecret', v.trim());
  String get googleIosClientId => _prefs.getString('googleIosClientId') ?? '';
  set googleIosClientId(String v) => _set('googleIosClientId', v.trim());

  /// Téléchargement automatique des favoris des comptes (PC).
  bool get autoDownload => _prefs.getBool('autoDownload') ?? false;
  set autoDownload(bool v) => _set('autoDownload', v);

  /// Demande d'export TikTok (ms) : FLŌ guette le fichier pendant 30 jours.
  int get tiktokExportRequestedAt => _prefs.getInt('tiktokExportRequestedAt') ?? 0;
  set tiktokExportRequestedAt(int v) => _set('tiktokExportRequestedAt', v);

  /// Conseils TikTok (connexion, liens, Partager › FLŌ) déjà montrés.
  bool get tiktokTipsSeen => _prefs.getBool('tiktokTipsSeen') ?? false;
  set tiktokTipsSeen(bool v) => _set('tiktokTipsSeen', v);

  /// Dernier export TikTok importé (ms) : nouvelle demande automatique au plus
  /// une fois par semaine ensuite, pour les nouveaux favoris.
  int get tiktokExportImportedAt => _prefs.getInt('tiktokExportImportedAt') ?? 0;
  set tiktokExportImportedAt(int v) => _set('tiktokExportImportedAt', v);

  /// Exports TikTok déjà importés (chemin|taille), pour ne pas les relire.
  /// Liens envoyés à FLŌ pas encore ajoutés (gardés si l'app est fermée).
  List<String> get shareQueue => _prefs.getStringList('shareQueue') ?? const [];
  set shareQueue(List<String> v) => _prefs.setStringList('shareQueue', v);

  /// Téléchargements des sons mis en pause par l'utilisateur.
  bool get downloadsPaused => _prefs.getBool('downloadsPaused') ?? false;
  set downloadsPaused(bool v) => _prefs.setBool('downloadsPaused', v);

  /// Autorisation des notifications déjà demandée (iPhone).
  bool get notificationsAsked => _prefs.getBool('notificationsAsked') ?? false;
  set notificationsAsked(bool v) => _prefs.setBool('notificationsAsked', v);

  List<String> get importedExports => _prefs.getStringList('importedExports') ?? const [];
  set importedExports(List<String> v) {
    _prefs.setStringList('importedExports', v);
    notifyListeners();
  }

  /// Sons favoris TikTok gardés hors ligne automatiquement (les plus récents) ; 0 = aucun.
  int get tiktokOffline => _prefs.getInt('tiktokOffline') ?? 50;
  set tiktokOffline(int v) => _set('tiktokOffline', v);

  /// Navigateur dont yt-dlp reprend la session (pour les vidéos privées) : '' = aucun.
  String get cookiesBrowser => _prefs.getString('cookiesBrowser') ?? '';
  set cookiesBrowser(String v) => _set('cookiesBrowser', v);

  /// Dossier où copier aussi les téléchargements (ex. iCloud Drive pour l'iPhone).
  String get syncFolder => _prefs.getString('syncFolder') ?? '';
  set syncFolder(String v) => _set('syncFolder', v);

  bool get autoGroupDuplicates => _prefs.getBool('autoGroupDuplicates') ?? false;
  set autoGroupDuplicates(bool v) => _set('autoGroupDuplicates', v);

  // ---------------------------------------------------------- Confidentialité
  bool get keepHistory => _prefs.getBool('keepHistory') ?? true;
  set keepHistory(bool v) => _set('keepHistory', v);
  bool get keepSearchHistory => _prefs.getBool('keepSearchHistory') ?? true;
  set keepSearchHistory(bool v) => _set('keepSearchHistory', v);
  bool get recommendations => _prefs.getBool('recommendations') ?? true;
  set recommendations(bool v) => _set('recommendations', v);

  /// Private Mode : coupe historique, recherches et recommandations.
  bool get privateMode => !keepHistory && !keepSearchHistory && !recommendations;
  Future<void> setPrivateMode(bool v) async {
    await _prefs.setBool('keepHistory', !v);
    await _prefs.setBool('keepSearchHistory', !v);
    await _prefs.setBool('recommendations', !v);
    notifyListeners();
  }

  // ---------------------------------------------------------------- Windows
  double get miniPlayerOpacity => _prefs.getDouble('miniPlayerOpacity') ?? 1.0;
  set miniPlayerOpacity(double v) => _set('miniPlayerOpacity', v.clamp(0.3, 1.0));

  // ----------------------------------------------------------------- Divers
  bool get onboardingDone => _prefs.getBool('onboardingDone') ?? false;
  set onboardingDone(bool v) => _set('onboardingDone', v);

  /// État de lecture sauvegardé (JSON).
  String? get playbackState => _prefs.getString('playbackState');
  set playbackState(String? v) => v == null ? _prefs.remove('playbackState') : _prefs.setString('playbackState', v);

  static const _sections = {
    'appearance': ['themeMode', 'animationIntensity', 'blurIntensity', 'colorIntensity', 'reduceMotion', 'textScale', 'language'],
    'audio': ['remixMode', 'autoAnalyze', 'crossfadeSeconds', 'normalize', 'limiter', 'eqPreset', 'customEq', 'smartQueue', 'skipMissing'],
    'library': ['importMode', 'autoGroupDuplicates', 'storageLimitGb'],
    'privacy': ['keepHistory', 'keepSearchHistory', 'recommendations'],
    'windows': ['miniPlayerOpacity'],
  };

  Future<void> resetSection(String section) async {
    for (final k in _sections[section] ?? const <String>[]) {
      await _prefs.remove(k);
    }
    notifyListeners();
  }

  /// Export pour la sauvegarde locale.
  Map<String, Object?> toJson() => {
        for (final k in _sections.values.expand((e) => e)) k: _prefs.get(k),
      }..removeWhere((_, v) => v == null);

  Future<void> restoreJson(Map<String, dynamic> json) async {
    for (final e in json.entries) {
      if (!_sections.values.any((l) => l.contains(e.key))) continue;
      final v = e.value;
      if (v is bool) await _prefs.setBool(e.key, v);
      if (v is int) await _prefs.setInt(e.key, v);
      if (v is double) await _prefs.setDouble(e.key, v);
      if (v is String) await _prefs.setString(e.key, v);
    }
    notifyListeners();
  }
}
