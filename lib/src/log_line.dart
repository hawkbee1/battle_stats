import 'dart:convert';

import 'package:battle_protocol/battle_protocol.dart';
import 'package:battle_stats/src/battle_log.dart';
import 'package:equatable/equatable.dart';

/// {@template log_action}
/// What a row's section ordered, in a form any reader can show: its [kind]
/// and, for some, its [target].
/// {@endtemplate}
final class LogAction extends Equatable {
  /// {@macro log_action}
  const new(this.kind, {this.target});

  /// The order's kind in snake case: `move`, `fire`, `fire_at`, `capture`,
  /// `push`, `buy_unit`, or the order's type in words for the others.
  final String kind;

  /// The unit, relic or unit type it aims at, or the place, `x, y` in metres.
  final String? target;

  @override
  List<Object?> get props => [kind, target];
}

/// {@template log_result}
/// One thing that came of a row, in a form any reader can show: its [kind],
/// the [subject] it concerns, the [damage] done and a [detail].
/// {@endtemplate}
final class LogResult extends Equatable {
  /// {@macro log_result}
  const new(this.kind, {this.subject, this.damage, this.detail});

  /// What happened, in snake case: `hit` (with the unit hit, the damage and
  /// what became of it), `missed`, `fired_unknown` (a shot whose outcome the
  /// section did not see), `hit_by_unseen` (a hit on a unit by a shooter it
  /// did not see), `moving` (with when it arrives), `stopped` (with where),
  /// `refused` (with why), `waiting` (with until when), `capturing`,
  /// `captured` (with by which team), or the event's type in words.
  final String kind;

  /// The unit, relic or weapon it concerns.
  final String? subject;

  /// The HP it cost.
  final double? damage;

  /// A detail: an impact's result, a reason, a time or a place.
  final String? detail;

  @override
  List<Object?> get props => [kind, subject, damage, detail];
}

/// {@template log_line}
/// A row of a battle log in the form players read it, as plain values (the
/// files of `bt_battle_logs`, the backend's answer, the app): when, whose
/// section and [player], which unit, the [action] ordered and its
/// [results].
///
/// The [player] is whatever the writer puts there: the section's account in
/// the files the host writes, the player's name in what players read
/// (UNIT-32).
/// {@endtemplate}
final class LogLine extends Equatable {
  /// {@macro log_line}
  const new({
    required this.at,
    this.time,
    this.sectionId,
    this.player,
    this.unitId,
    this.unitType,
    this.action,
    this.results = const [],
    this.origin,
    this.seq,
  });

  /// The line of [row], whose section's player is [row]'s account.
  factory fromRow(LogRow row) => LogLine(
    at: row.at,
    time: row.time,
    sectionId: row.sectionId,
    player: row.accountId,
    unitId: row.unitId,
    unitType: row.unitType,
    action: switch (row.order) {
      final Order order => _action(order),
      null => null,
    },
    results: [
      ...row.events.expand(_results),
      for (final shot in row.fired) ...[
        LogResult('fired_unknown', subject: shot.weapon),
        ...shot.impacts.map(_hit),
      ],
      for (final hit in row.unseenHits)
        LogResult(
          'hit_by_unseen',
          subject: hit.targetId,
          damage: hit.damage,
          detail: hit.result.name,
        ),
    ],
    origin: row.origin?.name,
    seq: row.seq,
  );

  /// The line [json] holds, as [toJson] wrote it.
  ///
  /// Throws a [FormatException] for JSON [toJson] did not write.
  factory fromJson(Object? json) {
    if (json case {'at': final int at, 'results': final List<Object?> results}
        when json is Map<String, Object?>) {
      final action = _maybe<Map<String, Object?>>(json, 'action');
      return LogLine(
        at: Duration(milliseconds: at),
        time: switch (_maybe<String>(json, 'time')) {
          final String time => DateTime.parse(time),
          null => null,
        },
        sectionId: _maybe(json, 'section'),
        player: _maybe(json, 'player'),
        unitId: _maybe(json, 'unit'),
        unitType: _maybe(json, 'unit_type'),
        action: action == null
            ? null
            : LogAction(
                _required(action, 'kind'),
                target: _maybe(action, 'target'),
              ),
        results: [
          for (final result in results)
            if (result case final Map<String, Object?> result)
              LogResult(
                _required(result, 'kind'),
                subject: _maybe(result, 'subject'),
                damage: _maybe<num>(result, 'damage')?.toDouble(),
                detail: _maybe(result, 'detail'),
              )
            else
              throw FormatException('a result is not an object: $result'),
        ],
        origin: _maybe(json, 'origin'),
        seq: _maybe(json, 'seq'),
      );
    }
    throw const FormatException('not a battle log line');
  }

  /// The battle time.
  final Duration at;

  /// The date and time, in UTC; null for a log with no start time.
  final DateTime? time;

  /// The section; null for what concerns no section.
  final String? sectionId;

