import 'dart:convert';

import 'package:flo/core/audio_check.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('audio reconnu à ses premiers octets ; page d\'erreur refusée', () {
    expect(isAudioFile([...utf8.encode('ID3'), 4, 0, 0, 0, 0, 0, 0, 0, 0, 0]), isTrue);
    expect(isAudioFile([0xFF, 0xFB, 0x90, 0x64, 0, 0, 0, 0, 0, 0, 0, 0]), isTrue, reason: 'trame MP3');
    expect(isAudioFile([0, 0, 0, 0x20, ...utf8.encode('ftypM4A '), 0, 0, 0, 0]), isTrue);
    expect(isAudioFile([0, 0, 0, 0x18, ...utf8.encode('ftypisom'), 0, 0, 0, 0]), isTrue, reason: 'vidéo MP4 avec son');
    expect(isAudioFile(utf8.encode('<!DOCTYPE html><html>')), isFalse);
    expect(isAudioFile(utf8.encode('{"status_code":10204}')), isFalse);
    expect(isAudioFile([1, 2, 3]), isFalse);
    expect(audioExtension([0, 0, 0, 0x20, ...utf8.encode('ftypM4A '), 0, 0, 0, 0]), '.m4a');
    expect(audioExtension([0, 0, 0, 0x18, ...utf8.encode('ftypisom'), 0, 0, 0, 0]), '.mp4');
    expect(audioExtension([...utf8.encode('ID3'), 4, 0, 0, 0, 0, 0, 0, 0, 0, 0]), '.mp3');
  });
}
