import 'dart:math' as math;
import 'dart:typed_data';

/// Résultat de l'analyse d'un titre, utilisé par AutoRemix DJ / Cinematic / Smart
/// et par Smart Queue.
class TrackAnalysis {
  const TrackAnalysis({
    required this.bpm,
    required this.bpmConfidence,
    required this.beatOffset,
    required this.key,
    required this.keyConfidence,
    required this.energy,
    required this.introEnd,
    required this.outroStart,
    required this.duration,
  });

  /// Tempo (battements par minute), ramené entre 70 et 180.
  final double bpm;

  /// 0..1 : netteté de la pulsation (faible = musique sans rythme marqué).
  final double bpmConfidence;

  /// Position du premier temps de la grille.
  final Duration beatOffset;

  /// Tonalité : 0..11 = majeur (do = 0), 12..23 = mineur (la mineur = 21).
  final int key;
  final double keyConfidence;

  /// Énergie moyenne perçue, 0 (calme) .. 1 (très énergique).
  final double energy;

  /// Fin de l'intro calme et début de l'outro (fondu de fin).
  final Duration introEnd;
  final Duration outroStart;
  final Duration duration;

  Duration get beatPeriod => Duration(microseconds: (60e6 / bpm).round());

  /// Position du premier temps de la grille à partir de [from] (inclus).
  Duration nextBeat(Duration from) {
    final p = 60e6 / bpm;
    final t = from.inMicroseconds - beatOffset.inMicroseconds;
    final k = t <= 0 ? 0 : (t / p).ceil();
    return Duration(microseconds: (beatOffset.inMicroseconds + k * p).round());
  }

  /// Dernier temps de la grille avant ou à [at].
  Duration beatBefore(Duration at) {
    final p = 60e6 / bpm;
    final t = at.inMicroseconds - beatOffset.inMicroseconds;
    if (t < 0) return beatOffset;
    return Duration(microseconds: (beatOffset.inMicroseconds + (t / p).floor() * p).round());
  }

  String get camelot => camelotOf(key);
  String get keyName => keyNameOf(key);

  Map<String, Object> toMap() => {
        'bpm': bpm,
        'bpmConfidence': bpmConfidence,
        'beatOffsetMs': beatOffset.inMilliseconds,
        'key': key,
        'keyConfidence': keyConfidence,
        'energy': energy,
        'introEndMs': introEnd.inMilliseconds,
        'outroStartMs': outroStart.inMilliseconds,
        'durationMs': duration.inMilliseconds,
      };

  factory TrackAnalysis.fromMap(Map<String, Object?> m) => TrackAnalysis(
        bpm: (m['bpm'] as num).toDouble(),
        bpmConfidence: (m['bpmConfidence'] as num).toDouble(),
        beatOffset: Duration(milliseconds: (m['beatOffsetMs'] as num).toInt()),
        key: (m['key'] as num).toInt(),
        keyConfidence: (m['keyConfidence'] as num).toDouble(),
        energy: (m['energy'] as num).toDouble(),
        introEnd: Duration(milliseconds: (m['introEndMs'] as num).toInt()),
        outroStart: Duration(milliseconds: (m['outroStartMs'] as num).toInt()),
        duration: Duration(milliseconds: (m['durationMs'] as num).toInt()),
      );
}

const _pitchNames = ['Do', 'Do♯', 'Ré', 'Mi♭', 'Mi', 'Fa', 'Fa♯', 'Sol', 'La♭', 'La', 'Si♭', 'Si'];

String keyNameOf(int key) => key < 12 ? '${_pitchNames[key]} majeur' : '${_pitchNames[key - 12]} mineur';

/// Roue de Camelot (mixage harmonique) : 8B = do majeur, 8A = la mineur.
String camelotOf(int key) {
  if (key < 12) {
    final n = ((key * 7) % 12 + 7) % 12 + 1; // do → 8
    return '${n}B';
  }
  final tonic = key - 12;
  final relativeMajor = (tonic + 3) % 12;
  final n = ((relativeMajor * 7) % 12 + 7) % 12 + 1;
  return '${n}A';
}

/// Distance sur la roue de Camelot : 0 = même tonalité, 1 = compatible.
int camelotDistance(int a, int b) {
  final ca = camelotOf(a), cb = camelotOf(b);
  final na = int.parse(ca.substring(0, ca.length - 1)), nb = int.parse(cb.substring(0, cb.length - 1));
  final ring = math.min((na - nb).abs(), 12 - (na - nb).abs());
  final sameMode = ca.endsWith('A') == cb.endsWith('A');
  if (sameMode) return ring;
  return ring == 0 ? 1 : ring + 1; // relatif majeur/mineur = 1
}

// ----------------------------------------------------------------------- FFT

