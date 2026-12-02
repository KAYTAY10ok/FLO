import 'dart:math';

enum QueueRepeat { off, all, one }

/// File d'attente pure (sans dépendance audio), testable unitairement.
///
/// [_order] contient les identifiants dans l'ordre de lecture effectif
/// (mélangé ou non) ; [_base] conserve l'ordre du contexte d'origine.
class PlayQueue {
  PlayQueue({Random? random}) : _random = random ?? Random();

  final Random _random;
  List<int> _base = [];
  List<int> _order = [];
  int _index = -1;
  bool _shuffle = false;
  QueueRepeat repeat = QueueRepeat.off;

  /// Nombre de titres ajoutés via « Lire ensuite » encore devant le curseur.
  int _upNextCount = 0;

  List<int> get items => List.unmodifiable(_order);
  int get index => _index;
  bool get shuffle => _shuffle;
  bool get isEmpty => _order.isEmpty;
  int get length => _order.length;
  int? get current => (_index >= 0 && _index < _order.length) ? _order[_index] : null;
  int get upNextCount => _upNextCount;

  /// Titres qui suivent le titre courant.
  List<int> get upcoming => _index + 1 < _order.length ? _order.sublist(_index + 1) : const [];

  void load(List<int> ids, {int startIndex = 0, bool? shuffle}) {
    _base = List.of(ids);
    _order = List.of(ids);
    _index = ids.isEmpty ? -1 : startIndex.clamp(0, ids.length - 1);
    _upNextCount = 0;
    if (shuffle != null) _shuffle = shuffle;
    if (_shuffle) _applyShuffle();
  }

  /// Restaure un état sauvegardé tel quel.
  void restore({required List<int> order, required List<int> base, required int index, required bool shuffle, required QueueRepeat repeat}) {
    _order = List.of(order);
    _base = List.of(base);
    _index = order.isEmpty ? -1 : index.clamp(0, order.length - 1);
    _shuffle = shuffle;
    this.repeat = repeat;
    _upNextCount = 0;
  }

  List<int> get baseOrder => List.unmodifiable(_base);

  void _applyShuffle() {
    final cur = current;
    final rest = List.of(_base);
    if (cur != null) rest.remove(cur);
    rest.shuffle(_random);
    _order = [?cur, ...rest];
    _index = cur == null ? -1 : 0;
  }

  void setShuffle(bool value) {
    if (value == _shuffle) return;
    _shuffle = value;
    _upNextCount = 0;
    if (value) {
      _applyShuffle();
    } else {
      final cur = current;
      _order = List.of(_base);
      _index = cur == null ? -1 : _order.indexOf(cur);
    }
  }

  QueueRepeat cycleRepeat() {
    repeat = QueueRepeat.values[(repeat.index + 1) % QueueRepeat.values.length];
    return repeat;
  }

  /// Identifiant qui sera joué après le titre courant, sans avancer.
  /// [auto] : passage automatique en fin de piste (respecte « répéter un titre »).
  int? peekNext({bool auto = true}) {
    if (_order.isEmpty) return null;
    if (auto && repeat == QueueRepeat.one) return current;
    if (_index + 1 < _order.length) return _order[_index + 1];
    if (repeat == QueueRepeat.all) return _order.first;
    return null;
  }

  /// Avance. Retourne le nouvel identifiant ou null en fin de file.
  int? next({bool auto = true}) {
    if (_order.isEmpty) return null;
    if (auto && repeat == QueueRepeat.one) return current;
    if (_upNextCount > 0) _upNextCount--;
    if (_index + 1 < _order.length) {
      _index++;
    } else if (repeat == QueueRepeat.all) {
      if (_shuffle) {
        final last = current;
        final rest = List.of(_base)..shuffle(_random);
        // Évite de rejouer immédiatement le même titre.
        if (rest.length > 1 && rest.first == last) rest.add(rest.removeAt(0));
        _order = rest;
      }
      _index = 0;
    } else {
      return null;
    }
    return current;
  }

  int? previous() {
    if (_order.isEmpty) return null;
    if (_index > 0) {
      _index--;
    } else if (repeat == QueueRepeat.all) {
      _index = _order.length - 1;
    }
    return current;
  }

  void jumpTo(int position) {
    if (position < 0 || position >= _order.length) return;
    _index = position;
    _upNextCount = 0;
  }

  /// « Lire ensuite » : insère après le titre courant et les précédents ajouts.
  void playNext(List<int> ids) {
    if (_order.isEmpty) {
      load(ids);
      return;
    }
    final at = _index + 1 + _upNextCount;
    _order.insertAll(at, ids);
    final baseAt = current == null ? _base.length : _base.indexOf(current!) + 1;
    _base.insertAll(baseAt.clamp(0, _base.length), ids);
    _upNextCount += ids.length;
  }

  void addToEnd(List<int> ids) {
    if (_order.isEmpty) {
      load(ids);
      return;
    }
    _order.addAll(ids);
    _base.addAll(ids);
  }

  void removeAt(int position) {
    if (position < 0 || position >= _order.length || position == _index) return;
    final id = _order.removeAt(position);
    final bi = _base.indexOf(id);
    if (bi >= 0) _base.removeAt(bi);
    if (position < _index) _index--;
    if (position > _index && position <= _index + _upNextCount) _upNextCount--;
  }

  void move(int from, int to) {
    if (from < 0 || from >= _order.length || to < 0 || to >= _order.length || from == to) return;
    final cur = current;
    final id = _order.removeAt(from);
    _order.insert(to, id);
    if (!_shuffle) _base = List.of(_order);
    _index = cur == null ? -1 : _order.indexOf(cur);
    _upNextCount = 0;
  }

  /// Vide tout sauf le titre courant.
  void clearUpcoming() {
    final cur = current;
    _order = [?cur];
    _base = [?cur];
    _index = cur == null ? -1 : 0;
    _upNextCount = 0;
  }

  /// Retire un identifiant partout (titre supprimé de la bibliothèque).
  void purge(int id) {
    for (var i = _order.length - 1; i >= 0; i--) {
      if (_order[i] == id && i != _index) removeAt(i);
    }
  }
}
