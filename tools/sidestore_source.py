#!/usr/bin/env python3
"""Source SideStore / AltStore de FLŌ (format « source » AltStore 2).

Générée à chaque release et attachée à la release : l'adresse
https://github.com/<dépôt>/releases/latest/download/source.json donne
toujours la dernière version. Ajoutée une fois dans SideStore, elle fait
apparaître FLŌ avec un bouton « Mettre à jour » à chaque nouvelle version.

Usage : sidestore_source.py <étiquette vX.Y.Z> <ipa> <notes.md> <dépôt owner/nom> <sortie.json>
"""
import datetime
import json
import os
import re
import sys


def main() -> None:
    tag, ipa, notes_path, repo, out = sys.argv[1:6]
    version = tag.lstrip('v')
    build = '1'
    try:
        with open('app/pubspec.yaml', encoding='utf-8') as f:
            m = re.search(r'^version:\s*[0-9.]+\+(\d+)', f.read(), re.M)
            if m:
                build = m.group(1)
    except OSError:
        pass
    notes = ''
    if os.path.exists(notes_path):
        with open(notes_path, encoding='utf-8') as f:
            # Notes sans le tableau des fichiers (inutile dans SideStore).
            notes = f.read().split('### Fichiers')[0].strip()
    base = f'https://github.com/{repo}'
    source = {
        'name': 'FLŌ',
        'identifier': 'app.flo.music.source',
        'subtitle': 'Toute ta musique. Sans frontières. Sans interruption.',
        'sourceURL': f'{base}/releases/latest/download/source.json',
        'iconURL': f'https://raw.githubusercontent.com/{repo}/main/brand/app-icon-1024.png',
        'tintColor': 'FF3D5E',
        'apps': [
            {
                'name': 'FLŌ',
                'bundleIdentifier': 'app.flo.music',
                'developerName': 'FLŌ',
                'subtitle': 'Lecteur de musique : fichiers, iPhone, sons TikTok',
                'localizedDescription': 'Lecteur de musique local et sans publicité : ta musique, celle de l\'iPhone et tes sons favoris TikTok, en ligne ou hors ligne, avec transitions AutoRemix.',
                'iconURL': f'https://raw.githubusercontent.com/{repo}/main/brand/app-icon-1024.png',
                'tintColor': 'FF3D5E',
                'category': 'entertainment',
                'versions': [
                    {
                        'version': version,
                        'buildVersion': build,
                        'date': datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%SZ'),
                        'localizedDescription': notes,
                        'downloadURL': f'{base}/releases/download/{tag}/{os.path.basename(ipa)}',
                        'size': os.path.getsize(ipa),
                        'minOSVersion': '15.0',
                    }
                ],
                'appPermissions': {
                    'entitlements': [],
                    'privacy': {
                        'NSAppleMusicUsageDescription': 'FLŌ lit les titres de ta bibliothèque Musique.',
                        'NSPhotoLibraryUsageDescription': 'FLŌ importe le son des vidéos que tu choisis.',
                    },
                },
            }
        ],
        'news': [],
    }
    with open(out, 'w', encoding='utf-8') as f:
        json.dump(source, f, ensure_ascii=False, indent=2)


if __name__ == '__main__':
    main()
