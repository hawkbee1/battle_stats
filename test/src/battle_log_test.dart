import 'package:battle_protocol/battle_protocol.dart';
import 'package:battle_stats/battle_stats.dart';
import 'package:test/test.dart';

final _start = DateTime.utc(2026, 11, 29, 21);

const _red = Sender(accountId: 'a-red', sectionId: 's-red');

const _joined = SectionJoined(
  sectionId: 's-red',
  accountId: 'a-red',
  team: 'red',
  units: [
    JoinedUnit(unitId: 'sol-r', unitType: 'soldier'),
    JoinedUnit(unitId: 'art-r', unitType: 'artillery'),
  ],
);

const _blue = SectionJoined(
  sectionId: 's-blue',
  accountId: 'a-blue',
  team: 'blue',
  units: [JoinedUnit(unitId: 'sol-b', unitType: 'soldier')],
);

LogEntry _startEntry({bool withTime = true}) => LogEntry(
  at: Duration.zero,
  events: [
    const BattleStarted(battleId: 'b-1', mapId: 'valley', seed: 3),
    if (withTime) BattleStartTime(startedAt: _start),
    _joined,
    _blue,
  ],
);

LogEntry _command(
  int seconds,
  Order order,
  List<BattleEvent> events, {
  required int seq,
}) => LogEntry(
  at: Duration(seconds: seconds),
  command: Command(
    sender: _red,
    sentAt: Duration(seconds: seconds),
    order: order,
    origin: Origin.ai,
    seq: seq,
  ),
  events: events,
);

LogEntry _host(int seconds, List<BattleEvent> events) => LogEntry(
  at: Duration(seconds: seconds),
  events: events,
);

Attacked _shot(String attacker, {required String section}) => Attacked(
  attackerId: attacker,
  sectionId: section,
  weapon: 'rifle',
  hit: true,
  impacts: const [
    Impact(
      targetId: 'sol-b',
      targetType: 'soldier',
      damage: 12,
      friendly: false,
      result: ImpactResult.damaged,
    ),
  ],
);

