import 'dart:typed_data';

import 'package:equatable/equatable.dart';

/// {@template learned}
/// What one section learned of one logged event (decisions 234, 237): the
/// whole event, or, for a shot, part of it. A section that learned nothing
/// of an event has no [Learned] for it.
/// {@endtemplate}
final class Learned extends Equatable {
  /// {@macro learned}
  const new({this.shooter = true, this.impacts});

  /// The whole event.
  static const whole = Learned();

  /// For a shot: whether the section saw the shooter. A hit by a shooter it
  /// does not see keeps the hit and drops the shooter (decision 234).
  final bool shooter;

  /// For a shot: the positions in its impacts of the hits the section saw;
  /// null when it saw them all.
  final List<int>? impacts;

  /// Whether the section learned the whole event.
  bool get isWhole => shooter && impacts == null;

  @override
  List<Object?> get props => [shooter, impacts];
}

/// {@template sections_learned}
/// What each section learned of each event of a battle's log, by the log
/// position of the event's entry and the event's place in it (decisions 234,
/// 237): the host records it during the battle, from the visibility its
/// update stream uses, and `BattleLog` cuts a section's log by it.
///
/// [encode] and [SectionsLearned.decode] give it a compact binary form,
/// for the battle's snapshots.
/// {@endtemplate}
final class SectionsLearned {
  /// {@macro sections_learned}
  new();

  /// The record [data] holds, as [encode] wrote it.
  ///
  /// Throws a [FormatException] for data [encode] did not write.
  factory decode(Uint8List data) {
    final reader = _Reader(data);
    final learned = SectionsLearned();
    final sections = [for (var i = reader.count(); i > 0; i--) reader.text()];
    var position = 0;
    for (var p = reader.count(); p > 0; p--) {
      position += reader.count();
      for (var e = reader.count(); e > 0; e--) {
        final index = reader.count();
        for (var s = reader.count(); s > 0; s--) {
          final section = reader.count();
          if (section >= sections.length) {
            throw const FormatException('a section out of the table');
          }
          final flags = reader.count();
          final impacts = flags & 2 == 0
              ? null
              : [for (var i = reader.count(); i > 0; i--) reader.count()];
          learned.record(
            position,
            index,
            sections[section],
            flags == 0
                ? Learned.whole
                : Learned(shooter: flags & 1 == 0, impacts: impacts),
          );
        }
      }
    }
    reader.end();
    return learned;
  }

  final _byPosition = <int, Map<int, Map<String, Learned>>>{};

  /// Whether nothing is recorded.
  bool get isEmpty => _byPosition.isEmpty;

  /// The log positions with something recorded, in order.
  List<int> get positions => _byPosition.keys.toList()..sort();

  /// Records that [sectionId] learned [learned] of the event at [index] of
  /// the entry at the log [position].
  void record(int position, int index, String sectionId, Learned learned) =>
      ((_byPosition[position] ??= {})[index] ??= {})[sectionId] = learned;

  /// What [sectionId] learned of the event at [index] of the entry at the
  /// log [position]; null when it learned nothing of it.
  Learned? of(String sectionId, int position, int index) =>
      _byPosition[position]?[index]?[sectionId];

  /// Forgets what is recorded from the log [position] on: a battle restored
  /// at that position records it again.
  void forgetFrom(int position) =>
      _byPosition.removeWhere((at, _) => at >= position);

  /// The record in a compact binary form: a table of the sections, then,
  /// position by position, each event with each section and what it
  /// learned, in variable-length integers.
  Uint8List encode() {
    final sections = <String, int>{};
    final out = _Writer();
    final body = _Writer();
    var last = 0;
    final positions = this.positions;
    body.count(positions.length);
    for (final position in positions) {
      body.count(position - last);
      last = position;
      final events = _byPosition[position]!;
      body.count(events.length);
      for (final MapEntry(key: index, value: learnedBy) in events.entries) {
        body
          ..count(index)
          ..count(learnedBy.length);
        for (final MapEntry(key: section, value: learned)
            in learnedBy.entries) {
          body
            ..count(sections.putIfAbsent(section, () => sections.length))
            ..count(
              (learned.shooter ? 0 : 1) | (learned.impacts == null ? 0 : 2),
            );
          if (learned.impacts case final impacts?) {
            body.count(impacts.length);
            impacts.forEach(body.count);
          }
        }
      }
    }
    out.count(sections.length);
    sections.keys.forEach(out.text);
    return (BytesBuilder(copy: false)
          ..add(out.bytes)
          ..add(body.bytes))
        .takeBytes();
  }
}

final class _Writer {
  final _bytes = BytesBuilder();

  Uint8List get bytes => _bytes.takeBytes();

  void count(int value) {
    var rest = value;
    while (rest >= 0x80) {
      _bytes.addByte((rest & 0x7F) | 0x80);
      rest >>= 7;
    }
    _bytes.addByte(rest);
  }

  void text(String value) {
    final units = value.codeUnits;
    count(units.length);
    units.forEach(count);
  }
}

final class _Reader {
  new(this._data);

  final Uint8List _data;
  var _at = 0;

  int count() {
    var value = 0;
    for (var shift = 0; ; shift += 7) {
      if (_at >= _data.length || shift > 56) {
        throw const FormatException('not a record of what sections learned');
      }
      final byte = _data[_at++];
      value |= (byte & 0x7F) << shift;
      if (byte < 0x80) return value;
    }
  }

  String text() =>
      String.fromCharCodes([for (var i = count(); i > 0; i--) count()]);

  void end() {
    if (_at != _data.length) {
      throw const FormatException('bytes after the record');
    }
  }
}
