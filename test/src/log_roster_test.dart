import 'package:battle_protocol/battle_protocol.dart';
import 'package:battle_stats/battle_stats.dart';
import 'package:test/test.dart';

void main() {
  group('LogRoster', () {
    late LogRoster roster;

    setUp(
      () => roster = LogRoster()
        ..learn(
          const SectionJoined(
            sectionId: 's-red',
            accountId: 'a-red',
            team: 'red',
            units: [JoinedUnit(unitId: 'cmd-r', unitType: 'commander')],
          ),
        )
        ..learn(
          const SectionJoined(
            sectionId: 's-blue',
            accountId: 'a-blue',
            team: 'blue',
            units: [JoinedUnit(unitId: 'sol-b', unitType: 'soldier')],
          ),
        ),
    );

    test('learns each section, its player and its units at the start', () {
      expect(roster.accounts, {'s-red': 'a-red', 's-blue': 'a-blue'});
      expect(roster.accountOf('s-red'), 'a-red');
      expect(roster.sectionOf('cmd-r'), 's-red');
      expect(roster.unitTypeOf('sol-b'), 'soldier');
      expect(roster.sectionOf('unknown'), isNull);
      expect(roster.unitTypeOf('unknown'), isNull);
      expect(roster.accountOf('unknown'), isNull);
    });

    test('adds a purchased unit to its section', () {
      roster.learn(
        const UnitPurchased(
          sectionId: 's-red',
          unitId: 'jeep-r',
          unitType: 'jeep',
          price: 300,
        ),
      );

      expect(roster.sectionOf('jeep-r'), 's-red');
      expect(roster.unitTypeOf('jeep-r'), 'jeep');
    });

    test('moves a unit that defects to its captor, and only that one', () {
      roster.learn(
        const Attacked(
          attackerId: 'cmd-r',
          sectionId: 's-red',
          weapon: 'pistol',
          hit: true,
          impacts: [
            Impact(
              targetId: 'sol-b',
              targetType: 'soldier',
              damage: 5,
              friendly: false,
              result: ImpactResult.defected,
            ),
            Impact(
              targetId: 'cmd-r',
              targetType: 'commander',
              damage: 1,
              friendly: true,
              result: ImpactResult.damaged,
            ),
          ],
        ),
      );

      expect(roster.sectionOf('sol-b'), 's-red');
      expect(roster.sectionOf('cmd-r'), 's-red');
    });

    test('learns nothing from other events', () {
      roster.learn(const RelicLost(relicId: 'relic-1'));

      expect(roster.accounts, hasLength(2));
    });
  });
}
