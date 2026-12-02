import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/accounts_service.dart';
import '../../core/models.dart';
import '../../core/settings.dart';
import '../../core/smart_import.dart';
import '../../platform/google_sign_in.dart';
import '../i18n.dart';
import '../navigation.dart';
import '../widgets/common.dart';
import 'add_screen.dart';

/// Icône Compte (barre du haut) : avatar du premier compte, sinon icône.
class AccountButton extends StatelessWidget {
  const AccountButton({super.key});

  @override
  Widget build(BuildContext context) {
    final accounts = context.watch<AccountsService>().accounts;
    final avatar = accounts.map((a) => a.avatar).whereType<String>().firstOrNull;
    return IconButton(
      tooltip: context.tr('Comptes', 'Accounts'),
      onPressed: () => pushPage(context, const AccountsScreen()),
      icon: avatar == null
          ? Badge(
              isLabelVisible: accounts.isNotEmpty,
              label: Text('${accounts.length}'),
              child: const Icon(Icons.account_circle_outlined),
            )
          : CircleAvatar(radius: 14, backgroundImage: NetworkImage(avatar)),
    );
  }
}

class AccountsScreen extends StatelessWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = context.watch<AccountsService>();
    final accounts = service.accounts;
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Comptes', 'Accounts'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(0, 8, 0, 140), children: [
        if (accounts.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Text(
              context.tr('Connecte tes comptes YouTube et TikTok : FLŌ te propose ensuite tes favoris, avec leur nom et leur image, prêts à ajouter.',
                  'Connect your YouTube and TikTok accounts: FLŌ then suggests your favorites, with name and image, ready to add.'),
              style: t.textTheme.bodyLarge,
            ),
          ),
        for (final a in accounts) _AccountTile(account: a),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: () => addAccount(context),
            icon: const Icon(Icons.add_rounded),
            label: Text(context.tr('Ajouter un compte', 'Add an account')),
          ),
        ),
        if (accounts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: () => pushPage(context, const AddScreen()),
              icon: const Icon(Icons.library_add_rounded),
              label: Text(context.tr('Voir mes favoris à ajouter (${service.suggestions().length})', 'See favorites to add (${service.suggestions().length})')),
            ),
          ),
        if (service.lastError != null)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(service.lastError!, style: TextStyle(color: t.colorScheme.error)),
          ),
      ]),
    );
  }
}

class _AccountTile extends StatelessWidget {
  const _AccountTile({required this.account});
  final Account account;

  @override
  Widget build(BuildContext context) {
    final service = context.watch<AccountsService>();
    final a = account;
    final syncing = service.syncing.contains(a.id);
    final isYouTube = a.platform == SocialPlatform.youtube;
    return ListTile(
      leading: CircleAvatar(
        backgroundImage: a.avatar == null ? null : NetworkImage(a.avatar!),
        child: a.avatar == null ? Icon(isYouTube ? Icons.smart_display_rounded : Icons.music_video_rounded) : null,
      ),
      title: Text(a.name),
      subtitle: Text([
        isYouTube ? 'YouTube' : 'TikTok',
        context.tr('${service.favoritesOf(a)} favori(s)', '${service.favoritesOf(a)} favorite(s)'),
        if (a.syncedAt != null) context.tr('mis à jour ${MaterialLocalizations.of(context).formatShortDate(a.syncedAt!)}', 'updated ${MaterialLocalizations.of(context).formatShortDate(a.syncedAt!)}'),
      ].join(' · ')),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (syncing)
          const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
        else
          IconButton(
            tooltip: isYouTube ? context.tr('Actualiser', 'Refresh') : context.tr('Importer un nouvel export', 'Import a new export'),
            icon: const Icon(Icons.sync_rounded),
            onPressed: () => isYouTube ? service.sync(a) : _reimportTikTok(context, a),
          ),
        IconButton(
          tooltip: context.tr('Déconnecter', 'Disconnect'),
          icon: const Icon(Icons.logout_rounded),
          onPressed: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (d) => AlertDialog(
                title: Text(context.tr('Déconnecter ${a.name} ?', 'Disconnect ${a.name}?')),
                content: Text(context.tr('Ses favoris pas encore ajoutés disparaissent de la liste. La musique déjà ajoutée reste dans FLŌ.',
                    'Its favorites not yet added leave the list. Music already added stays in FLŌ.')),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('Annuler', 'Cancel'))),
                  FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(context.tr('Déconnecter', 'Disconnect'))),
                ],
              ),
            );
            if (ok == true) service.removeAccount(a);
          },
        ),
      ]),
      onTap: () => pushPage(context, AddScreen(accountId: a.id)),
    );
  }

  Future<void> _reimportTikTok(BuildContext context, Account a) async {
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['zip', 'json', 'txt']);
    final path = files.firstOrNull?.path;
    if (path == null || !context.mounted) return;
    final service = context.read<AccountsService>();
    // Nouvel export du même compte : on remplace l'ancien enregistrement.
    service.removeAccount(a);
    await service.addTikTokFromExport(a.name, path);
  }
}