void _fft(Float64List re, Float64List im) {
  final n = re.length;
  for (var i = 1, j = 0; i < n; i++) {
    var bit = n >> 1;
    for (; (j & bit) != 0; bit >>= 1) {
      j ^= bit;
    }
    j ^= bit;
    if (i < j) {
      final tr = re[i];
      re[i] = re[j];
      re[j] = tr;
      final ti = im[i];
      im[i] = im[j];
      im[j] = ti;
    }
  }
  for (var len = 2; len <= n; len <<= 1) {
    final ang = -2 * math.pi / len;
    final wr = math.cos(ang), wi = math.sin(ang);
    for (var i = 0; i < n; i += len) {
      var cr = 1.0, ci = 0.0;
      for (var k = 0; k < len >> 1; k++) {
        final ar = re[i + k + (len >> 1)], ai = im[i + k + (len >> 1)];
        final vr = ar * cr - ai * ci, vi = ar * ci + ai * cr;
        re[i + k + (len >> 1)] = re[i + k] - vr;
        im[i + k + (len >> 1)] = im[i + k] - vi;
        re[i + k] += vr;
        im[i + k] += vi;
        final nr = cr * wr - ci * wi;
        ci = cr * wi + ci * wr;
        cr = nr;
      }
    }
  }
}

Float64List _hann(int n) => Float64List.fromList([for (var i = 0; i < n; i++) 0.5 - 0.5 * math.cos(2 * math.pi * i / (n - 1))]);

// ------------------------------------------------------------------ Analyse

/// Analyse un signal mono 16 bits. Les signaux de moins de 8 s renvoient null.
TrackAnalysis? analyzePcm(Int16List pcm, int sampleRate) {
  if (pcm.length < sampleRate * 8) return null;
  final samples = Float64List(pcm.length);
  for (var i = 0; i < pcm.length; i++) {
    samples[i] = pcm[i] / 32768.0;
  }
  final duration = Duration(microseconds: (pcm.length / sampleRate * 1e6).round());
  final (bpm, conf, offset) = _tempo(samples, sampleRate);
  final (key, keyConf) = _key(samples, sampleRate);
  final (energy, intro, outro) = _energy(samples, sampleRate, duration);
  return TrackAnalysis(
    bpm: bpm,
    bpmConfidence: conf,
    beatOffset: offset,
    key: key,
    keyConfidence: keyConf,
    energy: energy,
    introEnd: intro,
    outroStart: outro,
    duration: duration,
  );
}

/// Tempo par autocorrélation de l'enveloppe d'attaques (flux spectral),
/// puis phase de la grille par filtre en peigne.
(double, double, Duration) _tempo(Float64List x, int sr) {
  const n = 512, hop = 128;
  final frames = (x.length - n) ~/ hop;
  final win = _hann(n);
  final re = Float64List(n), im = Float64List(n);
  var prev = Float64List(n ~/ 2);
  final env = Float64List(frames);
  for (var f = 0; f < frames; f++) {
    final o = f * hop;
    for (var i = 0; i < n; i++) {
      re[i] = x[o + i] * win[i];
      im[i] = 0;
    }
    _fft(re, im);
    final mag = Float64List(n ~/ 2);
    var flux = 0.0;
    for (var k = 1; k < n ~/ 2; k++) {
      mag[k] = math.log(1 + 100 * math.sqrt(re[k] * re[k] + im[k] * im[k]));
      final d = mag[k] - prev[k];
      if (d > 0) flux += d;
    }
    env[f] = flux;
    prev = mag;
  }
  // Retire la tendance locale (moyenne glissante ~0,4 s) et ne garde que les hausses.
  const w = 16;
  final onset = Float64List(frames);
  var acc = 0.0;
  for (var i = 0; i < frames; i++) {
    acc += env[i];
    if (i >= w) acc -= env[i - w];
    final mean = acc / math.min(i + 1, w);
    onset[i] = math.max(0, env[i] - mean);
  }

  final frameRate = sr / hop;
  double lagFor(double bpm) => 60 * frameRate / bpm;
  final minLag = lagFor(200).floor(), maxLag = lagFor(55).ceil();
  final ac = Float64List(maxLag + 2);
  for (var lag = minLag; lag <= maxLag + 1 && lag < frames; lag++) {
    var s = 0.0;
    for (var i = lag; i < frames; i++) {
      s += onset[i] * onset[i - lag];
    }
    ac[lag] = s / (frames - lag);
  }
  // Préférence douce pour 120 BPM (log-normale, ~1 octave).
  double weighted(int lag) {
    final bpm = 60 * frameRate / lag;
    final z = math.log(bpm / 120) / math.ln2;
    return ac[lag] * math.exp(-0.5 * z * z / (0.9 * 0.9));
  }

  var best = minLag;
  for (var lag = minLag; lag <= maxLag; lag++) {
    if (weighted(lag) > weighted(best)) best = lag;
  }
  // Affinage parabolique autour du pic.
  var lag = best.toDouble();
  if (best > minLag && best < maxLag) {
    final a = ac[best - 1], b = ac[best], c = ac[best + 1];
    final denom = a - 2 * b + c;
    if (denom.abs() > 1e-12) lag = best + 0.5 * (a - c) / denom;
  }
  var bpm = 60 * frameRate / lag;
  while (bpm < 70) {
    bpm *= 2;
  }
  while (bpm > 180) {
    bpm /= 2;
  }

  var mean = 0.0;
  for (var l = minLag; l <= maxLag; l++) {
    mean += ac[l];
  }
  mean /= (maxLag - minLag + 1);
  final conf = mean <= 0 ? 0.0 : ((ac[best] / mean - 1) / 3).clamp(0.0, 1.0);

  // Phase : décalage qui aligne le mieux la grille sur les attaques.
  final period = 60 * frameRate / bpm;
  var bestPhase = 0, bestScore = -1.0;
  for (var ph = 0; ph < period.ceil(); ph++) {
    var s = 0.0;
    for (var t = ph.toDouble(); t < frames; t += period) {
      final i = t.round();
      if (i < frames) s += onset[i];
    }
    if (s > bestScore) {
      bestScore = s;
      bestPhase = ph;
    }
  }
  // Centre de la fenêtre FFT : l'attaque est détectée ~n/2 échantillons plus tard.
  final offsetSec = (bestPhase * hop + n / 2) / sr;
  return (bpm, conf, Duration(microseconds: (offsetSec * 1e6).round()));
}

