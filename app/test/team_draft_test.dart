import 'package:bnp_scorer/data/match_record.dart';
import 'package:bnp_scorer/state/team_draft.dart';
import 'package:bnp_scorer/state/team_history.dart';
import 'package:cricket_engine/cricket_engine.dart';
import 'package:flutter_test/flutter_test.dart';

Team _squad(String id, int size, {String? captainId, String? keeperId}) => Team(
      id: id,
      name: 'Team $id',
      players: [for (var i = 1; i <= size; i++) Player(id: '$id$i', name: '$id P$i')],
      captainId: captainId,
      keeperId: keeperId,
    );

MatchRecord _match(String id, Team a, Team b, DateTime when) => MatchRecord(
      setup: MatchSetup(
        id: id,
        teamA: a,
        teamB: b,
        rules: MatchRules(oversPerInnings: 5),
        tossWinnerId: a.id,
        tossDecision: TossDecision.bat,
      ),
      events: const [],
      createdAt: when,
      updatedAt: when,
    );

void main() {
  group('teamHistories', () {
    test('keeps each team\'s latest eleven and opponents, newest first', () {
      final a = _squad('a', 12);
      final b = _squad('b', 11);
      final c = _squad('c', 11);
      final oldA = Team(id: 'a', name: 'Team a', players: a.players.take(11).toList());
      final newA = Team(id: 'a', name: 'Team a', players: a.players.skip(1).toList());
      final histories = teamHistories([
        _match('m1', oldA, b, DateTime(2026, 11, 1)),
        _match('m3', c, newA, DateTime(2026, 11, 20)),
        _match('m2', b, oldA, DateTime(2026, 11, 10)),
      ]);

      final history = histories['a']!;
      expect(history.lastPlayed, DateTime(2026, 11, 20));
      expect(history.lastXi, {for (final p in newA.players) p.id});
      expect(history.opponents.map((t) => t.id), ['c', 'b'], reason: 'b once, though played twice');
      expect(histories['b']!.opponents.map((t) => t.id), ['a']);
      expect(histories['b']!.lastPlayed, DateTime(2026, 11, 10));
    });

    test('is empty with no matches', () {
      expect(teamHistories(const []), isEmpty);
    });
  });

  group('TeamDraft', () {
    test('a team with no past match plays its first eleven', () {
      final draft = TeamDraft()..load(_squad('a', 13));
      expect(draft.players, hasLength(11));
      expect(draft.sittingOut, ['a P12', 'a P13']);
      expect(draft.lastXiIn(null), isNull);
    });

    test("the last match's eleven plays when two or more are still in the squad", () {
      final draft = TeamDraft()..load(_squad('a', 13), lastXi: {'a1', 'a12', 'a13', 'gone'});
      expect(draft.players, ['a P1', 'a P12', 'a P13']);
      expect(draft.sittingOut, hasLength(10));

      final fallback = TeamDraft()..load(_squad('a', 13), lastXi: {'a1', 'gone'});
      expect(fallback.players, hasLength(11), reason: 'one known player is not an eleven');
    });

    test('the saved captain and keeper carry over only when they play', () {
      final team = _squad('a', 13, captainId: 'a2', keeperId: 'a12');
      final draft = TeamDraft()..load(team);
      expect(draft.captain, 'a P2');
      expect(draft.keeper, isNull, reason: 'a P12 sits out');
      final built = draft.build();
      expect(built.captainId, 'a2');
      expect(built.keeperId, isNull);
    });

    test('leaving a player out clears their captaincy, and order follows the squad', () {
      final draft = TeamDraft()..load(_squad('a', 4, captainId: 'a1'));
      final order = draft.squad;
      draft.setPlaying('a P1', false, order);
      expect(draft.captain, isNull);
      expect(draft.sittingOut, ['a P1']);
      draft.setPlaying('a P1', true, order);
      expect(draft.players, ['a P1', 'a P2', 'a P3', 'a P4'], reason: 'back in its squad place');
    });

    test('playOnly keeps exactly the given players', () {
      final draft = TeamDraft()..load(_squad('a', 5));
      draft.playOnly({'a P2', 'a P4'}, draft.squad);
      expect(draft.players, ['a P2', 'a P4']);
      expect(draft.sittingOut, ['a P1', 'a P3', 'a P5']);
    });

    test('a copy changes apart from the original until copied back', () {
      final draft = TeamDraft()..load(_squad('a', 3));
      final copy = draft.copy()..setPlaying('a P1', false, draft.squad);
      expect(draft.players, hasLength(3));
      draft.copyFrom(copy);
      expect(draft.players, hasLength(2));
      expect(draft.savedTeamId, 'a');
    });

    test('a new team gets new ids, and stand-ins fill to eleven without clashing', () {
      final draft = TeamDraft()..startNew('  Fresh ');
      draft
        ..addPlayer('Player 2')
        ..fillTo(playingSize);
      expect(draft.players, hasLength(11));
      expect(draft.players.toSet(), hasLength(11));
      final built = draft.build();
      expect(built.name, 'Fresh');
      expect(draft.savedTeamId, isNull);
      expect(built.players.map((p) => p.id).toSet(), hasLength(11));
    });

    test('a typed name links to the saved team, never the other side\'s', () {
      final saved = [_squad('a', 3)];
      final draft = TeamDraft()..startNew('team A');
      draft.linkByName(saved, 'a');
      expect(draft.savedTeamId, isNull);
      draft.linkByName(saved, null);
      expect(draft.savedTeamId, 'a');
    });

    test('lastXiIn names the squad members who played last time', () {
      final team = _squad('a', 4);
      final draft = TeamDraft()..load(team);
      final history = TeamHistory(lastPlayed: DateTime(2026), lastXi: const {'a1', 'a3'}, opponents: const []);
      expect(draft.lastXiIn(history), {'a P1', 'a P3'});
    });
  });
}
