import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nativeapi/nativeapi.dart' as na;
import 'package:path/path.dart' as p;

import '../player/player_controller.dart';
import 'window_service.dart';

/// Icône FLŌ dans la zone de notification Windows (près de l'horloge) :
/// clic = afficher la fenêtre, clic droit = commandes de lecture.
class TrayService {
  TrayService._(this.player, this._tray, this._menu, this._playItem, this._playLabel, this._pauseLabel);

  final String _playLabel;
  final String _pauseLabel;

  final PlayerController player;
  final na.TrayIcon _tray;
  final na.Menu _menu;
  final na.MenuItem _playItem;
  final _actions = <int, FutureOr<void> Function()>{};

  static Future<TrayService?> attach(PlayerController player, {required String Function(String fr, String en) tr}) async {
    if (kIsWeb || !Platform.isWindows) return null;
    try {
      final tray = na.TrayIcon.create();
      final menu = na.Menu.create();
      if (tray == null || menu == null) return null;
      final dir = p.join(p.dirname(Platform.resolvedExecutable), 'data', 'flutter_assets', 'assets');
      final icon = na.Image.fromFile(p.join(dir, 'tray-icon.ico')) ?? na.Image.fromFile(p.join(dir, 'tray-icon.png'));
      if (icon != null) tray.icon = icon;
      tray.setTooltip('FLŌ');

      na.MenuItem item(String label) => na.MenuItem.createWithLabelAndType(label, na.MenuItemType.normal)!;
      final play = item(tr('Lecture / Pause', 'Play / Pause'));
      final service = TrayService._(player, tray, menu, play, tr('▶  Lecture', '▶  Play'), tr('⏸  Pause', '⏸  Pause'));

      void add(na.MenuItem i, FutureOr<void> Function() action) {
        menu.addItem(i);
        service._actions[i.id] = action;
        i.addListener((e) {
          if (e is na.MenuItemClickedEvent) service._actions[e.itemId]?.call();
        });
      }

      add(play, player.togglePlay);
      add(item(tr('Suivant', 'Next')), player.next);
      add(item(tr('Précédent', 'Previous')), player.previous);
      menu.addSeparator();
      add(item(tr('Afficher FLŌ', 'Show FLŌ')), () => WindowService.instance.showMain());
      add(item(tr('Mini-lecteur', 'Mini player')), () => WindowService.instance.toggleMini());
      menu.addSeparator();
      add(item(tr('Quitter', 'Quit')), () async {
        await player.pause(); // enregistre la position
        exit(0);
      });

      tray.setContextMenu(menu);
      tray.setContextMenuTrigger(na.ContextMenuTrigger.rightClicked);
      tray.addListener((e) {
        if (e is na.TrayIconClickedEvent || e is na.TrayIconDoubleClickedEvent) WindowService.instance.showMain();
      });
      tray.setVisible(true);
      player.addListener(service._update);
      service._update();
      return service;
    } catch (e) {
      debugPrint('Icône de notification indisponible : $e');
      return null;
    }
  }

  String? _lastTip;
  bool? _lastPlaying;

  void _update() {
    final t = player.current;
    final tip = t == null ? 'FLŌ' : 'FLŌ — ${t.title}${t.displayArtist.isEmpty ? '' : ' · ${t.displayArtist}'}';
    if (tip != _lastTip) {
      _lastTip = tip;
      // Infobulle limitée à 127 caractères par Windows.
      _tray.setTooltip(tip.length > 120 ? '${tip.substring(0, 117)}…' : tip);
    }
    if (_lastPlaying != player.playing) {
      _lastPlaying = player.playing;
      _playItem.label = player.playing ? _pauseLabel : _playLabel;
    }
  }

  void dispose() {
    player.removeListener(_update);
    _tray.setVisible(false);
    _menu.dispose();
    _tray.dispose();
  }
}
