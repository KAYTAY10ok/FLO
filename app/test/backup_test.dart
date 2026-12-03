// Sauvegarde / restauration : passer d'une installation à une autre
// (Sideloadly → SideStore, autre appareil) sans rien perdre.
import 'dart:io';

import 'package:flo/core/backup.dart';
import 'package:flo/core/database.dart';
import 'package:flo/core/library.dart';
import 'package:flo/core/paths.dart';
import 'package:flo/core/settings.dart';
import 'package:flo/core/smart_import.dart';
import 'package:flo/core/tiktok.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory oldRoot;
  late Directory newRoot;

  setUp(() {
    oldRoot = Directory.systemTemp.createTempSync('flo_old_install');
    newRoot = Directory.systemTemp.createTempSync('flo_new_install');
  });
  tearDown(() {
    oldRoot.deleteSync(recursive: true);
    newRoot.deleteSync(recursive: true);
  });

  test('tout est retrouvé dans la nouvelle installation', () async {
    // Ancienne installation : musique, son TikTok, playlist, compte, réglages.
    SharedPreferences.setMockInitialValues({'onboardingDone': true, 'language': 'fr', 'tiktokOffline': 100, 'volume': 0.8, 'importedExports': ['a|1']});
    final settings = await Settings.load();
    final oldPaths = FloPaths.forTest(oldRoot);
    final db = FloDatabase.open(oldPaths.databasePath);
    final library = Library(db, oldPaths, settings);
    final song = File(p.join(oldPaths.musicDir.path, 'Lune Rouge - Nuit Bleue.mp3'))..writeAsBytesSync(List.filled(4096, 7));
    final id = db.insertTrack(path: oldPaths.encode(song.path), title: 'Nuit Bleue', artist: 'Lune Rouge', album: 'Nuit', durationMs: 200000);
    db.createPlaylist('Soirée', trackIds: [id]);
    final account = db.createAccount(SocialPlatform.tiktok, '@demo', avatar: 'avatar-abc.jpg', auth: '{"session":"cookies","uniqueId":"demo","nickname":"Démo"}');
    File(p.join(oldPaths.artworkDir.path, 'avatar-abc.jpg')).writeAsBytesSync([1, 2, 3]);
    await library.addCloudSounds([const TikTokSound(id: '7000000001', title: 'son original', author: 'lina')], accountId: account);
    library.reload();
    expect(library.tracks.length, 2);

    final backup = Backup(oldPaths);
    final size = backup.measure();
    expect(size.files, 2, reason: 'une musique, une image');
    final file = await backup.create(db: db, destDir: p.join(oldRoot.path, 'out'), version: '1.8.0');
    expect(p.extension(file.path), '.flo');
    final info = Backup.inspect(file.path)!;
    expect(info.version, '1.8.0');
    expect(info.files, 2);
    db.dispose();

    // Nouvelle installation : autre dossier, réglages vides.
    SharedPreferences.setMockInitialValues({});
    final newPaths = FloPaths.forTest(newRoot);
    final restore = Backup(newPaths);
    await restore.stage(file.path);
    expect(restore.pendingFile.existsSync(), isTrue);
    // Redémarrage : restaurée avant l'ouverture de la base.
    expect(await restore.applyPending(), isTrue);
    expect(restore.pendingFile.existsSync(), isFalse);
    expect(Backup.justRestored, isTrue);

    final settings2 = await Settings.load();
    expect(settings2.tiktokOffline, 100);
    expect(settings2.importedExports, ['a|1']);
    final db2 = FloDatabase.open(newPaths.databasePath);
    final library2 = Library(db2, newPaths, settings2);
    expect(library2.tracks.map((t) => t.title), containsAll(['Nuit Bleue', 'son original']));
    final restored = library2.tracks.firstWhere((t) => t.title == 'Nuit Bleue');
    expect(library2.fileExists(restored), isTrue, reason: 'musique retrouvée dans le nouveau dossier');
    expect(File(library2.paths.resolve(restored.path)).lengthSync(), 4096);
    expect(library2.playlists.single.name, 'Soirée');
    final a = db2.accounts().single;
    expect(a.displayName, 'Démo');
    expect(a.auth, contains('cookies'), reason: 'compte TikTok toujours connecté');
    expect(File(p.join(newPaths.artworkDir.path, 'avatar-abc.jpg')).existsSync(), isTrue);
    expect(library2.isCloud(library2.tracks.firstWhere((t) => t.title == 'son original')), isTrue);
    db2.dispose();
  });

  test('un autre fichier n\'est pas pris pour une sauvegarde', () async {
    final notBackup = File(p.join(oldRoot.path, 'musique.zip'))..writeAsBytesSync(List.filled(100, 1));
    expect(Backup.inspect(notBackup.path), isNull);
    await expectLater(Backup(FloPaths.forTest(newRoot)).stage(notBackup.path), throwsFormatException);
  });
}