// Profils de Krumhansl-Kessler.
const _major = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88];
const _minor = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17];

double _corr(List<double> a, List<double> b) {
  final ma = a.reduce((x, y) => x + y) / a.length, mb = b.reduce((x, y) => x + y) / b.length;
  var num = 0.0, da = 0.0, db = 0.0;
  for (var i = 0; i < a.length; i++) {
    num += (a[i] - ma) * (b[i] - mb);
    da += (a[i] - ma) * (a[i] - ma);
    db += (b[i] - mb) * (b[i] - mb);
  }
  return da == 0 || db == 0 ? 0 : num / math.sqrt(da * db);
}

/// Tonalité : chromagramme moyen comparé aux 24 profils majeurs et mineurs.
(int, double) _key(Float64List x, int sr) {
  const n = 4096, hop = 2048;
  final win = _hann(n);
  final re = Float64List(n), im = Float64List(n);
  final chroma = List<double>.filled(12, 0);
  final pcOfBin = List<int>.filled(n ~/ 2, -1);
  for (var k = 1; k < n ~/ 2; k++) {
    final f = k * sr / n;
    if (f < 55 || f > 2000) continue;
    pcOfBin[k] = ((12 * math.log(f / 440) / math.ln2).round() + 69) % 12;
  }
  for (var o = 0; o + n <= x.length; o += hop) {
    for (var i = 0; i < n; i++) {
      re[i] = x[o + i] * win[i];
      im[i] = 0;
    }
    _fft(re, im);
    for (var k = 1; k < n ~/ 2; k++) {
      final pc = pcOfBin[k];
      if (pc < 0) continue;
      chroma[pc] += math.log(1 + math.sqrt(re[k] * re[k] + im[k] * im[k]));
    }
  }
  var bestKey = 0;
  var best = -2.0, second = -2.0;
  for (var tonic = 0; tonic < 12; tonic++) {
    for (final minor in [false, true]) {
      final profile = minor ? _minor : _major;
      final rotated = [for (var i = 0; i < 12; i++) profile[(i - tonic + 12) % 12]];
      final r = _corr(chroma, rotated);
      if (r > best) {
        second = best;
        best = r;
        bestKey = minor ? 12 + tonic : tonic;
      } else if (r > second) {
        second = r;
      }
    }
  }
  return (bestKey, ((best - second) * 5).clamp(0.0, 1.0));
}

/// Énergie (RMS par seconde) : niveau global, fin d'intro, début d'outro.
(double, Duration, Duration) _energy(Float64List x, int sr, Duration duration) {
  final secs = x.length ~/ sr;
  final rms = Float64List(secs);
  for (var s = 0; s < secs; s++) {
    var sum = 0.0;
    for (var i = s * sr; i < (s + 1) * sr; i++) {
      sum += x[i] * x[i];
    }
    rms[s] = math.sqrt(sum / sr);
  }
  final sorted = rms.toList()..sort();
  final loud = sorted[(sorted.length * 0.75).floor().clamp(0, sorted.length - 1)];
  final threshold = loud * 0.6;
  var introEnd = 0;
  while (introEnd < secs && rms[introEnd] < threshold) {
    introEnd++;
  }
  var outroStart = secs;
  while (outroStart > introEnd && rms[outroStart - 1] < threshold) {
    outroStart--;
  }
  final median = sorted[sorted.length ~/ 2];
  final db = 20 * math.log(math.max(median, 1e-6)) / math.ln10;
  final energy = ((db + 32) / 24).clamp(0.0, 1.0); // -32 dBFS → 0, -8 dBFS → 1
  return (
    energy,
    Duration(seconds: introEnd.clamp(0, secs)),
    Duration(seconds: outroStart).compareTo(duration) > 0 ? duration : Duration(seconds: outroStart),
  );
}
