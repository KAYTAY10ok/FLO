import 'dart:math';

import 'package:flo/player/play_queue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('lecture séquentielle et fin de file', () {
    final q = PlayQueue()..load([1, 2, 3]);
    expect(q.current, 1);
    expect(q.next(), 2);
    expect(q.next(), 3);
    expect(q.next(), isNull);
    expect(q.current, 3);
  });

  test('répéter la liste et répéter un titre', () {
    final q = PlayQueue()..load([1, 2]);
    q.repeat = QueueRepeat.all;
    q.next();
    expect(q.next(), 1);
    q.repeat = QueueRepeat.one;
    expect(q.next(auto: true), 1);
    expect(q.peekNext(auto: true), 1);
    expect(q.next(auto: false), 2, reason: 'un appui manuel sur Suivant avance quand même');
  });

  test('aléatoire : garde le titre courant en tête et revient à l\'ordre', () {
    final q = PlayQueue(random: Random(1))..load([1, 2, 3, 4, 5], startIndex: 2);
    q.setShuffle(true);
    expect(q.current, 3);
    expect(q.index, 0);
    expect(q.items.toSet(), {1, 2, 3, 4, 5});
    q.next();
    final cur = q.current;
    q.setShuffle(false);
    expect(q.current, cur);
    expect(q.items, [1, 2, 3, 4, 5]);
  });

  test('« Lire ensuite » s\'empile dans l\'ordre après le titre courant', () {
    final q = PlayQueue()..load([1, 2, 3]);
    q.playNext([10]);
    q.playNext([11]);
    expect(q.items, [1, 10, 11, 2, 3]);
    q.addToEnd([12]);
    expect(q.items.last, 12);
  });

  test('retirer, déplacer, vider', () {
    final q = PlayQueue()..load([1, 2, 3, 4], startIndex: 1);
    q.removeAt(0);
    expect(q.items, [2, 3, 4]);
    expect(q.current, 2);
    q.removeAt(0); // le titre courant n'est pas retirable
    expect(q.items, [2, 3, 4]);
    q.move(2, 1);
    expect(q.items, [2, 4, 3]);
    expect(q.current, 2);
    q.clearUpcoming();
    expect(q.items, [2]);
  });

  test('précédent et saut', () {
    final q = PlayQueue()..load([1, 2, 3]);
    q.jumpTo(2);
    expect(q.previous(), 2);
    q.jumpTo(0);
    expect(q.previous(), 1);
    q.repeat = QueueRepeat.all;
    expect(q.previous(), 3);
  });

  test('purge d\'un titre supprimé', () {
    final q = PlayQueue()..load([1, 2, 1, 3]);
    q.purge(1);
    expect(q.items, [1, 2, 3]);
  });
}
