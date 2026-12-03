// « Partager › FLŌ » : liens reçus depuis TikTok (extension de partage iOS).
import 'package:flo/platform/incoming_links.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('lien de l\'extension → texte à ajouter', () {
    expect(IncomingLinks.textOf('flo://add?text=https%3A%2F%2Fvm.tiktok.com%2FZMabc%2F'), 'https://vm.tiktok.com/ZMabc/');
    // Texte complet partagé par TikTok, « + » et accents compris.
    expect(IncomingLinks.textOf('flo://add?text=Son%20%C3%A9t%C3%A9%20%2B%20bass%20https%3A%2F%2Fwww.tiktok.com%2Fmusic%2Fx-7000000001'),
        'Son été + bass https://www.tiktok.com/music/x-7000000001');
    expect(IncomingLinks.textOf('flo://add?url=https%3A%2F%2Fyoutu.be%2Fabc'), 'https://youtu.be/abc');
    expect(IncomingLinks.textOf('flo://add'), isNull);
    expect(IncomingLinks.textOf('flo://add?text=%20'), isNull);
    expect(IncomingLinks.textOf('/'), isNull, reason: 'route initiale normale');
    expect(IncomingLinks.textOf('https://www.tiktok.com/music/x-1'), isNull);
  });

  test('iPhone : liens gardés côté natif lus au démarrage, puis à chaque nouveau partage', () async {
    const channel = MethodChannel('flo/links-test');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final native = <String>['flo://add?text=https%3A%2F%2Fvm.tiktok.com%2FZM1%2F'];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'take') return null;
      final out = List<String>.of(native);
      native.clear();
      return out;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final links = IncomingLinks(channel: channel, native: true)..start();
    addTearDown(links.dispose);
    await pumpEventQueue();
    expect(links.take(), ['https://vm.tiktok.com/ZM1/'], reason: 'lien qui a ouvert l\'app');
    // Nouveau partage, app déjà ouverte : le natif prévient (« available »).
    native.add('flo://add?text=https%3A%2F%2Fvm.tiktok.com%2FZM2%2F');
    await messenger.handlePlatformMessage(channel.name, const StandardMethodCodec().encodeMethodCall(const MethodCall('available')), (_) {});
    await pumpEventQueue();
    expect(links.take(), ['https://vm.tiktok.com/ZM2/']);
  });
}
