import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/accounts_service.dart';
import '../../core/library.dart';
import '../../core/models.dart';
import '../../player/player_controller.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/track_tile.dart' show openExternal;

/// Ce que TikTok dit de la musique d'un son.
enum SoundKnowledge {
  /// Musique du catalogue TikTok : le titre et l'artiste sont les vrais.
  catalog,

  /// « Son original » : TikTok ne sait pas quelle musique est utilisée.
  original,

  /// Nom donné par l'auteur : peut-être le vrai titre, peut-être pas.
  named,
}

const _genericTitles = ['son original', 'original sound', 'sonido original', 'originalton', 'suono originale', 'som original', 'original audio', 'son tiktok'];

SoundKnowledge knowledgeOf(Track t) {
  final title = t.title.toLowerCase().trim();
  if (_genericTitles.any(title.startsWith)) return SoundKnowledge.original;
  if (t.album.isNotEmpty && t.album != 'TikTok') return SoundKnowledge.catalog;
  return SoundKnowledge.named;
}

/// Recherche YouTube du titre (null pour un son original sans nom).
Uri? youtubeSearch(Track t) {
  if (knowledgeOf(t) == SoundKnowledge.original) return null;
  final artist = t.artist == 'TikTok' ? '' : t.displayArtist;
  return Uri.https('www.youtube.com', '/results', {'search_query': '${t.title} $artist'.trim()});
}

/// Onglet « Reconnaître » (téléphone) : retrouver la vraie musique d'un son
/// TikTok. Ce que TikTok en sait, puis Shazam (Centre de contrôle ou app)
/// pendant que FLŌ joue le son, et une recherche YouTube.
class RecognizeScreen extends StatefulWidget {
  const RecognizeScreen({super.key});

  @override
  State<RecognizeScreen> createState() => _RecognizeScreenState();
}

class _RecognizeScreenState extends State<RecognizeScreen> {
  int? _picked;

  /// Sons TikTok récents : envoyés à FLŌ, puis écoutés dernièrement.
  List<Track> _recent(Library library) {
    final sent = library.playlists.where((p) => p.name == AccountsService.sentPlaylist).firstOrNull;
    final seen = <int>{};
    final out = <Track>[];
    void add(Track? t) {
      if (t != null && library.cloudOf(t.id) != null && seen.add(t.id)) out.add(t);
    }

    for (final id in (sent?.trackIds ?? const <int>[]).take(30)) {
      add(library.byId(id));
    }
    final played = library.tracks.where((t) => t.lastPlayedAt != null && library.cloudOf(t.id) != null).toList()
      ..sort((a, b) => b.lastPlayedAt!.compareTo(a.lastPlayedAt!));
    for (final t in played.take(30)) {
      add(t);
    }
    if (out.length < 10) {
      for (final t in library.tracks.where((t) => library.cloudOf(t.id) != null).take(30)) {
        add(t);
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final library = context.watch<Library>();
    final current = context.select<PlayerController, Track?>((p) => p.current);
    final recent = _recent(library);
    final subject = (_picked == null ? null : library.byId(_picked!)) ?? current ?? recent.firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(context.tr('Reconnaître', 'Recognize'), style: t.textTheme.headlineMedium),
        ),
        centerTitle: false,
      ),
      body: subject == null
          ? EmptyState(
              icon: Icons.graphic_eq_rounded,
              title: context.tr('Aucun son à reconnaître', 'No sound to recognize'),
              message: context.tr('Envoie un son depuis TikTok (Partager › FLŌ) ou lance un son : FLŌ t\'aidera à retrouver la vraie musique.',
                  'Send a sound from TikTok (Share › FLŌ) or play one: FLŌ will help you find the real song.'),
            )
          : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 140), children: [
              _SubjectCard(track: subject, playing: current?.id == subject.id),
              if (recent.length > 1) ...[
                SectionHeader(context.tr('Autres sons', 'Other sounds')),
                for (final r in recent)
                  if (r.id != subject.id)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                      leading: Artwork(artwork: r.artwork, size: 44, radius: FloRadius.xs, seed: r.album + r.title),
                      title: Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(r.displayArtist, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => setState(() => _picked = r.id),
                    ),
              ],
            ]),
    );
  }
}