/// Ajout d'un compte : YouTube (connexion Google) ou TikTok (export de données).
Future<void> addAccount(BuildContext context) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const CircleAvatar(child: Icon(Icons.smart_display_rounded)),
          title: const Text('YouTube'),
          subtitle: Text(context.tr('Connexion Google : tes vidéos aimées (YouTube et YouTube Music)', 'Google sign-in: your liked videos (YouTube and YouTube Music)')),
          onTap: () => Navigator.pop(sheet, 'youtube'),
        ),
        ListTile(
          leading: const CircleAvatar(child: Icon(Icons.music_video_rounded)),
          title: const Text('TikTok'),
          subtitle: Text(context.tr('Tes favoris, vidéos aimées et sons, depuis ton export TikTok', 'Your favorites, liked videos and sounds, from your TikTok export')),
          onTap: () => Navigator.pop(sheet, 'tiktok'),
        ),
        const SizedBox(height: 8),
      ]),
    ),
  );
  if (!context.mounted || choice == null) return;
  if (choice == 'youtube') {
    await _connectYouTube(context);
  } else if (choice == 'tiktok') {
    await _connectTikTok(context);
  }
}

Future<void> _connectYouTube(BuildContext context) async {
  final settings = context.read<Settings>();
  if (!GoogleSignIn.configured(settings)) {
    final ok = await showYouTubeSetup(context);
    if (ok != true || !context.mounted) return;
  }
  final service = context.read<AccountsService>();
  try {
    showSnack(context, context.tr('Connexion à Google dans le navigateur…', 'Signing in to Google in the browser…'));
    final a = await service.connectYouTube();
    if (context.mounted) showSnack(context, context.tr('${a.name} connecté : ${service.favoritesOf(a)} favori(s)', '${a.name} connected: ${service.favoritesOf(a)} favorite(s)'));
  } catch (e) {
    if (context.mounted) showSnack(context, context.tr('Connexion impossible : $e', 'Sign-in failed: $e'));
  }
}

