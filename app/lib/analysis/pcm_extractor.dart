import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:media_kit/media_kit.dart';

/// Fréquence d'échantillonnage de l'analyse (mono) : assez pour le tempo,
/// l'énergie et la tonalité, et 4 fois moins de données qu'en 44,1 kHz.
const analysisSampleRate = 11025;

/// Décode un fichier audio en PCM mono 16 bits avec libmpv (le lecteur déjà
/// intégré à FLŌ), plus vite que le temps réel, sans rien jouer.
Future<Int16List?> decodeToPcm(String source, String tempWav, {Duration timeout = const Duration(minutes: 3)}) async {
  final player = Player(configuration: const PlayerConfiguration(title: 'FLŌ analyse', logLevel: MPVLogLevel.error));
  try {
    final native = player.platform;
    if (native is! NativePlayer) return null;
    final out = File(tempWav);
    if (out.existsSync()) out.deleteSync();
    for (final (k, v) in [
      ('ao', 'pcm'),
      ('ao-pcm-file', tempWav),
      ('ao-pcm-waveheader', 'yes'),
      ('untimed', 'yes'),
      ('audio-samplerate', '$analysisSampleRate'),
      ('audio-channels', 'mono'),
      ('audio-format', 's16'),
      ('vid', 'no'),
      ('audio-pitch-correction', 'no'),
    ]) {
      await native.setProperty(k, v);
    }
    await player.setVolume(100);
    final done = player.stream.completed.firstWhere((c) => c);
    await player.open(Media(source), play: true);
    await done.timeout(timeout);
    await player.stop();
    return readWavPcm16(out);
  } on TimeoutException {
    return null;
  } finally {
    await player.dispose();
    try {
      File(tempWav).deleteSync();
    } catch (_) {}
  }
}

/// Lit les échantillons d'un WAV PCM 16 bits (en-tête de longueur variable).
Int16List? readWavPcm16(File f) {
  if (!f.existsSync()) return null;
  final bytes = f.readAsBytesSync();
  if (bytes.length < 44) return null;
  final data = ByteData.sublistView(bytes);
  var pos = 12;
  while (pos + 8 <= bytes.length) {
    final id = String.fromCharCodes(bytes.sublist(pos, pos + 4));
    var size = data.getUint32(pos + 4, Endian.little);
    if (id == 'data') {
      // mpv écrit une taille provisoire (0 ou max) quand le flux n'est pas fermé proprement.
      if (size == 0 || pos + 8 + size > bytes.length) size = bytes.length - pos - 8;
      final n = size ~/ 2;
      final out = Int16List(n);
      for (var i = 0; i < n; i++) {
        out[i] = data.getInt16(pos + 8 + i * 2, Endian.little);
      }
      return out;
    }
    pos += 8 + size + (size.isOdd ? 1 : 0);
  }
  return null;
}