void main() {
  group('decisions 83 and 143 BattleLog', () {
    test('dates every row from the start time, which is not a row of its '
        'own', () {
      final rows = (BattleLog()..add(_startEntry())).rows;

      expect(rows.map((row) => row.events.single), [
        const BattleStarted(battleId: 'b-1', mapId: 'valley', seed: 3),
        _joined,
        _blue,
      ]);
      expect(rows.map((row) => row.time), everyElement(_start));
      expect(rows.first.sectionId, isNull);
      expect(rows[1].sectionId, 's-red');
      expect(rows[1].accountId, 'a-red');
      expect(rows[1].unitId, isNull);
    });

    test('has no date and time in a log with no start time', () {
      final rows = (BattleLog()..add(_startEntry(withTime: false))).rows;

      expect(rows.map((row) => row.time), everyElement(isNull));
    });

    test('gives an accepted command one row with every event it caused', () {
      final move = Move(unitId: 'sol-r', to: Position.metres(10, 20, 0));
      const started = MoveStarted(
        moverId: 'sol-r',
        arrivesAt: Duration(seconds: 40),
      );
      final log = BattleLog()
        ..addAll([
          _startEntry(),
          _command(30, move, const [started], seq: 1),
        ]);

      expect(
        log.rows.last,
        LogRow(
          at: const Duration(seconds: 30),
          time: _start.add(const Duration(seconds: 30)),
          sectionId: 's-red',
          accountId: 'a-red',
          unitId: 'sol-r',
          unitType: 'soldier',
          order: move,
          origin: Origin.ai,
          seq: 1,
          events: const [started],
        ),
      );
    });

    test("gives a section's own order no unit", () {
      const buy = BuyUnit(unitType: 'jeep');
      const bought = UnitPurchased(
        sectionId: 's-red',
        unitId: 'jeep-r',
        unitType: 'jeep',
        price: 300,
      );
      final log = BattleLog()
        ..addAll([
          _startEntry(),
          _command(5, buy, const [bought], seq: 1),
          _host(9, const [
            AddedToCapture(unitId: 'jeep-r', relicId: 'relic-1', potAp: 10),
          ]),
        ]);

      expect(log.rows[log.rows.length - 2].unitId, isNull);
      expect(log.rows[log.rows.length - 2].order, buy);
      expect(log.rows.last.unitType, 'jeep');
      expect(log.rows.last.sectionId, 's-red');
    });

    test('Q-CBT-41 gives a shot that waited for its weapon a row of its own, '
        'with its order, and leaves out the checks of its wait', () {
      const fire = Fire(unitId: 'art-r', targetId: 'sol-b');
      final shot = _shot('art-r', section: 's-red');
      final log = BattleLog()
        ..addAll([
          _startEntry(),
          _command(10, fire, const [
            OrderDelayed(seq: 4, until: Duration(seconds: 20)),
          ], seq: 4),
          _host(20, const [OrderDelayed(seq: 4, until: Duration(seconds: 25))]),
          _host(25, [shot]),
        ]);
      final [ordered, fired] = log.rows.sublist(log.rows.length - 2);

      expect(ordered.order, fire);
      expect(ordered.events, const [
        OrderDelayed(seq: 4, until: Duration(seconds: 20)),
      ]);
      expect(fired.at, const Duration(seconds: 25));
      expect(fired.order, fire);
      expect(fired.seq, 4);
      expect(fired.origin, Origin.ai);
      expect(fired.unitId, 'art-r');
      expect(fired.events, [shot]);
    });

    test(
      'gives an order that waited for its weapon a row when it is refused',
      () {
        const fire = Fire(unitId: 'art-r', targetId: 'sol-b');
        const refused = OrderRefused(seq: 4, reason: 'out_of_range');
        final log = BattleLog()
          ..addAll([
            _startEntry(),
            _command(10, fire, const [
              OrderDelayed(seq: 4, until: Duration(seconds: 20)),
            ], seq: 4),
            _host(20, const [refused]),
            // Carried out or refused, the order waits no more.
            _host(30, [_shot('art-r', section: 's-red')]),
          ]);
        final [refusedRow, laterShot] = log.rows.sublist(log.rows.length - 2);

        expect(refusedRow.order, fire);
        expect(refusedRow.events, const [refused]);
        expect(laterShot.order, isNull);
      },
    );

    test('gives what happened on its own a row with no order', () {
      const unknown = OrderRefused(seq: 9, reason: 'no_ap');
      const captured = RelicCaptured(relicId: 'relic-1', team: 'red');
      final log = BattleLog()
        ..addAll([
          _startEntry(),
          _host(12, const [
            unknown,
            OrderDelayed(seq: 9, until: Duration(seconds: 20)),
            captured,
            MoneyTransferred(
              fromSectionId: 's-blue',
              toSectionId: 's-red',
              received: 90,
              fee: 10,
            ),
          ]),
        ]);
      final [refused, capture, money] = log.rows.sublist(log.rows.length - 3);

      expect(refused.events, const [unknown]);
      expect(refused.order, isNull);
      expect(capture.events, const [captured]);
      expect(capture.sectionId, isNull);
      expect(money.sectionId, 's-blue');
      expect(money.accountId, 'a-blue');
    });

    test(
      "gives another unit's shot at the time of a wait a row of its own",
      () {
        const fire = Fire(unitId: 'art-r', targetId: 'sol-b');
        final other = _shot('sol-r', section: 's-red');
        final log = BattleLog()
          ..addAll([
            _startEntry(),
            _command(10, fire, const [
              OrderDelayed(seq: 4, until: Duration(seconds: 20)),
            ], seq: 4),
            _host(20, [other]),
          ]);

        expect(log.rows.last.order, isNull);
        expect(log.rows.last.unitId, 'sol-r');
      },
    );

    test("names a defected unit's rows by its captor's section", () {
      final log = BattleLog()
        ..addAll([
          _startEntry(),
          _host(5, const [
            Attacked(
              attackerId: 'sol-r',
              sectionId: 's-red',
              weapon: 'rifle',
              hit: true,
              impacts: [
                Impact(
                  targetId: 'sol-b',
                  targetType: 'soldier',
                  damage: 0,
                  friendly: false,
                  result: ImpactResult.defected,
                ),
              ],
            ),
          ]),
          _host(8, [
            MoveStopped(moverId: 'sol-b', at: Position.metres(1, 1, 0)),
          ]),
        ]);

      expect(log.rows.last.sectionId, 's-red');
      expect(log.rows.last.unitType, 'soldier');
    });
  });
}