class _SubjectCard extends StatelessWidget {
  const _SubjectCard({required this.track, required this.playing});
  final Track track;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final knowledge = knowledgeOf(track);
    final youtube = youtubeSearch(track);
    final library = context.read<Library>();
    final muted = t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant);

    final (IconData icon, String what) = switch (knowledge) {
      SoundKnowledge.catalog => (
          Icons.verified_rounded,
          context.tr('TikTok connaît cette musique : « ${track.title} » de ${track.displayArtist}.', 'TikTok knows this song: “${track.title}” by ${track.displayArtist}.')
        ),
      SoundKnowledge.original => (
          Icons.help_outline_rounded,
          context.tr('Son original : TikTok ne sait pas quelle musique est utilisée. Shazam peut la retrouver.',
              'Original sound: TikTok doesn\'t know which song is used. Shazam can find it.')
        ),
      SoundKnowledge.named => (
          Icons.info_outline_rounded,
          context.tr('Nom donné par l\'auteur du son : peut-être le vrai titre. Vérifie avec Shazam ou YouTube.',
              'Name given by the sound\'s author: maybe the real title. Check with Shazam or YouTube.')
        ),
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Artwork(artwork: track.artwork, size: 64, radius: FloRadius.sm, seed: track.album + track.title),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(track.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.titleMedium),
                Text(track.displayArtist, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
                if (playing) Text(context.tr('En cours de lecture', 'Now playing'), style: t.textTheme.labelSmall?.copyWith(color: t.colorScheme.primary)),
              ]),
            ),
          ]),
          const SizedBox(height: 12),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 18, color: t.colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(what, style: t.textTheme.bodyMedium)),
          ]),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('recognize-shazam'),
              onPressed: () => _shazam(context),
              icon: const Icon(Icons.graphic_eq_rounded),
              label: Text(context.tr('Écouter et reconnaître (Shazam)', 'Play and recognize (Shazam)')),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (youtube != null)
              OutlinedButton.icon(
                onPressed: () => openExternal(context, youtube.toString()),
                icon: const Icon(Icons.smart_display_rounded),
                label: Text(context.tr('Chercher sur YouTube', 'Search YouTube')),
              ),
            if (library.soundPageOf(track.id) != null)
              OutlinedButton.icon(
                onPressed: () => openExternal(context, library.soundPageOf(track.id)!),
                icon: const Icon(Icons.open_in_new_rounded),
                label: Text(context.tr('Voir sur TikTok', 'See on TikTok')),
              ),
            OutlinedButton.icon(
              onPressed: () => _rename(context),
              icon: const Icon(Icons.edit_rounded),
              label: Text(context.tr('Noter le vrai titre', 'Save the real title')),
            ),
          ]),
        ]),
      ),
    );
  }

  /// Lance le son puis explique comment le reconnaître avec Shazam.
  Future<void> _shazam(BuildContext context) async {
    final player = context.read<PlayerController>();
    if (player.current?.id != track.id) {
      unawaited(player.playTrack(track));
    } else if (!player.playing) {
      unawaited(player.play());
    }
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useRootNavigator: true,
      builder: (sheet) {
        final t = Theme.of(sheet);
        Widget step(String n, String text) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                CircleAvatar(radius: 12, child: Text(n, style: t.textTheme.labelMedium)),
                const SizedBox(width: 10),
                Expanded(child: Text(text, style: t.textTheme.bodyMedium)),
              ]),
            );
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.tr('Reconnaître avec Shazam', 'Recognize with Shazam'), style: t.textTheme.titleLarge),
              const SizedBox(height: 12),
              step('1', context.tr('Le son joue dans FLŌ (laisse-le jouer).', 'The sound is playing in FLŌ (let it play).')),
              if (ios) ...[
                step('2', context.tr('Ouvre le Centre de contrôle : glisse depuis le coin en haut à droite de l\'écran.', 'Open Control Center: swipe down from the top-right corner.')),
                step('3', context.tr('Touche l\'icône Shazam : le titre s\'affiche en haut de l\'écran.', 'Tap the Shazam icon: the title appears at the top of the screen.')),
                Text(
                    context.tr('Pas d\'icône Shazam ? Réglages › Centre de contrôle › ajoute « Reconnaissance de la musique ». C\'est gratuit, sans compte.',
                        'No Shazam icon? Settings › Control Center › add “Music Recognition”. It\'s free, no account needed.'),
                    style: t.textTheme.bodySmall),
              ] else
                step('2', context.tr('Ouvre l\'app Shazam (ou dis « Ok Google, c\'est quoi cette chanson ? »).', 'Open the Shazam app (or say “Hey Google, what\'s this song?”).')),
              const SizedBox(height: 8),
              Text(context.tr('Ensuite, reviens ici et touche « Noter le vrai titre ».', 'Then come back and tap “Save the real title”.'), style: t.textTheme.bodySmall),
              const SizedBox(height: 12),
              OverflowBar(alignment: MainAxisAlignment.end, spacing: 8, children: [
                TextButton(
                  onPressed: () async {
                    if (!ios) {
                      // Android : l'app Shazam, sinon sa page sur le Play Store.
                      final ok = await const MethodChannel('flo/system')
                          .invokeMethod<bool>('openApp', {'package': 'com.shazam.android'})
                          .catchError((_) => false);
                      if (ok != true) {
                        await launchUrl(Uri.parse('https://play.google.com/store/apps/details?id=com.shazam.android'),
                                mode: LaunchMode.externalApplication)
                            .catchError((_) => false);
                      }
                      return;
                    }
                    final ok = await launchUrl(Uri.parse('shazam://'), mode: LaunchMode.externalApplication).catchError((_) => false);
                    if (!ok && sheet.mounted) showSnack(sheet, context.tr('Shazam n\'est pas installé : utilise le Centre de contrôle', 'Shazam isn\'t installed: use Control Center'));
                  },
                  child: Text(context.tr('Ouvrir l\'app Shazam', 'Open Shazam app')),
                ),
                FilledButton(onPressed: () => Navigator.pop(sheet), child: Text(context.tr('Compris', 'Got it'))),
              ]),
            ]),
          ),
        );
      },
    );
  }

  /// Vrai titre trouvé (Shazam, YouTube) : le son est renommé.
  Future<void> _rename(BuildContext context) async {
    final title = TextEditingController(text: knowledgeOf(track) == SoundKnowledge.original ? '' : track.title);
    final artist = TextEditingController(text: track.artist == 'TikTok' ? '' : track.artist);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(context.tr('Vrai titre', 'Real title')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: title, autofocus: true, decoration: InputDecoration(labelText: context.tr('Titre', 'Title'))),
          TextField(controller: artist, decoration: InputDecoration(labelText: context.tr('Artiste', 'Artist'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('Annuler', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(context.tr('Enregistrer', 'Save'))),
        ],
      ),
    );
    if (ok != true || !context.mounted || title.text.trim().isEmpty) return;
    final library = context.read<Library>();
    final fresh = library.byId(track.id) ?? track;
    library.editInfo(fresh, title: title.text.trim(), artist: artist.text.trim(), album: fresh.album, genre: fresh.genre);
    showSnack(context, context.tr('Titre enregistré', 'Title saved'));
  }
}