Future<void> _connectTikTok(BuildContext context) async {
  final name = TextEditingController();
  int? limit = 100;
  final go = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, setState) => AlertDialog(
        title: Text(context.tr('Connecter TikTok', 'Connect TikTok')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            TextField(controller: name, decoration: InputDecoration(labelText: context.tr('Ton pseudo TikTok', 'Your TikTok username'), prefixText: '@')),
            const SizedBox(height: 16),
            Text(context.tr(
                'TikTok ne permet à aucune app de lire tes favoris directement. Une fois pour toutes :\n'
                    '1. TikTok › Profil › ☰ › Paramètres et confidentialité › Compte › Télécharger tes données, format JSON.\n'
                    '2. Quand le fichier est prêt, télécharge-le.\n'
                    '3. Choisis-le à l\'étape suivante.\n'
                    'Refais-le de temps en temps (icône ↻ du compte) pour les nouveaux favoris.',
                'TikTok lets no app read your favorites directly. Once:\n'
                    '1. TikTok › Profile › ☰ › Settings and privacy › Account › Download your data, JSON format.\n'
                    '2. When the file is ready, download it.\n'
                    '3. Pick it in the next step.\n'
                    'Redo it now and then (↻ on the account) for new favorites.')),
            const SizedBox(height: 12),
            Text(context.tr('Favoris à proposer (les plus récents) :', 'Favorites to suggest (most recent):')),
            Wrap(spacing: 8, children: [
              for (final n in const [50, 100, 200, 500, 0])
                ChoiceChip(label: Text(n == 0 ? context.tr('Tous', 'All') : '$n'), selected: (limit ?? 0) == n, onSelected: (_) => setState(() => limit = n == 0 ? null : n)),
            ]),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('Annuler', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(context.tr('Choisir l\'export', 'Pick the export'))),
        ],
      ),
    ),
  );
  if (go != true || !context.mounted) return;
  final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['zip', 'json', 'txt']);
  final path = files.firstOrNull?.path;
  if (path == null || !context.mounted) return;
  final service = context.read<AccountsService>();
  try {
    final a = await service.addTikTokFromExport(name.text.replaceFirst('@', ''), path, limit: limit);
    if (context.mounted) {
      showSnack(context, context.tr('@${a.name} connecté : ${service.favoritesOf(a)} favori(s) proposés', '@${a.name} connected: ${service.favoritesOf(a)} favorite(s) suggested'));
      pushPage(context, AddScreen(accountId: a.id));
    }
  } catch (e) {
    if (context.mounted) showSnack(context, context.tr('Export illisible : $e', 'Unreadable export: $e'));
  }
}

/// Configuration unique de la connexion Google (identifiant client gratuit).
Future<bool?> showYouTubeSetup(BuildContext context) {
  final s = context.read<Settings>();
  final desktopId = TextEditingController(text: s.googleDesktopClientId);
  final desktopSecret = TextEditingController(text: s.googleDesktopClientSecret);
  final iosId = TextEditingController(text: s.googleIosClientId);
  return showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(context.tr('Activer la connexion YouTube', 'Enable YouTube sign-in')),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(context.tr(
                'Une seule fois, gratuit, environ 5 minutes (FLŌ étant ton app personnelle, Google lui demande ton propre identifiant) :\n'
                    '1. console.cloud.google.com › Nouveau projet « FLŌ ».\n'
                    '2. API et services › Bibliothèque › « YouTube Data API v3 » › Activer.\n'
                    '3. Écran de consentement OAuth › Externe › ajoute ton adresse Gmail comme utilisateur test.\n'
                    '4. Identifiants › Créer › ID client OAuth :\n'
                    '   • « Application de bureau » pour Windows (ID + code secret) ;\n'
                    '   • « iOS », ID du bundle app.flo.music, pour l\'iPhone.\n'
                    '5. Colle les valeurs ci-dessous.',
                'Once, free, about 5 minutes (FLŌ being your personal app, Google asks for your own client ID):\n'
                    '1. console.cloud.google.com › New project “FLŌ”.\n'
                    '2. APIs & Services › Library › “YouTube Data API v3” › Enable.\n'
                    '3. OAuth consent screen › External › add your Gmail as a test user.\n'
                    '4. Credentials › Create › OAuth client ID:\n'
                    '   • “Desktop app” for Windows (ID + secret);\n'
                    '   • “iOS”, bundle ID app.flo.music, for iPhone.\n'
                    '5. Paste the values below.')),
            const SizedBox(height: 12),
            if (!Platform.isIOS) ...[
              TextField(controller: desktopId, decoration: InputDecoration(labelText: context.tr('ID client (bureau)', 'Client ID (desktop)'))),
              TextField(controller: desktopSecret, decoration: InputDecoration(labelText: context.tr('Code secret client (bureau)', 'Client secret (desktop)'))),
            ],
            if (Platform.isIOS) TextField(controller: iosId, decoration: InputDecoration(labelText: context.tr('ID client (iOS)', 'Client ID (iOS)'))),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: Text(context.tr('Annuler', 'Cancel'))),
        FilledButton(
          onPressed: () {
            s.googleDesktopClientId = desktopId.text;
            s.googleDesktopClientSecret = desktopSecret.text;
            s.googleIosClientId = iosId.text;
            Navigator.pop(d, GoogleSignIn.configured(s));
          },
          child: Text(context.tr('Enregistrer et se connecter', 'Save and sign in')),
        ),
      ],
    ),
  );
}
