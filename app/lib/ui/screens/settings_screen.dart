import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../analysis/analysis_service.dart';
import '../../core/accounts_service.dart';
import '../../core/library.dart';
import '../../core/settings.dart';
import '../../core/smart_import.dart';
import '../../core/storage.dart';
import '../../core/version.dart';
import '../../platform/window_service.dart';
import '../../player/audio_filters.dart';
import '../../player/crossfade.dart';
import '../i18n.dart';
import '../backup_actions.dart';
import '../import_actions.dart';
import '../navigation.dart';
import '../widgets/common.dart';
import '../widgets/player_widgets.dart';
import '../../platform/google_sign_in.dart';
import 'accounts_screen.dart';
import 'duplicates_screen.dart';
import 'onboarding.dart';
import 'stats_screen.dart';
import '../../core/device.dart';

/// Réglages (E7). Chaque section a un bouton « Réinitialiser ».
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Settings>();
    final library = context.watch<Library>();
    return Scaffold(
      appBar: AppBar(
        title: Text(
          context.tr('Réglages', 'Settings'),
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        centerTitle: false,
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: ListView(
            padding: const EdgeInsets.only(bottom: 140),
            children: [
              _Section(
                title: context.tr(
                  'Apparence et accessibilité',
                  'Appearance & accessibility',
                ),
                section: 'appearance',
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final m in FloThemeMode.values)
                          ChoiceChip(
                            label: Text(themeName(context, m)),
                            selected: s.themeMode == m,
                            onSelected: (_) => s.themeMode = m,
                          ),
                      ],
                    ),
                  ),
                  _slider(
                    context,
                    context.tr('Animations', 'Animations'),
                    s.animationIntensity,
                    (v) => s.animationIntensity = v,
                  ),
                  _slider(
                    context,
                    context.tr('Flou', 'Blur'),
                    s.blurIntensity,
                    (v) => s.blurIntensity = v,
                  ),
                  _slider(
                    context,
                    context.tr('Couleurs adaptatives', 'Adaptive colors'),
                    s.colorIntensity,
                    (v) => s.colorIntensity = v,
                  ),
                  SwitchListTile(
                    title: Text(
                      context.tr('Réduire les animations', 'Reduce motion'),
                    ),
                    subtitle: Text(
                      context.tr(
                        'Pas de fondu de pochette ni d\'effet de zoom',
                        'No artwork fade or zoom effects',
                      ),
                    ),
                    value: s.reduceMotion,
                    onChanged: (v) => s.reduceMotion = v,
                  ),
                  ListTile(
                    title: Text(context.tr('Taille du texte', 'Text size')),
                    subtitle: Slider(
                      value: s.textScale,
                      min: 0.85,
                      max: 1.4,
                      divisions: 11,
                      label: '${(s.textScale * 100).round()} %',
                      onChanged: (v) => s.textScale = v,
                    ),
                  ),
                  ListTile(
                    title: Text(context.tr('Langue', 'Language')),
                    trailing: DropdownButton<String>(
                      value: s.language,
                      underline: const SizedBox(),
                      items: [
                        DropdownMenuItem(
                          value: 'system',
                          child: Text(context.tr('Système', 'System')),
                        ),
                        const DropdownMenuItem(
                          value: 'fr',
                          child: Text('Français'),
                        ),
                        const DropdownMenuItem(
                          value: 'en',
                          child: Text('English'),
                        ),
                      ],
                      onChanged: (v) => s.language = v ?? 'system',
                    ),
                  ),
                ],
              ),
              _Section(
                title: context.tr('Audio et AutoRemix', 'Audio & AutoRemix'),
                section: 'audio',
                children: [
                  const ListTile(
                    title: Text('AutoRemix'),
                    subtitle: Padding(padding: EdgeInsets.only(top: 8), child: RemixModePicker()),
                  ),
                  const _AnalysisTile(),
                  ListTile(
                    title: Text(
                      context.tr('Durée du fondu', 'Crossfade length'),
                    ),
                    subtitle: Slider(
                      value: s.crossfadeSeconds.toDouble(),
                      max: 20,
                      divisions: 20,
                      label: '${s.crossfadeSeconds} s',
                      onChanged: s.remixMode == RemixMode.original
                          ? null
                          : (v) => s.crossfadeSeconds = v.round(),
                    ),
                    trailing: Text('${s.crossfadeSeconds} s'),
                  ),
                  ListTile(
                    title: Text(context.tr('Égaliseur', 'Equalizer')),
                    trailing: DropdownButton<EqPreset>(
                      value: s.eqPreset,
                      underline: const SizedBox(),
                      items: [
                        for (final e in EqPreset.values)
                          DropdownMenuItem(
                            value: e,
                            child: Text(eqName(context, e)),
                          ),
                      ],
                      onChanged: (v) {
                        final preset = v ?? EqPreset.flat;
                        // Passer en personnalisé part des réglages du préréglage courant.
                        if (preset == EqPreset.custom &&
                            s.eqPreset != EqPreset.custom) {
                          s.customEq = List.of(
                            AudioFilters.presets[s.eqPreset] ??
                                const [0, 0, 0, 0, 0],
                          );
                        }
                        s.eqPreset = preset;
                      },
                    ),
                  ),
                  if (s.eqPreset == EqPreset.custom) const _EqBands(),
                  SwitchListTile(
                    title: Text(
                      context.tr(
                        'Normalisation du volume',
                        'Volume normalization',
                      ),
                    ),
                    subtitle: Text(
                      context.tr(
                        'Égalise le volume entre les titres (ReplayGain des fichiers)',
                        'Evens out loudness between tracks (files’ ReplayGain)',
                      ),
                    ),
                    value: s.normalize,
                    onChanged: (v) => s.normalize = v,
                  ),
                  SwitchListTile(
                    title: Text(
                      context.tr(
                        'Protection anti-saturation',
                        'Anti-clipping protection',
                      ),
                    ),
                    subtitle: Text(
                      context.tr(
                        'Baisse le volume quand l\'égaliseur ajoute du gain',
                        'Lowers the volume when the equalizer adds gain',
                      ),
                    ),
                    value: s.limiter,
                    onChanged: (v) => s.limiter = v,
                  ),
                  SwitchListTile(
                    title: const Text('Smart Queue'),
                    subtitle: Text(
                      context.tr(
                        'À la fin de la file, continuer avec des titres proches',
                        'When the queue ends, continue with similar tracks',
                      ),
                    ),
                    value: s.smartQueue,
                    onChanged: (v) => s.smartQueue = v,
                  ),
                  SwitchListTile(
                    title: Text(
                      context.tr(
                        'Ignorer les fichiers introuvables',
                        'Skip missing files',
                      ),
                    ),
                    value: s.skipMissing,
                    onChanged: (v) => s.skipMissing = v,
                  ),
                ],
              ),
              _Section(
                title: context.tr(
                  'Bibliothèque et stockage',
                  'Library & storage',
                ),
                section: 'library',
                children: [
                  if (!isPhone)
                    ListTile(
                      title: Text(context.tr('À l\'import', 'On import')),
                      subtitle: SegmentedButton<ImportMode>(
                        showSelectedIcon: false,
                        segments: [
                          ButtonSegment(
                            value: ImportMode.reference,
                            label: Text(context.tr('Référencer', 'Reference')),
                          ),
                          ButtonSegment(
                            value: ImportMode.copy,
                            label: Text(context.tr('Copier', 'Copy')),
                          ),
                        ],
                        selected: {s.importMode},
                        onSelectionChanged: (v) => s.importMode = v.first,
                      ),
                    ),
                  if (!isPhone) ...[
                    ListTile(
                      leading: const Icon(Icons.create_new_folder_outlined),
                      title: Text(
                        context.tr(
                          'Ajouter un dossier suivi',
                          'Add a watched folder',
                        ),
                      ),
                      onTap: () => importFolder(context),
                    ),
                    for (final f in library.watchedFolders)
                      ListTile(
                        leading: const Icon(Icons.folder_rounded),
                        title: Text(
                          f,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => library.removeWatchedFolder(f),
                        ),
                      ),
                  ] else
                    ListTile(
                      leading: const Icon(Icons.folder_shared_rounded),
                      title: Text(
                        context.tr(
                          'Dossier FLŌ dans l\'app Fichiers',
                          'FLŌ folder in the Files app',
                        ),
                      ),
                      subtitle: Text(
                        context.tr(
                          'Dépose des fichiers dans « Sur mon iPhone › FLŌ » ou via le Finder, puis réanalyse.',
                          'Drop files into “On My iPhone › FLŌ” or via Finder, then rescan.',
                        ),
                      ),
                    ),
                  ListTile(
                    leading: const Icon(Icons.refresh_rounded),
                    title: Text(
                      context.tr('Réanalyser maintenant', 'Rescan now'),
                    ),
                    onTap: () => rescanLibrary(context),
                  ),
                  SwitchListTile(
                    title: Text(
                      context.tr(
                        'Regrouper automatiquement les doublons évidents',
                        'Auto-group obvious duplicates',
                      ),
                    ),
                    subtitle: Text(
                      context.tr(
                        'Non destructif, annulable',
                        'Non-destructive, undoable',
                      ),
                    ),
                    value: s.autoGroupDuplicates,
                    onChanged: (v) => s.autoGroupDuplicates = v,
                  ),
                  ListTile(
                    leading: const Icon(Icons.layers_rounded),
                    title: Text(
                      context.tr('Gérer les doublons', 'Manage duplicates'),
                    ),
                    onTap: () => pushPage(context, const DuplicatesScreen()),
                  ),
                  const _StorageLimitTile(),
                  Builder(
                    builder: (context) {
                      final (music, art) = library.storageUsage();
                      final missing = library.missingFiles();
                      return Column(
                        children: [
                          ListTile(
                            leading: const Icon(Icons.storage_rounded),
                            title: Text(
                              context.tr('Espace utilisé', 'Storage used'),
                            ),
                            subtitle: Text(
                              context.tr(
                                'Copies FLŌ : ${formatBytes(music)} · Pochettes : ${formatBytes(art)}',
                                'FLŌ copies: ${formatBytes(music)} · Artwork: ${formatBytes(art)}',
                              ),
                            ),
                            trailing: TextButton(
                              onPressed: () {
                                final n = library.cleanArtworkCache();
                                showSnack(
                                  context,
                                  context.tr(
                                    '$n pochette(s) inutilisée(s) supprimée(s)',
                                    '$n unused artwork file(s) removed',
                                  ),
                                );
                              },
                              child: Text(context.tr('Nettoyer', 'Clean')),
                            ),
                          ),
                          if (missing.isNotEmpty)
                            ListTile(
                              leading: Icon(
                                Icons.link_off_rounded,
                                color: Theme.of(context).colorScheme.error,
                              ),
                              title: Text(
                                context.tr(
                                  '${missing.length} fichier(s) introuvable(s)',
                                  '${missing.length} missing file(s)',
                                ),
                              ),
                              subtitle: Text(
                                context.tr(
                                  'Déplacés ou supprimés hors de FLŌ',
                                  'Moved or deleted outside FLŌ',
                                ),
                              ),
                              trailing: TextButton(
                                onPressed: () => library.remove(missing),
                                child: Text(context.tr('Retirer', 'Remove')),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
              const _AccountsSection(),
              _Section(
                title: context.tr('Confidentialité', 'Privacy'),
                section: 'privacy',
                children: [
                  SwitchListTile(
                    title: const Text('Private Mode'),
                    subtitle: Text(
                      context.tr(
                        'Aucun historique, aucune recommandation',
                        'No history, no recommendations',
                      ),
                    ),
                    value: s.privateMode,
                    onChanged: s.setPrivateMode,
                  ),
                  SwitchListTile(
                    title: Text(
                      context.tr('Historique d\'écoute', 'Listening history'),
                    ),
                    value: s.keepHistory,
                    onChanged: (v) => s.keepHistory = v,
                  ),
                  SwitchListTile(
                    title: Text(
                      context.tr('Historique de recherche', 'Search history'),
                    ),
                    value: s.keepSearchHistory,
                    onChanged: (v) => s.keepSearchHistory = v,
                  ),
                  SwitchListTile(
                    title: Text(
                      context.tr('Recommandations', 'Recommendations'),
                    ),
                    value: s.recommendations,
                    onChanged: (v) => s.recommendations = v,
                  ),
                  ListTile(
                    leading: const Icon(Icons.delete_sweep_outlined),
                    title: Text(
                      context.tr('Effacer l\'historique', 'Clear history'),
                    ),
                    onTap: () {
                      library.clearHistory();
                      library.clearSearches();
                      showSnack(
                        context,
                        context.tr('Historique effacé', 'History cleared'),
                      );
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.shield_outlined),
                    title: Text(
                      context.tr('Aucune télémétrie', 'No telemetry'),
                    ),
                    subtitle: Text(
                      context.tr(
                        'FLŌ fonctionne entièrement sur cet appareil. Rien n\'est envoyé, sauf un lien quand tu demandes sa légende dans Smart Import.',
                        'FLŌ runs entirely on this device. Nothing is sent, except a link when you ask for its caption in Smart Import.',
                      ),
                    ),
                  ),
                ],
              ),
              if (WindowService.instance.supported)
                _Section(
                  title: 'Windows',
                  section: 'windows',
                  children: [
                    ListTile(
                      title: Text(
                        context.tr(
                          'Transparence du mini-lecteur',
                          'Mini player opacity',
                        ),
                      ),
                      subtitle: Slider(
                        value: s.miniPlayerOpacity,
                        min: 0.3,
                        max: 1,
                        onChanged: (v) {
                          s.miniPlayerOpacity = v;
                          WindowService.instance.setOpacity(v);
                        },
                      ),
                    ),
                    ListTile(
                      leading: const Icon(Icons.keyboard_rounded),
                      title: Text(
                        context.tr('Raccourcis clavier', 'Keyboard shortcuts'),
                      ),
                      subtitle: const Text(
                        'Espace / Space · Ctrl+→ · Ctrl+← · Ctrl+F · Ctrl+L · Ctrl+Maj+M · Ctrl+↑/↓',
                      ),
                    ),
                  ],
                ),
              _Section(
                title: context.tr('Sauvegarde', 'Backup'),
                children: [
                  ListTile(
                    leading: const Icon(Icons.cloud_upload_rounded),
                    title: Text(
                      context.tr('Sauvegarde complète', 'Full backup'),
                    ),
                    subtitle: Text(
                      context.tr(
                        'Tout FLŌ dans un fichier (musique, sons TikTok, comptes, réglages) : pour changer d\'installation ou d\'appareil sans rien perdre',
                        'All of FLŌ in one file (music, TikTok sounds, accounts, settings): to switch install or device without losing anything',
                      ),
                    ),
                    onTap: () => createFullBackup(context),
                  ),
                  ListTile(
                    leading: const Icon(Icons.upload_file_rounded),
                    title: Text(
                      context.tr('Exporter la bibliothèque', 'Export library'),
                    ),
                    subtitle: Text(
                      context.tr(
                        'Favoris, playlists, compteurs et réglages (JSON)',
                        'Favorites, playlists, counts and settings (JSON)',
                      ),
                    ),
                    onTap: () => _export(context, library),
                  ),
                  ListTile(
                    leading: const Icon(Icons.download_rounded),
                    title: Text(
                      context.tr(
                        'Restaurer une sauvegarde',
                        'Restore a backup',
                      ),
                    ),
                    subtitle: Text(
                      context.tr('Complète (.flo) ou bibliothèque (.json)', 'Full (.flo) or library (.json)'),
                    ),
                    onTap: () => restoreBackupFlow(context),
                  ),
                ],
              ),
              _Section(
                title: context.tr('À propos', 'About'),
                children: [
                  ListTile(
                    leading: const Icon(Icons.insights_rounded),
                    title: Text(
                      context.tr('Statistiques d\'écoute', 'Listening stats'),
                    ),
                    onTap: () => pushPage(context, const StatsScreen()),
                  ),
                  ListTile(
                    leading: const Icon(Icons.auto_stories_outlined),
                    title: Text(
                      context.tr(
                        'Revoir l\'introduction',
                        'Replay introduction',
                      ),
                    ),
                    onTap: () => pushRoot(
                      context,
                      const OnboardingScreen(),
                      fullscreenDialog: true,
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.info_outline_rounded),
                    title: const Text('FLŌ $floVersion'),
                    subtitle: Text(
                      context.tr(
                        'Toute ta musique. Sans frontières. Sans interruption.',
                        'All your music. No borders. No interruptions.',
                      ),
                    ),
                    onTap: () => showLicensePage(
                      context: context,
                      applicationName: 'FLŌ',
                      applicationVersion: floVersion,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _slider(
    BuildContext context,
    String label,
    double value,
    ValueChanged<double> onChanged,
  ) => ListTile(
    title: Text(label),
    subtitle: Slider(value: value, onChanged: onChanged),
    trailing: SizedBox(
      width: 44,
      child: Text('${(value * 100).round()} %', textAlign: TextAlign.end),
    ),
  );

  Future<void> _export(BuildContext context, Library library) async {
    final json = library.exportJson();
    final stamp = DateTime.now().toIso8601String().substring(0, 10);
    try {
      final uri = await FilePicker.saveFile(
        fileName: 'FLO-sauvegarde-$stamp.json',
        bytes: Uint8List.fromList(utf8.encode(json)),
        mimeType: 'application/json',
        dialogTitle: context.tr('Exporter la bibliothèque', 'Export library'),
      );
      if (uri != null && context.mounted) {
        showSnack(
          context,
          context.tr('Sauvegarde exportée', 'Backup exported'),
        );
      }
    } catch (e) {
      if (context.mounted) showSnack(context, '$e');
    }
  }

}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children, this.section});
  final String title;
  final String? section;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    // Façon Réglages iOS : petit titre gris au-dessus d'un groupe sobre.
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 0, 4),
          child: Row(children: [
            Expanded(
              child: Text(
                title.toUpperCase(),
                style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant, letterSpacing: 0.4, fontWeight: FontWeight.w500),
              ),
            ),
            if (section != null)
              TextButton(
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact, textStyle: t.textTheme.labelMedium),
                onPressed: () => context.read<Settings>().resetSection(section!),
                child: Text(context.tr('Réinitialiser', 'Reset')),
              ),
          ]),
        ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
          ),
        ),
      ]),
    );
  }
}

