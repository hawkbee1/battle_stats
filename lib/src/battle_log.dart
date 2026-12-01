import 'package:battle_protocol/battle_protocol.dart';
import 'package:battle_stats/src/log_roster.dart';
import 'package:battle_stats/src/sections_learned.dart';
import 'package:equatable/equatable.dart';

/// {@template log_row}
/// One row of a battle log as players read it (decisions 83, 143): when,
/// whose section and unit, what it was ordered to do, and what came of it.
///
/// A row of an accepted command has its [order] and every event it caused
/// at once. A row of the host's own entry has one event, with the [order]
/// it carried out when that order had waited for its weapon; without one, it is
/// something that happened on its own, such as a capture.
///
/// In a section's log, a shot the section saw only in part is in [fired]
/// (its outcome unknown, with only the hits it saw) or [unseenHits] (a hit
/// on its unit by a shooter it did not see), never in [events] (decisions
/// 234, 237).
/// {@endtemplate}
final class LogRow extends Equatable {
  /// {@macro log_row}
  const new({
    required this.at,
    required this.events,
    this.time,
    this.sectionId,
    this.accountId,
    this.unitId,
    this.unitType,
    this.order,
    this.origin,
    this.seq,
    this.fired = const [],
    this.unseenHits = const [],
  });

  /// The battle time.
  final Duration at;

  /// The date and time, in UTC; null for a log with no start time.
  final DateTime? time;

  /// The section; null for what concerns no section, such as a capture.
  final String? sectionId;

  /// The section's player.
  final String? accountId;

  /// The unit; null for a section's own order, such as a purchase.
  final String? unitId;

  /// The unit's type.
  final String? unitType;

  /// What the section ordered; null for what happened on its own.
  final Order? order;

  /// Who sent the order: player, AI or server.
  final Origin? origin;

  /// The order's sequence number.
  final int? seq;

  /// What came of it: the order's result (a hit or a miss with its damage,
  /// a move and its arrival, a capture, a refusal and its reason), or what
  /// happened.
  final List<BattleEvent> events;

  /// Shots of a unit the section saw, whose outcome it did not see: only
  /// the hits it saw (decision 237).
  final List<Fired> fired;

  /// Hits on a unit the section saw by a shooter it did not see: the hit
  /// and its damage, nothing of the shooter (decision 234).
  final List<UnseenHit> unseenHits;

  @override
  List<Object?> get props => [
    at,
    time,
    sectionId,
    accountId,
    unitId,
    unitType,
    order,
    origin,
    seq,
    events,
    fired,
    unseenHits,
  ];
}

/// An order that waits for its weapon: its row's who and what, and when it is
/// next checked.
typedef _Waiting = ({LogRow row, Duration until});

/// {@template battle_log}
/// The rows of a battle log as players read it (decisions 83, 143), from
/// the host's log read entry by entry in log order: one row per accepted
/// command; one row per event of the host's own entries, such as a shot
/// that waited for its weapon, a capture or the end of the battle.
///
/// The host's repeated checks of an order waiting for its weapon are left
/// out, and so is the start time, which dates every row. The rows of the
/// whole log hold every event; those of a section's log ([BattleLog.section])
/// only what it learned.
/// {@endtemplate}
final class BattleLog {
  /// {@macro battle_log}
  ///
  /// The whole log, with every event: for the host's developers and the
  /// statistics, never for players (decision 237).
  new() : sectionId = null, _learned = null;

  /// The log of [sectionId], cut to what it [learned] (decisions 234, 237):
  /// its own orders, and only the events it learned, a shot cut down to
  /// what it saw of it; another section's order is not in it. The entries
  /// it reads start at the log position 0.
  new section(String this.sectionId, SectionsLearned learned)
    : _learned = learned;

  /// The section whose log this is; null for the whole log.
  final String? sectionId;

  final SectionsLearned? _learned;
  final _roster = LogRoster();
  var _position = 0;
  final _rows = <LogRow>[];
  final _waiting = <int, _Waiting>{};
  DateTime? _startedAt;

  /// The rows so far.
  List<LogRow> get rows => List.unmodifiable(_rows);

  /// Reads [entries], in log order.
  void addAll(Iterable<LogEntry> entries) => entries.forEach(add);

  /// Reads [entry], the next of the log.
  void add(LogEntry entry) {
    final position = _position++;
    for (final event in entry.events) {
      _roster.learn(event);
      if (event is BattleStartTime) _startedAt = event.startedAt;
    }
    final (events, fired, unseenHits) = _cut(entry, position);
    final command = entry.command;
    if (command != null &&
        (sectionId == null || command.sender.sectionId == sectionId)) {
      final order = command.order;
      final row = _row(
        entry.at,
        sectionId: command.sender.sectionId,
        unitId: order is UnitOrder ? order.unitId : null,
        order: order,
        origin: command.origin,
        seq: command.seq,
        events: events,
        fired: fired,
        unseenHits: unseenHits,
      );
      _rows.add(row);
      for (final event in events) {
        if (event case OrderDelayed(:final seq, :final until)
            when seq == command.seq) {
          _waiting[seq] = (row: row, until: until);
        }
      }
      return;
    }
    final carriedOut = <int>{};
    for (final event in events) {
      switch (event) {
        case BattleStartTime():
          break;
        case OrderDelayed(:final seq, :final until):
          // Checked again: still waiting.
          if (_waiting[seq] case final waiting?) {
            _waiting[seq] = (row: waiting.row, until: until);
          }
        case OrderRefused(:final seq) when _waiting.containsKey(seq):
          _rows.add(_carriedOut(_waiting[seq]!.row, entry.at, event));
          carriedOut.add(seq);
        case _:
          final unitId = _unitOf(event);
          final waited = unitId == null ? null : _waitedAt(entry.at, unitId);
          if (waited != null) {
            _rows.add(_carriedOut(waited.value.row, entry.at, event));
            carriedOut.add(waited.key);
          } else {
            _rows.add(
              _row(
                entry.at,
                sectionId:
                    _sectionIn(event) ??
                    (unitId == null ? null : _roster.sectionOf(unitId)),
                unitId: unitId,
                events: [event],
              ),
            );
          }
      }
    }
    for (final shot in fired) {
      final waited = _waitedAt(entry.at, shot.attackerId);
      if (waited != null) {
        _rows.add(_carriedOut(waited.value.row, entry.at, null, fired: [shot]));
        carriedOut.add(waited.key);
      } else {
        _rows.add(
          _row(
            entry.at,
            sectionId: shot.sectionId,
            unitId: shot.attackerId,
            events: const [],
            fired: [shot],
          ),
        );
      }
    }
    carriedOut.forEach(_waiting.remove);
    for (final hit in unseenHits) {
      _rows.add(
        _row(
          entry.at,
          sectionId: _roster.sectionOf(hit.targetId),
          unitId: hit.targetId,
          events: const [],
          unseenHits: [hit],
        ),
      );
    }
  }

