import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:win32/win32.dart' as win;

/// Espace minimal à toujours laisser libre sur l'appareil.
const minDeviceFreeBytes = 1024 * 1024 * 1024;

/// Espace libre (octets) sur le volume qui contient [path], ou null si inconnu.
Future<int?> freeDiskSpace(String path) async {
  try {
    if (Platform.isWindows) {
      final int? bytes = using<int?>((arena) {
        final free = arena<Uint64>();
        final ok = win.SHGetDiskFreeSpaceEx(arena.pcwstr(path), free, null, null);
        return ok ? free.value : null;
      });
      return bytes;
    }
    if (Platform.isIOS || Platform.isMacOS || Platform.isAndroid) {
      final free = await const MethodChannel('flo/system').invokeMethod<int>('freeSpace', {'path': path});
      if (free != null || !Platform.isAndroid) return free;
    }
    if (Platform.isLinux || Platform.isAndroid) {
      final r = await Process.run('df', ['-Pk', path]);
      final lines = (r.stdout as String).trim().split('\n');
      if (lines.length >= 2) {
        final cols = lines.last.split(RegExp(r'\s+'));
        final kb = int.tryParse(cols.length > 3 ? cols[3] : '');
        if (kb != null) return kb * 1024;
      }
    }
  } catch (_) {}
  return null;
}

/// Garde l'écran allumé (et quelques secondes de plus en arrière-plan) pendant
/// un long téléchargement, sur téléphone.
Future<void> keepAwake(bool on) async {
  if (!Platform.isIOS && !Platform.isAndroid) return;
  try {
    await const MethodChannel('flo/system').invokeMethod<void>('keepAwake', {'on': on});
  } catch (_) {}
}

/// Résultat de la vérification d'espace avant un import.
enum StorageVerdict { ok, overLimit, overDevice }

/// Plan d'import : ce qui sera copié, l'espace nécessaire et ce qui tient.
class ImportPlan {
  ImportPlan({
    required this.files,
    required this.toCopy,
    required this.alreadyKnown,
    required this.libraryUsed,
    required this.limitBytes,
    required this.deviceFree,
  });

  /// Tous les fichiers pris en charge trouvés (hors déjà présents).
  final List<String> files;

  /// Fichiers à copier, avec leur taille (les autres sont seulement référencés).
  final Map<String, int> toCopy;
  final int alreadyKnown;

  /// Espace déjà occupé par la musique stockée par FLŌ.
  final int libraryUsed;

  /// Limite réglée (null = illimitée).
  final int? limitBytes;

  /// Espace libre sur l'appareil (null = inconnu).
  final int? deviceFree;

  int get bytesToCopy => toCopy.values.fold(0, (a, b) => a + b);

  /// Octets encore copiables avant d'atteindre la limite ou le minimum libre.
  int? get budget {
    int? b;
    if (limitBytes != null) b = limitBytes! - libraryUsed;
    if (deviceFree != null) {
      final d = deviceFree! - minDeviceFreeBytes;
      b = b == null ? d : (d < b ? d : b);
    }
    return b == null ? null : (b < 0 ? 0 : b);
  }

  StorageVerdict get verdict {
    final need = bytesToCopy;
    if (need == 0) return StorageVerdict.ok;
    if (deviceFree != null && need > deviceFree! - minDeviceFreeBytes) return StorageVerdict.overDevice;
    if (limitBytes != null && libraryUsed + need > limitBytes!) return StorageVerdict.overLimit;
    return StorageVerdict.ok;
  }

  /// Fichiers qui tiennent dans le budget (ordre d'origine conservé ;
  /// les fichiers seulement référencés tiennent toujours).
  List<String> fitting() {
    final b = budget;
    if (b == null) return files;
    var used = 0;
    final out = <String>[];
    for (final f in files) {
      final size = toCopy[f];
      if (size == null) {
        out.add(f);
      } else if (used + size <= b) {
        used += size;
        out.add(f);
      }
    }
    return out;
  }
}