String themeName(BuildContext context, FloThemeMode m) => switch (m) {
  FloThemeMode.adaptive => context.tr('Adaptatif', 'Adaptive'),
  FloThemeMode.dark => context.tr('Sombre', 'Dark'),
  FloThemeMode.oled => 'OLED',
  FloThemeMode.light => context.tr('Clair', 'Light'),
  FloThemeMode.glass => context.tr('Verre', 'Glass'),
  FloThemeMode.system => context.tr('Système', 'System'),
};

String eqName(BuildContext context, EqPreset e) => switch (e) {
  EqPreset.flat => context.tr('Neutre', 'Flat'),
  EqPreset.bass => context.tr('Basses+', 'Bass boost'),
  EqPreset.vocal => context.tr('Voix', 'Vocal'),
  EqPreset.treble => context.tr('Aigus+', 'Treble boost'),
  EqPreset.rock => 'Rock',
  EqPreset.electronic => context.tr('Électro', 'Electronic'),
  EqPreset.acoustic => context.tr('Acoustique', 'Acoustic'),
  EqPreset.night => context.tr('Nuit (doux)', 'Night (soft)'),
  EqPreset.custom => context.tr('Personnalisé', 'Custom'),
};

/// Égaliseur personnalisé : une glissière verticale par bande, de -12 à +12 dB.
class _EqBands extends StatelessWidget {
  const _EqBands();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Settings>();
    final gains = s.customEq;
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: SizedBox(
        height: 190,
        child: Row(
          children: [
            for (var i = 0; i < gains.length; i++)
              Expanded(
                child: Column(
                  children: [
                    Text(
                      '${gains[i] > 0 ? '+' : ''}${gains[i].toStringAsFixed(0)}',
                      style: t.textTheme.labelSmall,
                    ),
                    Expanded(
                      child: RotatedBox(
                        quarterTurns: 3,
                        child: Slider(
                          value: gains[i],
                          min: -12,
                          max: 12,
                          divisions: 24,
                          semanticFormatterCallback: (v) =>
                              '${AudioFilters.bandLabels[i]} : ${v.toStringAsFixed(0)} dB',
                          onChanged: (v) {
                            final next = List.of(gains)..[i] = v;
                            s.customEq = next;
                          },
                        ),
                      ),
                    ),
                    Text(
                      AudioFilters.bandLabels[i],
                      style: t.textTheme.labelSmall?.copyWith(
                        color: t.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Limite d'espace de la musique stockée par FLŌ, avec jauge et espace libre.
class _StorageLimitTile extends StatefulWidget {
  const _StorageLimitTile();
  @override
  State<_StorageLimitTile> createState() => _StorageLimitTileState();
}

class _StorageLimitTileState extends State<_StorageLimitTile> {
  int? _free;

  @override
  void initState() {
    super.initState();
    final library = context.read<Library>();
    freeDiskSpace(library.paths.musicDir.path).then((v) {
      if (mounted) setState(() => _free = v);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Settings>();
    final library = context.watch<Library>();
    final used = library.libraryUsedBytes;
    final limit = library.storageLimitBytes;
    final t = Theme.of(context);
    const choices = [1, 2, 5, 10, 25, 50, 100, 0];
    return ListTile(
      leading: const Icon(Icons.sd_storage_outlined),
      title: Text(context.tr('Limite d\'espace pour la musique', 'Music storage limit')),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SizedBox(height: 6),
        if (limit != null)
          LinearProgressIndicator(
            value: (used / limit).clamp(0.0, 1.0),
            minHeight: 6,
            borderRadius: BorderRadius.circular(3),
            color: used > limit * 0.9 ? t.colorScheme.error : null,
          ),
        const SizedBox(height: 4),
        Text([
          limit == null
              ? context.tr('${formatBytes(used)} utilisés', '${formatBytes(used)} used')
              : '${formatBytes(used)} / ${formatBytes(limit)}',
          if (_free != null) context.tr('${formatBytes(_free!)} libres sur l\'appareil', '${formatBytes(_free!)} free on device'),
        ].join(' · ')),
        Text(
          context.tr('Les imports qui dépassent sont bloqués ; FLŌ garde toujours au moins 1 Go libre.',
              'Imports beyond this are blocked; FLŌ always keeps at least 1 GB free.'),
          style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
        ),
      ]),
      trailing: DropdownButton<int>(
        value: choices.contains(s.storageLimitGb) ? s.storageLimitGb : 10,
        underline: const SizedBox(),
        items: [
          for (final c in choices)
            DropdownMenuItem(value: c, child: Text(c == 0 ? context.tr('Illimitée', 'Unlimited') : '$c Go')),
        ],
        onChanged: (v) => s.storageLimitGb = v ?? 10,
      ),
    );
  }
}

/// Analyse audio : activation, progression, nouvelle analyse.
class _AnalysisTile extends StatelessWidget {
  const _AnalysisTile();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Settings>();
    final a = context.watch<AnalysisService>();
    final done = a.analyzedCount, total = a.totalCount;
    return Column(children: [
      SwitchListTile(
        title: Text(context.tr('Analyse audio automatique', 'Automatic audio analysis')),
        subtitle: Text(context.tr(
            'Tempo, tonalité et énergie pour DJ, Cinematic, Smart et Smart Queue. $done / $total titre(s) analysé(s)${a.running ? ' · en cours…' : ''}',
            'Tempo, key and energy for DJ, Cinematic, Smart and Smart Queue. $done / $total track(s) analyzed${a.running ? ' · running…' : ''}')),
        value: s.autoAnalyze,
        onChanged: (v) => s.autoAnalyze = v,
      ),
      if (total > 0 && done < total)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: LinearProgressIndicator(value: done / total, minHeight: 3, borderRadius: BorderRadius.circular(2)),
        ),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton(onPressed: a.reset, child: Text(context.tr('Refaire l\'analyse', 'Re-analyze'))),
      ),
    ]);
  }
}

/// Comptes et téléchargements (yt-dlp sur PC).
class _AccountsSection extends StatelessWidget {
  const _AccountsSection();

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Settings>();
    final service = context.watch<AccountsService>();
    return _Section(
      title: context.tr('Comptes et téléchargements', 'Accounts & downloads'),
      children: [
        ListTile(
          leading: const Icon(Icons.account_circle_outlined),
          title: Text(context.tr('Comptes connectés', 'Connected accounts')),
          subtitle: Text(context.tr('${service.accounts.length} compte(s)', '${service.accounts.length} account(s)')),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => pushPage(context, const AccountsScreen()),
        ),
        ListTile(
          leading: const Icon(Icons.key_rounded),
          title: Text(context.tr('Connexion YouTube (identifiant Google)', 'YouTube sign-in (Google client ID)')),
          subtitle: Text(GoogleSignIn.configured(s) ? context.tr('Configurée', 'Configured') : context.tr('À configurer une fois', 'Set up once')),
          onTap: () => showYouTubeSetup(context),
        ),
        // Sons TikTok gardés hors ligne automatiquement (iPhone et PC).
        ListTile(
          leading: const Icon(Icons.download_for_offline_outlined),
          title: Text(context.tr('Sons TikTok hors ligne', 'TikTok sounds offline')),
          subtitle: Text(context.tr('Les plus récents, téléchargés tout seuls après chaque import ou actualisation',
              'The most recent, downloaded on their own after each import or refresh')),
          trailing: DropdownButton<int>(
            value: const [0, 25, 50, 100, 200].contains(s.tiktokOffline) ? s.tiktokOffline : 50,
            underline: const SizedBox(),
            items: [
              for (final n in const [0, 25, 50, 100, 200])
                DropdownMenuItem(value: n, child: Text(n == 0 ? context.tr('Aucun', 'None') : '$n')),
            ],
            onChanged: (v) {
              if (v == null) return;
              s.tiktokOffline = v;
              for (final a in service.accounts.where((a) => a.platform == SocialPlatform.tiktok)) {
                service.autoOffline(a);
              }
            },
          ),
        ),
        if (service.canDownload) ...[
          SwitchListTile(
            title: Text(context.tr('Télécharger automatiquement mes favoris', 'Automatically download my favorites')),
            subtitle: Text(context.tr('Dès qu\'un compte est connecté ou actualisé, dans la limite d\'espace', 'As soon as an account is connected or refreshed, within the storage limit')),
            value: s.autoDownload,
            onChanged: (v) => s.autoDownload = v,
          ),
          ListTile(
            title: Text(context.tr('Session du navigateur (vidéos privées)', 'Browser session (private videos)')),
            subtitle: Text(context.tr('yt-dlp reprend ta connexion TikTok / YouTube de ce navigateur', 'yt-dlp reuses your TikTok / YouTube login from this browser')),
            trailing: DropdownButton<String>(
              value: const ['', 'edge', 'chrome', 'firefox', 'brave'].contains(s.cookiesBrowser) ? s.cookiesBrowser : '',
              underline: const SizedBox(),
              items: [
                DropdownMenuItem(value: '', child: Text(context.tr('Aucune', 'None'))),
                const DropdownMenuItem(value: 'edge', child: Text('Edge')),
                const DropdownMenuItem(value: 'chrome', child: Text('Chrome')),
                const DropdownMenuItem(value: 'firefox', child: Text('Firefox')),
                const DropdownMenuItem(value: 'brave', child: Text('Brave')),
              ],
              onChanged: (v) => s.cookiesBrowser = v ?? '',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.cloud_sync_outlined),
            title: Text(context.tr('Copier aussi vers (iPhone)', 'Also copy to (iPhone)')),
            subtitle: Text(s.syncFolder.isEmpty
                ? context.tr('Choisis ton dossier iCloud Drive ou OneDrive : FLŌ iPhone importera la musique depuis l\'app Fichiers', 'Pick your iCloud Drive or OneDrive folder: FLŌ iPhone imports the music from the Files app')
                : s.syncFolder),
            trailing: s.syncFolder.isEmpty ? null : IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => s.syncFolder = ''),
            onTap: () async {
              // ignore: deprecated_member_use
              final dir = await FilePicker.getDirectoryPath(dialogTitle: context.tr('Dossier de synchronisation', 'Sync folder'));
              if (dir != null) s.syncFolder = dir;
            },
          ),
        ],
      ],
    );
  }
}
