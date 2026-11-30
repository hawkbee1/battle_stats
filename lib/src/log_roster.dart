import 'package:battle_protocol/battle_protocol.dart';

/// {@template log_roster}
/// Who is who in a battle log, learned event by event in log order: the
/// section and type of each unit and the player of each section. The start
/// entry names every section, its player and its units (`SectionJoined`);
/// a purchase adds a unit to its section, and a defection moves one to its
/// captor's.
///
/// The readers of the log share it: the statistics and the players' battle
/// log (decision 143).
/// {@endtemplate}
final class LogRoster {
  /// {@macro log_roster}
  new();

  final _sectionOf = <String, String>{};
  final _typeOf = <String, String>{};
  final _accountOf = <String, String>{};

  /// The player of each section, by section ID.
  Map<String, String> get accounts => Map.unmodifiable(_accountOf);

  /// The section of [unitId]; null when the log has not named it.
  String? sectionOf(String unitId) => _sectionOf[unitId];

  /// The unit type of [unitId]; null when the log has not named it.
  String? unitTypeOf(String unitId) => _typeOf[unitId];

  /// The player of [sectionId]; null when it has not joined.
  String? accountOf(String sectionId) => _accountOf[sectionId];

  /// Learns who is who from [event].
  void learn(BattleEvent event) {
    switch (event) {
      case SectionJoined(:final sectionId, :final accountId, :final units):
        _accountOf[sectionId] = accountId;
        for (final unit in units) {
          _sectionOf[unit.unitId] = sectionId;
          _typeOf[unit.unitId] = unit.unitType;
        }
      case UnitPurchased(:final sectionId, :final unitId, :final unitType):
        _sectionOf[unitId] = sectionId;
        _typeOf[unitId] = unitType;
      case Attacked(:final sectionId, :final impacts):
        for (final impact in impacts) {
          if (impact.result == ImpactResult.defected) {
            _sectionOf[impact.targetId] = sectionId;
          }
        }
      case _:
        break;
    }
  }
}