  /// The section's player: an account or a name (see above).
  final String? player;

  /// The unit.
  final String? unitId;

  /// The unit's type.
  final String? unitType;

  /// What the section ordered; null for what happened on its own.
  final LogAction? action;

  /// What came of it.
  final List<LogResult> results;

  /// Who sent the order: `player`, `ai` or `server`.
  final String? origin;

  /// The order's sequence number.
  final int? seq;

  /// This line with [player] as its player.
  LogLine withPlayer(String? player) => LogLine(
    at: at,
    time: time,
    sectionId: sectionId,
    player: player,
    unitId: unitId,
    unitType: unitType,
    action: action,
    results: results,
    origin: origin,
    seq: seq,
  );

  /// This line as JSON, which [LogLine.fromJson] reads back.
  Map<String, Object?> toJson() => {
    'at': at.inMilliseconds,
    if (time != null) 'time': time!.toUtc().toIso8601String(),
    if (sectionId != null) 'section': sectionId,
    if (player != null) 'player': player,
    if (unitId != null) 'unit': unitId,
    if (unitType != null) 'unit_type': unitType,
    if (action case final action?)
      'action': {
        'kind': action.kind,
        if (action.target != null) 'target': action.target,
      },
    'results': [
      for (final result in results)
        {
          'kind': result.kind,
          if (result.subject != null) 'subject': result.subject,
          if (result.damage != null) 'damage': result.damage,
          if (result.detail != null) 'detail': result.detail,
        },
    ],
    if (origin != null) 'origin': origin,
    if (seq != null) 'seq': seq,
  };

  @override
  List<Object?> get props => [
    at,
    time,
    sectionId,
    player,
    unitId,
    unitType,
    action,
    results,
    origin,
    seq,
  ];
}

/// [lines] as text: one JSON object a line.
String encodeLogLines(Iterable<LogLine> lines) =>
    lines.map((line) => '${jsonEncode(line.toJson())}\n').join();

/// The lines of [text], as [encodeLogLines] wrote them.
///
/// Throws a [FormatException] for text [encodeLogLines] did not write.
List<LogLine> decodeLogLines(String text) => [
  for (final line in const LineSplitter().convert(text))
    if (line.isNotEmpty) LogLine.fromJson(jsonDecode(line)),
];

/// The value of [key] in [map]; null when it has none.
///
/// Throws a [FormatException] for a value that is not a [T].
T? _maybe<T extends Object>(Map<String, Object?> map, String key) =>
    switch (map[key]) {
      null => null,
      final T value => value,
      _ => throw FormatException('$key is not a $T'),
    };

/// The value of [key] in [map].
///
/// Throws a [FormatException] when it has none or it is not a [T].
T _required<T extends Object>(Map<String, Object?> map, String key) =>
    _maybe<T>(map, key) ?? (throw FormatException('no $key'));

LogAction _action(Order order) => switch (order) {
  Move(:final to) => LogAction('move', target: _place(to)),
  Fire(:final targetId) => LogAction('fire', target: targetId),
  FireAtPosition(:final target) => LogAction('fire_at', target: _place(target)),
  Capture(:final relicId) => LogAction('capture', target: relicId),
  Push(:final relicId) => LogAction('push', target: relicId),
  BuyUnit(:final unitType) => LogAction('buy_unit', target: unitType),
  _ => LogAction(_words(order)),
};

Iterable<LogResult> _results(BattleEvent event) => switch (event) {
  Attacked(:final weapon, :final hit, :final impacts) => [
    LogResult(hit ? 'hit' : 'missed', subject: weapon),
    ...impacts.map(_hit),
  ],
  MoveStarted(:final arrivesAt) => [
    LogResult('moving', detail: _clock(arrivesAt)),
  ],
  MoveStopped(:final at) => [LogResult('stopped', detail: _place(at))],
  OrderRefused(:final reason) => [LogResult('refused', detail: reason)],
  OrderDelayed(:final until) => [LogResult('waiting', detail: _clock(until))],
  AddedToCapture(:final relicId) => [LogResult('capturing', subject: relicId)],
  RelicCaptured(:final relicId, :final team) => [
    LogResult('captured', subject: relicId, detail: team),
  ],
  _ => [LogResult(_words(event))],
};

LogResult _hit(Impact impact) => LogResult(
  'hit',
  subject: impact.targetId,
  damage: impact.damage,
  detail: impact.result.name,
);

/// The type of [value] in snake case, for example `unit_stored`.
String _words(Object value) => value.runtimeType
    .toString()
    .replaceAllMapped(RegExp('[A-Z]'), (match) => '_${match[0]!.toLowerCase()}')
    .substring(1);

String _place(Position position) =>
    '${(position.xCm / 100).round()}, ${(position.yCm / 100).round()}';

String _clock(Duration time) =>
    '${time.inHours}:${(time.inMinutes % 60).toString().padLeft(2, '0')}:'
    '${(time.inSeconds % 60).toString().padLeft(2, '0')}';