  /// The events of [entry], at the log [position], that this log shows:
  /// every one for the whole log; for a section's, those it learned, a shot
  /// it saw in part as [Fired] or [UnseenHit] (decisions 234, 237).
  (List<BattleEvent>, List<Fired>, List<UnseenHit>) _cut(
    LogEntry entry,
    int position,
  ) {
    final learned = _learned;
    if (learned == null) return (entry.events, const [], const []);
    final events = <BattleEvent>[];
    final fired = <Fired>[];
    final unseenHits = <UnseenHit>[];
    for (final (index, event) in entry.events.indexed) {
      final seen = learned.of(sectionId!, position, index);
      if (seen == null) continue;
      if (seen.isWhole || event is! Attacked) {
        events.add(event);
        continue;
      }
      final impacts = [
        for (final (at, impact) in event.impacts.indexed)
          if (seen.impacts?.contains(at) ?? true) impact,
      ];
      if (!seen.shooter) {
        unseenHits.addAll([
          for (final impact in impacts)
            UnseenHit(
              targetId: impact.targetId,
              damage: impact.damage,
              result: impact.result,
            ),
        ]);
      } else {
        fired.add(
          Fired(
            attackerId: event.attackerId,
            sectionId: event.sectionId,
            weapon: event.weapon,
            shots: 1,
            impacts: impacts,
          ),
        );
      }
    }
    return (events, fired, unseenHits);
  }

  LogRow _row(
    Duration at, {
    required List<BattleEvent> events,
    String? sectionId,
    String? unitId,
    Order? order,
    Origin? origin,
    int? seq,
    List<Fired> fired = const [],
    List<UnseenHit> unseenHits = const [],
  }) => LogRow(
    at: at,
    time: _startedAt?.add(at),
    sectionId: sectionId,
    accountId: sectionId == null ? null : _roster.accountOf(sectionId),
    unitId: unitId,
    unitType: unitId == null ? null : _roster.unitTypeOf(unitId),
    order: order,
    origin: origin,
    seq: seq,
    events: List.unmodifiable(events),
    fired: List.unmodifiable(fired),
    unseenHits: List.unmodifiable(unseenHits),
  );

  /// The order of [unitId] that waited for its weapon until [at], if any.
  MapEntry<int, _Waiting>? _waitedAt(Duration at, String unitId) => _waiting
      .entries
      .where(
        (waiting) =>
            waiting.value.until == at && waiting.value.row.unitId == unitId,
      )
      .firstOrNull;

  /// The row of [waited], an order that waited for its weapon, carried out or
  /// refused at [at] with [event], or with a shot the section saw in part
  /// ([fired]).
  LogRow _carriedOut(
    LogRow waited,
    Duration at,
    BattleEvent? event, {
    List<Fired> fired = const [],
  }) => _row(
    at,
    sectionId: waited.sectionId,
    unitId: waited.unitId,
    order: waited.order,
    origin: waited.origin,
    seq: waited.seq,
    events: [?event],
    fired: fired,
  );

  /// The unit that acts in [event]; null for an event of no unit.
  static String? _unitOf(BattleEvent event) => switch (event) {
    Attacked(:final attackerId) => attackerId,
    MoveStarted(:final moverId) || MoveStopped(:final moverId) => moverId,
    Crushed(:final byId) => byId,
    WeaponPickedUp(:final unitId) ||
    WeaponSwapped(:final unitId) ||
    TimeOnlyStarted(:final unitId) ||
    Embarked(:final unitId) ||
    Disembarked(:final unitId) ||
    BuildStarted(:final unitId) ||
    RepairStarted(:final unitId) ||
    WorkResumed(:final unitId) ||
    WorkInterrupted(:final unitId) ||
    UnitHealed(:final unitId) ||
    ObservationStarted(:final unitId) ||
    AddedToCapture(:final unitId) ||
    AddedToPush(:final unitId) ||
    UnitStored(:final unitId) ||
    RecallBegan(:final unitId) ||
    UnitDeployed(:final unitId) ||
    NodePurchased(:final unitId) ||
    UnitPurchased(:final unitId) => unitId,
    _ => null,
  };

  /// The section [event] names as its own; null when it names none.
  static String? _sectionIn(BattleEvent event) => switch (event) {
    Attacked(:final sectionId) ||
    SectionJoined(:final sectionId) ||
    SectionLocked(:final sectionId) ||
    UnitPurchased(:final sectionId) ||
    WeaponPurchased(:final sectionId) => sectionId,
    MoneyTransferred(:final fromSectionId) => fromSectionId,
    _ => null,
  };
}
