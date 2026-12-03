// Le numéro affiché dans FLŌ (Réglages, sauvegardes) suit celui de la release.
import 'dart:io';

import 'package:flo/core/version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('floVersion = version du pubspec', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(r'^version:\s*([0-9.]+)', multiLine: true).firstMatch(pubspec)!.group(1);
    expect(floVersion, version, reason: 'mettre à jour lib/core/version.dart avec pubspec.yaml');
  });
}
