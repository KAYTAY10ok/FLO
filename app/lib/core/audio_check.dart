/// Reconnaît un fichier audio (ou vidéo avec son) à ses premiers octets.
/// Sert à rejeter une page d'erreur (HTML, JSON) reçue à la place du son,
/// que le lecteur refuserait (« Failed to recognize file format »).
bool isAudioFile(List<int> head) {
  if (head.length < 12) return false;
  bool at(int i, String s) {
    for (var k = 0; k < s.length; k++) {
      if (i + k >= head.length || head[i + k] != s.codeUnitAt(k)) return false;
    }
    return true;
  }

  if (at(0, 'ID3')) return true; // MP3 avec étiquettes
  if (head[0] == 0xFF && (head[1] & 0xE0) == 0xE0) return true; // trame MP3 / AAC (ADTS)
  if (at(4, 'ftyp')) return true; // M4A, MP4
  if (at(0, 'OggS') || at(0, 'fLaC') || at(0, 'RIFF') || at(0, 'FORM')) return true;
  if (head[0] == 0x1A && head[1] == 0x45 && head[2] == 0xDF && head[3] == 0xA3) return true; // WebM / MKA
  return false;
}

/// Extension de fichier selon le contenu (pour un nom de fichier correct).
String audioExtension(List<int> head) {
  bool at(int i, String s) => head.length >= i + s.length && String.fromCharCodes(head.sublist(i, i + s.length)) == s;
  if (at(4, 'ftyp')) {
    final brand = head.length >= 12 ? String.fromCharCodes(head.sublist(8, 12)) : '';
    return brand.startsWith('M4A') ? '.m4a' : '.mp4';
  }
  if (at(0, 'OggS')) return '.ogg';
  if (at(0, 'fLaC')) return '.flac';
  if (at(0, 'RIFF')) return '.wav';
  if (head.length >= 4 && head[0] == 0x1A && head[1] == 0x45) return '.webm';
  return '.mp3';
}
