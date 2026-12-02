import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/library.dart';
import '../../core/settings.dart';
import '../../core/storage.dart';
import '../../platform/iphone_music.dart';
import '../../player/player_controller.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Musique déjà présente sur l'iPhone, sans rien retélécharger :
/// - titres non protégés (synchronisés depuis le Mac, achats iTunes, CD) :
///   copiés localement pour FLŌ (fondu, égaliseur), hors ligne ;
/// - titres Apple Music (protégés) : lus par l'app Musique avec ses propres
///   téléchargements hors ligne, pilotée depuis FLŌ.
class IphoneMusicScreen extends StatefulWidget {
  const IphoneMusicScreen({super.key});
  @override
  State<IphoneMusicScreen> createState() => _IphoneMusicScreenState();
}

class _IphoneMusicScreenState extends State<IphoneMusicScreen> {
  String _status = 'loading';
  List<IphoneSong> _songs = const [];
  final _selected = <String>{};
  bool _busy = false;
  IphoneMusicState? _musicApp;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final status = await IphoneMusic.authorize();
      final songs = status == 'authorized' ? await IphoneMusic.songs() : <IphoneSong>[];
      if (!mounted) return;
      setState(() {
        _status = status;
        _songs = songs;
      });
    } catch (e) {
      if (mounted) setState(() => _status = 'error');
    }
  }

  /// Déjà dans FLŌ : même titre, même artiste, durée à 2 s près.
  bool _alreadyImported(Library library, IphoneSong s) => library.tracks.any((t) =>
      t.title.toLowerCase() == s.title.toLowerCase() &&
      t.displayArtist.toLowerCase() == s.artist.toLowerCase() &&
      (t.durationMs - s.durationMs).abs() < 2000);

  Future<void> _import(List<IphoneSong> songs) async {
    final library = context.read<Library>();
    final need = songs.fold<int>(0, (a, s) => a + s.estimatedBytes);
    final free = await freeDiskSpace(library.paths.musicDir.path);
    final limit = library.storageLimitBytes;
    var budget = limit == null ? null : limit - library.libraryUsedBytes;
    if (free != null) {
      final d = free - minDeviceFreeBytes;
      budget = budget == null || d < budget ? d : budget;
    }
    var chosen = songs;
    if (!mounted) return;
    final room = budget;
    if (room != null && need > room) {
      final fit = <IphoneSong>[];
      var used = 0;
      for (final s in songs) {
        if (used + s.estimatedBytes <= room) {
          used += s.estimatedBytes;
          fit.add(s);
        }
      }
      final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          icon: Icon(Icons.warning_amber_rounded, color: Theme.of(d).colorScheme.error),
          title: Text(context.tr('Pas assez de place', 'Not enough space')),
          content: Text(context.tr(
              'Il faut environ ${formatBytes(need)}, mais seulement ${formatBytes(room < 0 ? 0 : room)} sont disponibles (limite FLŌ ou espace de l\'iPhone).',
              'About ${formatBytes(need)} is needed but only ${formatBytes(room < 0 ? 0 : room)} is available (FLŌ limit or iPhone space).')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('Annuler', 'Cancel'))),
            if (fit.isNotEmpty)
              FilledButton(
                onPressed: () => Navigator.pop(d, true),
                child: Text(context.tr('Importer ce qui tient (${fit.length})', 'Import what fits (${fit.length})')),
              ),
          ],
        ),
      );
      if (ok != true) return;
      chosen = fit;
    }
    setState(() => _busy = true);
    try {
      final (paths, failed) = await IphoneMusic.export(chosen.map((s) => s.id).toList(), library.paths.musicDir.path);
      final p = await library.importPaths(paths, mode: ImportMode.reference);
      if (!mounted) return;
      _selected.clear();
      showSnack(
        context,
        failed == 0
            ? context.tr('${p.added} titre(s) disponibles hors ligne dans FLŌ', '${p.added} track(s) available offline in FLŌ')
            : context.tr('${p.added} importé(s), $failed impossible(s)', '${p.added} imported, $failed failed'),
      );
    } catch (e) {
      if (mounted) showSnack(context, '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _playInMusic(List<IphoneSong> list, int index) async {
    await IphoneMusic.playInMusicApp(list.map((s) => s.id).toList(), start: index);
    // FLŌ se met en pause pour ne pas jouer par-dessus.
    if (mounted) await context.read<PlayerController>().pause();
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 1), (_) async {
      final s = await IphoneMusic.state();
      if (mounted) setState(() => _musicApp = s);
    });
  }

  @override
  Widget build(BuildContext context) {
    final library = context.watch<Library>();
    final t = Theme.of(context);
    final floPlayable = _songs.where((s) => s.playableByFlo).toList();
    final appleMusic = _songs.where((s) => !s.playableByFlo).toList();
    final importable = floPlayable.where((s) => !_alreadyImported(library, s)).toList();
    final selectedSongs = importable.where((s) => _selected.contains(s.id)).toList();
    final selectedBytes = selectedSongs.fold<int>(0, (a, s) => a + s.estimatedBytes);

    Widget body;
    if (_status == 'loading') {
      body = const Center(child: CircularProgressIndicator());
    } else if (_status != 'authorized') {
      body = EmptyState(
        icon: Icons.lock_outline_rounded,
        title: context.tr('Accès à Musique refusé', 'Music access denied'),
        message: context.tr('Autorise FLŌ dans Réglages › FLŌ › Médias et Apple Music.', 'Allow FLŌ in Settings › FLŌ › Media & Apple Music.'),
        action: context.tr('Ouvrir les réglages', 'Open Settings'),
        onAction: () => launchUrl(Uri.parse('app-settings:')),
      );
    } else if (_songs.isEmpty) {
      body = EmptyState(icon: Icons.library_music_outlined, title: context.tr('Aucun titre dans Musique', 'No tracks in Music'));
    } else {
      body = ListView(padding: const EdgeInsets.only(bottom: 160), children: [
        SectionHeader(
          context.tr('Lisibles par FLŌ hors ligne (${floPlayable.length})', 'Playable offline by FLŌ (${floPlayable.length})'),
          action: importable.isEmpty ? null : context.tr('Tout', 'All'),
          onAction: () => setState(() => _selected.addAll(importable.map((s) => s.id))),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(
            context.tr('Titres synchronisés depuis ton Mac, achetés sur iTunes ou importés de CD. FLŌ en garde une copie locale pour le fondu et l\'égaliseur, sans rien télécharger.',
                'Tracks synced from your Mac, bought on iTunes or ripped from CDs. FLŌ keeps a local copy for crossfades and EQ, without downloading anything.'),
            style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
        ),
        for (final s in floPlayable)
          Builder(builder: (context) {
            final done = _alreadyImported(library, s);
            return CheckboxListTile(
              value: done || _selected.contains(s.id),
              onChanged: done ? null : (v) => setState(() => v == true ? _selected.add(s.id) : _selected.remove(s.id)),
              title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(done ? context.tr('Déjà dans FLŌ', 'Already in FLŌ') : '${s.artist} · ≈ ${formatBytes(s.estimatedBytes)}', maxLines: 1),
              controlAffinity: ListTileControlAffinity.trailing,
            );
          }),
        SectionHeader(context.tr('Apple Music (${appleMusic.length})', 'Apple Music (${appleMusic.length})')),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(
            context.tr('Protégés par Apple : ils sont joués par l\'app Musique, avec ses téléchargements hors ligne, sans copie ni retéléchargement. Pas de fondu ni d\'égaliseur FLŌ sur ces titres.',
                'Protected by Apple: played by the Music app with its offline downloads, no copy or re-download. No FLŌ crossfade or EQ on these.'),
            style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
        ),
        for (var i = 0; i < appleMusic.length; i++)
          ListTile(
            leading: Icon(appleMusic[i].isCloud ? Icons.cloud_outlined : Icons.download_done_rounded),
            title: Text(appleMusic[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [appleMusic[i].artist, if (appleMusic[i].isCloud) context.tr('non téléchargé', 'not downloaded')].join(' · '),
              maxLines: 1,
            ),
            trailing: const Icon(Icons.play_arrow_rounded),
            onTap: () => _playInMusic(appleMusic, i),
          ),
        SectionHeader('Spotify'),
        ListTile(
          leading: const Icon(Icons.graphic_eq_rounded),
          title: Text(context.tr('Ouvrir Spotify', 'Open Spotify')),
          subtitle: Text(context.tr('Tes titres Spotify téléchargés restent lisibles hors ligne dans l\'app Spotify.',
              'Your downloaded Spotify tracks stay playable offline in the Spotify app.')),
          onTap: () => launchUrl(Uri.parse('https://open.spotify.com'), mode: LaunchMode.externalApplication),
        ),
      ]);
    }

    final music = _musicApp;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Musique de l\'iPhone', 'iPhone Music'))),
      body: body,
      bottomNavigationBar: SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (music != null && music.title.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Glass(
                radius: FloRadius.lg,
                child: ListTile(
                  leading: const Icon(Icons.music_note_rounded),
                  title: Text(music.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(context.tr('Lecture dans Musique · ${music.artist}', 'Playing in Music · ${music.artist}'), maxLines: 1),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(icon: const Icon(Icons.skip_previous_rounded), onPressed: () => IphoneMusic.control('previous')),
                    IconButton(
                      icon: Icon(music.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                      onPressed: () => IphoneMusic.control(music.playing ? 'pause' : 'play'),
                    ),
                    IconButton(icon: const Icon(Icons.skip_next_rounded), onPressed: () => IphoneMusic.control('next')),
                  ]),
                ),
              ),
            ),
          if (selectedSongs.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: _busy ? null : () => _import(selectedSongs),
                icon: _busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.download_done_rounded),
                label: Text(context.tr('Ajouter ${selectedSongs.length} titre(s) · ≈ ${formatBytes(selectedBytes)}',
                    'Add ${selectedSongs.length} track(s) · ≈ ${formatBytes(selectedBytes)}')),
              ),
            ),
        ]),
      ),
    );
  }
}
