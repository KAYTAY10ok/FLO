import 'dart:convert';

import 'package:flo/core/tiktok.dart';
import 'package:flo/ui/i18n.dart';
import 'package:flo/ui/screens/add_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('Données TikTok', () {
    test('liste de sons favoris (format web) : nom, auteur, image, lien audio', () {
      final json = jsonDecode('''
        {"musicList": [
          {"id": "7012", "title": "son original - lina", "authorName": "lina", "original": true, "duration": 42,
           "playUrl": "https://sf16-ies-music.tiktokcdn.com/obj/a.mp3", "coverLarge": "https://p16/lina-large.jpeg", "coverThumb": "https://p16/lina-thumb.jpeg"},
          {"id": "7013", "title": "Nuit Bleue (Slowed)", "authorName": "Lune Rouge", "album": "Nuit Bleue", "duration": 95,
           "playUrl": "https://sf16-ies-music.tiktokcdn.com/obj/b.mp3", "coverMedium": "https://p16/b.jpeg"}
        ], "cursor": "20", "hasMore": true}''');
      final sounds = extractSounds(json);
      expect(sounds.map((s) => s.id), ['7012', '7013']);
      expect(sounds.first.title, 'son original - lina');
      expect(sounds.first.author, 'lina');
      expect(sounds.first.cover, 'https://p16/lina-large.jpeg', reason: 'plus grande image');
      expect(sounds.first.original, isTrue);
      expect(sounds.first.duration, const Duration(seconds: 42));
      expect(sounds[1].album, 'Nuit Bleue');
      expect(sounds[1].pageUrl, 'https://www.tiktok.com/music/nuit-bleue-slowed-7013');
    });

    test('format mobile : liens en url_list, identifiants en id_str', () {
      final json = {
        'mc_list': [
          {
            'id_str': '6801',
            'title': 'Été Indien',
            'author': 'Sora',
            'duration': 30,
            'play_url': {'uri': 'x', 'url_list': ['https://sf/c.m4a', 'https://sf/c2.m4a']},
            'cover_large': {'url_list': ['https://p/c.jpeg']},
          },
        ],
      };
      final s = extractSounds(json).single;
      expect(s.id, '6801');
      expect(s.playUrl, 'https://sf/c.m4a');
      expect(s.cover, 'https://p/c.jpeg');
      expect(s.author, 'Sora');
    });

    test('sons des vidéos ignorés quand on lit Favoris › Sons', () {
      final json = {
        'itemList': [
          {
            'id': '73',
            'desc': 'vidéo',
            'video': {'id': '73', 'cover': 'https://v/c.jpeg'},
            'music': {'id': '111', 'title': 'Son d\'une vidéo', 'playUrl': 'https://sf/v.mp3', 'authorName': 'x'},
          },
        ],
        'musicList': [
          {'id': '222', 'title': 'Son favori', 'playUrl': 'https://sf/f.mp3', 'authorName': 'y'},
        ],
      };
      expect(extractSounds(json, skipVideos: true).map((s) => s.id), ['222']);
      expect(extractSounds(json).map((s) => s.id), containsAll(['111', '222']));
    });

    test('doublons fusionnés : la version la plus complète est gardée', () {
      final json = [
        {'id': '5', 'title': 'A', 'coverThumb': 'https://p/a.jpeg'},
        {'id': '5', 'title': 'A', 'playUrl': 'https://sf/a.mp3', 'coverThumb': 'https://p/a.jpeg'},
      ];
      final s = extractSounds(json).single;
      expect(s.playUrl, 'https://sf/a.mp3');
    });

    test('profil connecté depuis la page (__UNIVERSAL_DATA_FOR_REHYDRATION__)', () {
      const html = '<html><script id="__UNIVERSAL_DATA_FOR_REHYDRATION__" type="application/json">'
          '{"__DEFAULT_SCOPE__":{"webapp.app-context":{"user":{"uniqueId":"demo","nickName":"Demo","avatarUri":["https://p16/demo.jpeg"],"secUid":"MS4"}}}}'
          '</script></html>';
      final p = parseProfile(universalData(html))!;
      expect(p.uniqueId, 'demo');
      expect(p.displayName, 'Demo');
      expect(p.avatar, 'https://p16/demo.jpeg');
      expect(p.profileUrl, 'https://www.tiktok.com/@demo');
      expect(parseProfile(universalData('<html></html>')), isNull, reason: 'pas connecté');
    });

    test('session : cookie sessionid requis ; identifiant d\'un lien de son', () {
      expect(hasTikTokSession([{'name': 'tt_webid', 'value': '1'}]), isFalse);
      expect(hasTikTokSession([{'name': 'sessionid', 'value': 'abc'}]), isTrue);
      expect(soundIdFromUrl('https://www.tiktok.com/music/Nuit-Bleue-Slowed-7234567890123?lang=fr'), '7234567890123');
      expect(soundIdFromUrl('https://www.tiktok.com/@x/video/1'), isNull);
    });

    test('cookies : expiration toujours en millisecondes (WebView2 donne des secondes, −1 = session)', () {
      expect(cookieExpiryMs(1767225600), 1767225600000, reason: 'secondes (WebView2)');
      expect(cookieExpiryMs(1767225600.5), 1767225600500);
      expect(cookieExpiryMs(1767225600000), 1767225600000, reason: 'déjà en millisecondes (WebKit)');
      expect(cookieExpiryMs(-1), isNull, reason: 'cookie de session');
      expect(cookieExpiryMs(0), isNull);
      expect(cookieExpiryMs(null), isNull);
    });

    test('profil : lien /@pseudo et infos du compte (passport)', () {
      expect(profileIdFromUrl('https://www.tiktok.com/@demo.music_2?lang=fr'), 'demo.music_2');
      expect(profileIdFromUrl('/@lina'), 'lina');
      expect(profileIdFromUrl('https://www.tiktok.com/foryou'), isNull);
      final acct = parsePassportAccount({
        'data': {'username': 'demo', 'screen_name': 'Demo', 'avatar_url': 'https://p16/demo.jpeg', 'sec_user_id': 'MS4'},
        'message': 'success',
      })!;
      expect(acct.uniqueId, 'demo');
      expect(acct.nickname, 'Demo');
      expect(acct.avatar, 'https://p16/demo.jpeg');
      expect(parsePassportAccount({'data': {'error_code': 1}, 'message': 'error'}), isNull, reason: 'pas connecté');
    });

    test('son d\'une page : vidéo (son de la vidéo) ou page d\'un son, suggestions ignorées', () {
      final video = {
        '__DEFAULT_SCOPE__': {
          'webapp.video-detail': {
            'itemInfo': {
              'itemStruct': {
                'id': '73001',
                'desc': 'ma vidéo',
                'video': {'cover': 'https://v/c.jpeg'},
                'music': {'id': '6801', 'title': 'Été Indien (sped up)', 'authorName': 'sora', 'playUrl': 'https://sf/e.mp3', 'coverLarge': 'https://p/sora.jpeg'},
              },
            },
          },
          'webapp.related': {
            'items': [
              {'music': {'id': '999', 'title': 'Suggestion', 'playUrl': 'https://sf/x.mp3'}},
            ],
          },
        },
      };
      final s = soundOfPage(video, url: 'https://www.tiktok.com/@x/video/73001')!;
      expect(s.id, '6801');
      expect(s.title, 'Été Indien (sped up)');
      expect(s.cover, 'https://p/sora.jpeg');
      final music = {
        '__DEFAULT_SCOPE__': {
          'webapp.music-detail': {
            'musicInfo': {
              'music': {'id': '7234567890123', 'title': 'Nuit Bleue', 'authorName': 'Lune Rouge', 'playUrl': 'https://sf/n.mp3'},
            },
          },
        },
      };
      expect(soundOfPage(music, url: 'https://www.tiktok.com/music/Nuit-Bleue-7234567890123')!.title, 'Nuit Bleue');
      expect(soundOfPage({'x': 1}, url: 'https://www.tiktok.com/@x/video/1'), isNull);
      expect(soundIdFromUrl('https://www.tiktokv.com/share/music/7234567890123.html'), '7234567890123');
      // Format de l'export TikTok (« Favorite Sounds »).
      expect(soundIdFromUrl('https://m.tiktok.com/h5/share/music/7000000000000000001.html'), '7000000000000000001');
      expect(soundIdFromUrl('https://www.tiktok.com/@x/video/7000000000000000001'), isNull);
    });

    test('vidéo dont la musique n\'a pas de lien audio : le son de la vidéo sert de source', () {
      final page = {
        '__DEFAULT_SCOPE__': {
          'webapp.video-detail': {
            'itemInfo': {
              'itemStruct': {
                'id': '73002',
                'video': {'playAddr': 'https://v16-webapp-prime.tiktok.com/video/73002.mp4', 'cover': 'https://v/c.jpeg', 'duration': 15},
                'music': {'id': '6802', 'title': 'Blinding Lights', 'authorName': 'The Weeknd', 'playUrl': ''},
              },
            },
          },
        },
      };
      final s = soundOfPage(page, url: 'https://www.tiktok.com/@x/video/73002')!;
      expect(s.id, '6802');
      expect(s.title, 'Blinding Lights');
      expect(s.playUrl, 'https://v16-webapp-prime.tiktok.com/video/73002.mp4');
      expect(s.cover, 'https://v/c.jpeg');
      expect(s.duration, const Duration(seconds: 15));
    });

    test('taille estimée : ≈ 128 kbit/s', () {
      const s = TikTokSound(id: '1', title: 'a', duration: Duration(seconds: 60));
      expect(s.estimatedBytes, 60 * 16000 + 32000);
    });
  });

  group('Curseur hors ligne', () {
    Future<int?> openPicker(WidgetTester tester, {required int total, int? room}) async {
      int? result = -1;
      await tester.pumpWidget(MaterialApp(
        home: FloLanguage(
          english: false,
          child: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    result = await showModalBottomSheet<int>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => FloLanguage(english: false, child: OfflineCountPicker(total: total, room: room, sizeOf: (n) => n * 1000000)),
                    );
                  },
                  child: const Text('ouvrir'),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('ouvrir'));
      await tester.pumpAndSettle();
      return result;
    }

    testWidgets('glisser le curseur choisit le nombre ; repères 50/100/200/300/Tous', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      int? picked;
      await tester.pumpWidget(MaterialApp(
        home: FloLanguage(
          english: false,
          child: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () async => picked = await showModalBottomSheet<int>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => FloLanguage(english: false, child: OfflineCountPicker(total: 420, sizeOf: (n) => n * 1000000)),
                ),
                child: const Text('ouvrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('ouvrir'));
      await tester.pumpAndSettle();
      expect(find.text('100 sons'), findsOneWidget, reason: '100 par défaut');
      for (final m in ['50', '100', '200', '300', 'Tous']) {
        expect(find.widgetWithText(ChoiceChip, m), findsOneWidget);
      }
      // Glisse tout à gauche puis tout à droite.
      final slider = find.byKey(const ValueKey('offline-count'));
      await tester.drag(slider, const Offset(-2000, 0));
      await tester.pumpAndSettle();
      expect(find.text('1 sons'), findsOneWidget);
      await tester.drag(slider, const Offset(2000, 0));
      await tester.pumpAndSettle();
      expect(find.text('Tous · 420 sons'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, '200'));
      await tester.pumpAndSettle();
      expect(find.text('200 sons'), findsOneWidget);
      expect(find.textContaining('≈ '), findsOneWidget);
      await tester.tap(find.text('Télécharger'));
      await tester.pumpAndSettle();
      expect(picked, 200);
    });

    testWidgets('pas assez de place : bouton bloqué, « Ajuster » au maximum possible', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await openPicker(tester, total: 300, room: 120 * 1000000);
      expect(find.text('100 sons'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Tous'));
      await tester.pumpAndSettle();
      expect(find.text('Pas assez de place : 120 son(s) au maximum.'), findsOneWidget);
      final download = tester.widget<FilledButton>(find.ancestor(of: find.text('Télécharger'), matching: find.byWidgetPredicate((w) => w is FilledButton)));
      expect(download.onPressed, isNull);
      await tester.tap(find.text('Ajuster (120)'));
      await tester.pumpAndSettle();
      expect(find.text('120 sons'), findsOneWidget);
    });
  });
}
