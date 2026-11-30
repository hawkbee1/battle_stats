import 'package:battle_protocol/battle_protocol.dart';
import 'package:battle_stats/src/log_roster.dart';
import 'package:equatable/equatable.dart';

/// {@template log_row}
/// One row of a battle log as players read it (decisions 83, 143): when,
/// whose section and unit, what it was ordered to do, and what came of it.
///
/// A row of an accepted command has its [order] and every event it caused
/// at once. A row of the host's own entry has one event, with the [order]
/// it carried out when that order had waited for its weapon; without one, it is
/// something that happened on its own, such as a capture.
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
/// out, and so is the start time, which dates every row. The rows hold every
/// event: they are not filtered for what a section saw (decision 237).
/// {@endtemplate}
final class BattleLog {
  /// {@macro battle_log}
  new();

  final _roster = LogRoster();
  final _rows = <LogRow>[];
  final _waiting = <int, _Waiting>{};
  DateTime? _startedAt;

  /// The rows so far.
  List<LogRow> get rows => List.unmodifiable(_rows);

  /// Reads [entries], in log order.
  void addAll(Iterable<LogEntry> entries) => entries.forEach(add);

  /// Reads [entry], the next of the log.
  void add(LogEntry entry) {
    for (final event in entry.events) {
      _roster.learn(event);
      if (event is BattleStartTime) _startedAt = event.startedAt;
    }
    final command = entry.command;
    if (command != null) {
      final order = command.order;
      final row = _row(
        entry.at,
        sectionId: command.sender.sectionId,
        unitId: order is UnitOrder ? order.unitId : null,
        order: order,
        origin: command.origin,
        seq: command.seq,
        events: entry.events,
      );
      _rows.add(row);
      for (final event in entry.events) {
        if (event case OrderDelayed(:final seq, :final until)
            when seq == command.seq) {
          _waiting[seq] = (row: row, until: until);
        }
      }
      return;
    }
    final carriedOut = <int>{};
    for (final event in entry.events) {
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
          final waited = _waiting.entries
              .where(
                (waiting) =>
                    waiting.value.until == entry.at &&
                    waiting.value.row.unitId == unitId,
              )
              .firstOrNull;
          if (unitId != null && waited != null) {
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
    carriedOut.forEach(_waiting.remove);
  }

  LogRow _row(
    Duration at, {
    required List<BattleEvent> events,
    String? sectionId,
    String? unitId,
    Order? order,
    Origin? origin,
    int? seq,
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
  );

  /// The row of [waited], an order that waited for its weapon, carried out or
  /// refused at [at] with [event].
  LogRow _carriedOut(LogRow waited, Duration at, BattleEvent event) => _row(
    at,
    sectionId: waited.sectionId,
    unitId: waited.unitId,
    order: waited.order,
    origin: waited.origin,
    seq: waited.seq,
    events: [event],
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
