import 'dart:io';
import 'dart:ui' show Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:window_manager/window_manager.dart';

/// Fenêtre Windows : taille minimale, mini-lecteur toujours au premier plan.
class WindowService extends ChangeNotifier {
  WindowService._();

  static final instance = WindowService._();

  bool get supported => !kIsWeb && (Platform.isWindows || Platform.isMacOS);

  bool _mini = false;
  bool get isMini => _mini;
  Rect? _savedBounds;
  Window? _window;

  static const miniSize = Size(380, 112);
  static const minSize = Size(720, 520);

  Future<void> init() async {
    if (!supported) return;
    try {
      final w = WindowManager.instance.getCurrent();
      if (w == null) return;
      _window = w;
      w.title = 'FLŌ';
      w.minimumSize = minSize.toNative();
      if (w.size.toSize().width < minSize.width) w.setSize(const Size(1280, 800).toNative(), false);
      w.show();
      w.focus();
    } catch (e) {
      debugPrint('Fenêtre native indisponible : $e');
    }
  }

  Future<void> toggleMini({double opacity = 1}) => setMini(!_mini, opacity: opacity);

  Future<void> setMini(bool mini, {double opacity = 1}) async {
    final w = _window;
    if (w == null || mini == _mini) return;
    _mini = mini;
    notifyListeners();
    if (mini) {
      _savedBounds = w.bounds.toRect();
      w.titleBarStyle = TitleBarStyle.hidden;
      w.isWindowControlButtonsVisible = false;
      w.minimumSize = miniSize.toNative();
      w.setSize(miniSize.toNative(), true);
      w.isResizable = false;
      w.isAlwaysOnTop = true;
      w.opacity = opacity;
    } else {
      w.isAlwaysOnTop = false;
      w.opacity = 1;
      w.isResizable = true;
      w.titleBarStyle = TitleBarStyle.normal;
      w.isWindowControlButtonsVisible = true;
      w.minimumSize = minSize.toNative();
      if (_savedBounds != null) w.bounds = _savedBounds!.toNative();
    }
  }

  /// Ramène la fenêtre au premier plan (depuis l'icône de notification).
  Future<void> showMain() async {
    final w = _window;
    if (w == null) return;
    if (_mini) await setMini(false);
    w.show();
    w.restore();
    w.focus();
  }

  Future<void> setOpacity(double v) async {
    if (_mini) _window?.opacity = v;
  }

  Future<void> startDrag() async => _window?.startDragging();
}
