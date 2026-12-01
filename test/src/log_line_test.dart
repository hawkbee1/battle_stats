import 'package:battle_protocol/battle_protocol.dart';
import 'package:battle_stats/battle_stats.dart';
import 'package:test/test.dart';

const _impact = Impact(
  targetId: 'sol-b',
  targetType: 'soldier',
  damage: 12,
  friendly: false,
  result: ImpactResult.killed,
);

LogRow _row({
  Order? order,
  List<BattleEvent> events = const [],
  List<Fired> fired = const [],
  List<UnseenHit> unseenHits = const [],
}) => LogRow(
  at: const Duration(minutes: 2),
  time: DateTime.utc(2026, 12, 1, 9, 2),
  sectionId: 's-red',
  accountId: 'a-red',
  unitId: 'sol-r',
  unitType: 'soldier',
  order: order,
  origin: order == null ? null : Origin.player,
  seq: order == null ? null : 7,
  events: events,
  fired: fired,
  unseenHits: unseenHits,
);

void main() {
  group('decisions 83 and 143 LogLine', () {
    test("names the row's who and when, its account as its player", () {
      final line = LogLine.fromRow(
        _row(
          order: Move(unitId: 'sol-r', to: Position.metres(12.4, 30, 0)),
          events: const [
            MoveStarted(moverId: 'sol-r', arrivesAt: Duration(seconds: 3725)),
          ],
        ),
      );

      expect(line.at, const Duration(minutes: 2));
      expect(line.time, DateTime.utc(2026, 12, 1, 9, 2));
      expect(line.sectionId, 's-red');
      expect(line.player, 'a-red');
      expect(line.unitId, 'sol-r');
      expect(line.unitType, 'soldier');
      expect(line.action, const LogAction('move', target: '12, 30'));
      expect(line.results, const [LogResult('moving', detail: '1:02:05')]);
      expect(line.origin, 'player');
      expect(line.seq, 7);
    });

    test('gives each order its kind and target', () {
      LogAction? action(Order order) =>
          LogLine.fromRow(_row(order: order)).action;

      expect(
        action(const Fire(unitId: 'sol-r', targetId: 'sol-b')),
        const LogAction('fire', target: 'sol-b'),
      );
      expect(
        action(
          FireAtPosition(unitId: 'sol-r', target: Position.metres(1, 2, 0)),
        ),
        const LogAction('fire_at', target: '1, 2'),
      );
      expect(
        action(const Capture(unitId: 'sol-r', relicId: 'relic-1')),
        const LogAction('capture', target: 'relic-1'),
      );
      expect(
        action(const Push(unitId: 'sol-r', relicId: 'relic-2')),
        const LogAction('push', target: 'relic-2'),
      );
      expect(
        action(const BuyUnit(unitType: 'jeep')),
        const LogAction('buy_unit', target: 'jeep'),
      );
      expect(action(const Reload(unitId: 'sol-r')), const LogAction('reload'));
      expect(LogLine.fromRow(_row()).action, isNull);
    });

    test('gives each event its results', () {
      List<LogResult> results(BattleEvent event) =>
          LogLine.fromRow(_row(events: [event])).results;

      expect(
        results(
          const Attacked(
            attackerId: 'sol-r',
            sectionId: 's-red',
            weapon: 'rifle',
            hit: true,
            impacts: [_impact],
          ),
        ),
        const [
          LogResult('hit', subject: 'rifle'),
          LogResult('hit', subject: 'sol-b', damage: 12, detail: 'killed'),
        ],
      );
      expect(
        results(
          const Attacked(
            attackerId: 'sol-r',
            sectionId: 's-red',
            weapon: 'rifle',
            hit: false,
            impacts: [],
          ),
        ),
        const [LogResult('missed', subject: 'rifle')],
      );
      expect(
        results(MoveStopped(moverId: 'sol-r', at: Position.metres(3, 4, 0))),
        const [LogResult('stopped', detail: '3, 4')],
      );
      expect(results(const OrderRefused(seq: 7, reason: 'no_ap')), const [
        LogResult('refused', detail: 'no_ap'),
      ]);
      expect(
        results(const OrderDelayed(seq: 7, until: Duration(seconds: 61))),
        const [LogResult('waiting', detail: '0:01:01')],
      );
      expect(
        results(
          const AddedToCapture(unitId: 'sol-r', relicId: 'relic-1', potAp: 3),
        ),
        const [LogResult('capturing', subject: 'relic-1')],
      );
      expect(
        results(const RelicCaptured(relicId: 'relic-1', team: 'red')),
        const [LogResult('captured', subject: 'relic-1', detail: 'red')],
      );
      expect(results(const UnitStored(unitId: 'sol-r')), const [
        LogResult('unit_stored'),
      ]);
    });

    test('decision 237 keeps of a shot seen in part only what was seen', () {
      final line = LogLine.fromRow(
        _row(
          fired: const [
            Fired(
              attackerId: 'sol-r',
              sectionId: 's-red',
              weapon: 'rifle',
              shots: 1,
              impacts: [_impact],
            ),
          ],
          unseenHits: const [
            UnseenHit(
              targetId: 'sol-r',
              damage: 4,
              result: ImpactResult.damaged,
            ),
          ],
        ),
      );

      expect(line.results, const [
        LogResult('fired_unknown', subject: 'rifle'),
        LogResult('hit', subject: 'sol-b', damage: 12, detail: 'killed'),
        LogResult(
          'hit_by_unseen',
          subject: 'sol-r',
          damage: 4,
          detail: 'damaged',
        ),
      ]);
    });

    test('UNIT-32 takes a name in place of the account', () {
      final line = LogLine.fromRow(_row()).withPlayer('Camille');

      expect(line.player, 'Camille');
      expect(line.unitId, 'sol-r');
    });

    test('reads back what it writes, as JSON and as lines', () {
      final full = LogLine.fromRow(
        _row(
          order: const Fire(unitId: 'sol-r', targetId: 'sol-b'),
          events: const [
            Attacked(
              attackerId: 'sol-r',
              sectionId: 's-red',
              weapon: 'rifle',
              hit: true,
              impacts: [_impact],
            ),
          ],
        ),
      );
      const bare = LogLine(at: Duration(seconds: 5));

      expect(LogLine.fromJson(full.toJson()), full);
      expect(LogLine.fromJson(bare.toJson()), bare);
      expect(bare.toJson(), {'at': 5000, 'results': <Object?>[]});
      expect(decodeLogLines(encodeLogLines([full, bare])), [full, bare]);
      expect(decodeLogLines('\n'), isEmpty);
    });

    test('refuses JSON it did not write', () {
      expect(() => LogLine.fromJson(null), throwsFormatException);
      expect(() => LogLine.fromJson(const {'at': 1}), throwsFormatException);
      expect(
        () => LogLine.fromJson(const {
          'at': 1,
          'results': <Object?>[],
          'unit': 3,
        }),
        throwsFormatException,
      );
      expect(
        () => LogLine.fromJson(const {
          'at': 1,
          'results': [1],
        }),
        throwsFormatException,
      );
      expect(
        () => LogLine.fromJson(const {
          'at': 1,
          'results': <Object?>[],
          'action': <String, Object?>{},
        }),
        throwsFormatException,
      );
      expect(() => decodeLogLines('{"at":'), throwsFormatException);
    });
  });
}
