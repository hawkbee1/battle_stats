import 'dart:typed_data';

import 'package:battle_stats/battle_stats.dart';
import 'package:test/test.dart';

void main() {
  group('decision 237 SectionsLearned', () {
    test('tells what a section learned of an event, and nothing of the '
        'events it did not', () {
      final learned = SectionsLearned()
        ..record(3, 0, 's-red', Learned.whole)
        ..record(3, 1, 's-blue', const Learned(shooter: false));

      expect(learned.of('s-red', 3, 0), Learned.whole);
      expect(learned.of('s-red', 3, 1), isNull);
      expect(learned.of('s-blue', 3, 1)!.shooter, isFalse);
      expect(learned.of('s-red', 4, 0), isNull);
      expect(learned.positions, [3]);
      expect(learned.isEmpty, isFalse);
      expect(SectionsLearned().isEmpty, isTrue);
    });

    test('a shot seen whole is whole; one seen in part is not', () {
      expect(Learned.whole.isWhole, isTrue);
      expect(const Learned(impacts: [0]).isWhole, isFalse);
      expect(const Learned(shooter: false).isWhole, isFalse);
    });

    test('forgets what it holds from a log position on', () {
      final learned = SectionsLearned()
        ..record(1, 0, 's-red', Learned.whole)
        ..record(2, 0, 's-red', Learned.whole)
        ..record(5, 0, 's-red', Learned.whole)
        ..forgetFrom(2);

      expect(learned.positions, [1]);
    });

    test('reads back what it encodes', () {
      final learned = SectionsLearned()
        ..record(0, 0, 's-red', Learned.whole)
        ..record(0, 2, 's-é', Learned.whole)
        ..record(300, 1, 's-red', const Learned(shooter: false))
        ..record(300, 1, 's-blue', const Learned(impacts: [0, 200]))
        ..record(
          70000,
          0,
          's-blue',
          const Learned(shooter: false, impacts: [1]),
        );

      final back = SectionsLearned.decode(learned.encode());

      expect(back.positions, learned.positions);
      for (final (section, position, index) in [
        ('s-red', 0, 0),
        ('s-é', 0, 2),
        ('s-red', 300, 1),
        ('s-blue', 300, 1),
        ('s-blue', 70000, 0),
        ('s-blue', 0, 0),
      ]) {
        expect(
          back.of(section, position, index),
          learned.of(section, position, index),
        );
      }
      expect(SectionsLearned.decode(SectionsLearned().encode()).isEmpty, true);
    });

    test('refuses data it did not encode', () {
      final good = (SectionsLearned()..record(1, 0, 's', Learned.whole))
          .encode();

      expect(
        () => SectionsLearned.decode(Uint8List.fromList([...good, 0])),
        throwsFormatException,
      );
      expect(
        () => SectionsLearned.decode(Uint8List.sublistView(good, 0, 3)),
        throwsFormatException,
      );
      // One section in the table, a record naming the second.
      expect(
        () => SectionsLearned.decode(
          Uint8List.fromList([1, 1, 0x73, 1, 1, 1, 0, 1, 1, 0]),
        ),
        throwsFormatException,
      );
      expect(
        () => SectionsLearned.decode(Uint8List.fromList(List.filled(10, 0xFF))),
        throwsFormatException,
      );
    });
  });
}
