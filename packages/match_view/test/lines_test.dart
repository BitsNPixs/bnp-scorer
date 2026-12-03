import 'dart:convert';

import 'package:cricket_engine/cricket_engine.dart';
import 'package:match_view/match_view.dart';
import 'package:test/test.dart';

import 'view_test.dart' show Play;

/// Lions 14/1, then Tigers get them in three balls: Dev 6, 6, 4.
Play finished() => Play()
  ..firstInnings()
  ..startChase()
  ..runs(6)
  ..runs(6)
  ..runs(4);

List<Json> players(Json lines) => (lines['players']! as List<Object?>).cast<Json>();
Json player(Json lines, String id) => players(lines).firstWhere((p) => p['id'] == id);

void main() {
  group('the lines of a match', () {
    test('there are none until it is finished, nor for a match called off before a ball', () {
      final play = Play()..firstInnings();
      expect(matchLines(play.state), isNull);
      play.startChase();
      expect(matchLines(play.state), isNull);
      expect(matchLines(finished().state), isNotNull);
    });

    test('say who played whom, how long, and who won', () {
      final lines = matchLines(finished().state)!;
      expect(lines['v'], matchLinesVersion);
      expect(lines['id'], 'm1');
      expect(lines['teams'], [
        {'id': 'a', 'name': 'Lions', 'logoUrl': null},
        {'id': 'b', 'name': 'Tigers', 'logoUrl': 'https://photos.example/tigers.jpg'},
      ]);
      expect(lines['venue'], 'Marina Ground');
      expect([lines['oversPerInnings'], lines['ballsPerOver']], [1, 6]);
      expect(lines['result'], {'kind': 'wickets', 'winnerTeamId': 'b'});
      expect(players(lines).map((p) => p['id']), ['a1', 'a2', 'a3', 'b1', 'b2', 'b3']);
    });

    test('give each player what they did, and leave out what they did not', () {
      final lines = matchLines(finished().state)!;
      expect(player(lines, 'a2'), {
        'id': 'a2',
        'name': 'Bilal',
        'teamId': 'a',
        'bat': {'runs': 0, 'balls': 1, 'fours': 0, 'sixes': 0, 'out': true},
      });
      final dev = player(lines, 'b1');
      expect(dev['bat'], {'runs': 16, 'balls': 3, 'fours': 1, 'sixes': 2, 'out': false});
      expect(dev['bowl'], {'balls': 6, 'runs': 14, 'wickets': 1, 'maidens': 0, 'dots': 2, 'wides': 1, 'noBalls': 0});
      expect(dev['potm'], isTrue);
      expect(dev['mvp'], greaterThan(0));
      expect(player(lines, 'b2')['catches'], 1);
      expect(player(lines, 'b3'), {'id': 'b3', 'name': 'Farid', 'teamId': 'b'});
    });

    test('survive storage: read back, they add up to the same career', () {
      final state = finished().state;
      final stored = jsonDecode(jsonEncode(matchLines(state))) as Json;
      final read = parseMatchLines(stored);
      expect(matchLinesJson(read), matchLines(state));
      final book = computeStats([state]);
      final team = statsOfLines([read]).teams;
      expect(
        [for (final t in team) (t.teamId, t.runsFor, t.runsAgainst, t.oversFaced, t.oversBowled, t.form.join())],
        [for (final t in book.teams) (t.teamId, t.runsFor, t.runsAgainst, t.oversFaced, t.oversBowled, t.form.join())],
      );
      for (final want in book.players) {
        final got = careerOf(want.playerId, [read])!;
        expect(
          [got.name, got.teamName, got.matches, got.batting.runs, got.batting.notOuts, got.bowling.wickets,
            got.bowling.legalBalls, got.fielding.catches, got.mvpPoints, got.playerOfMatchAwards],
          [want.name, want.teamName, want.matches, want.batting.runs, want.batting.notOuts, want.bowling.wickets,
            want.bowling.legalBalls, want.fielding.catches, want.mvpPoints, want.playerOfMatchAwards],
          reason: want.playerId,
        );
      }
    });

    test('a hat-trick and a role are kept; ones a newer app invented are passed over', () {
      final lines = MatchLines(
        matchId: 'm',
        teams: const [(id: 'a', name: 'Lions', logoUrl: null), (id: 'b', name: 'Tigers', logoUrl: null)],
        oversPerInnings: 10,
        ballsPerOver: 6,
        resultKind: ResultKind.runs,
        winnerTeamId: 'a',
        players: const [
          PlayerLine(
            playerId: 'a1',
            name: 'Asha',
            teamId: 'a',
            role: PlayerRole.allRounder,
            hatTricks: [HatTrickLine(kind: HatTrickKind.wickets, inningsNumber: 2, overNumber: 7)],
          ),
        ],
      );
      final json = matchLinesJson(lines);
      expect(players(json).single['hatTricks'], [
        {'kind': 'wickets', 'innings': 2, 'over': 7},
      ]);
      final read = parseMatchLines(json).players.single;
      expect(read.role, PlayerRole.allRounder);
      expect((read.hatTricks.single.kind, read.hatTricks.single.inningsNumber, read.hatTricks.single.overNumber),
          (HatTrickKind.wickets, 2, 7));

      final newer = jsonDecode(jsonEncode(json)) as Json;
      players(newer).single
        ..['role'] = 'finisher'
        ..['hatTricks'] = [
          {'kind': 'fours', 'innings': 1, 'over': 1},
        ];
      final passed = parseMatchLines(newer).players.single;
      expect(passed.role, isNull);
      expect(passed.hatTricks, isEmpty);
    });

    test('each innings is stored with the balls its run rate counts', () {
      final state = finished().state;
      final innings = (matchLines(state)!['innings']! as List<Object?>).cast<Json>();
      for (final i in innings) {
        expect(i.keys, unorderedEquals(['battingTeamId', 'bowlingTeamId', 'runs', 'wickets', 'balls', 'rateBalls']));
      }
      expect(innings.map((i) => i['runs']), [for (final i in state.innings) i.runs]);
    });

    test('lines stored before innings were kept still read, with none', () {
      final json = matchLines(finished().state)!..remove('innings');
      final read = parseMatchLines(json);
      expect(read.innings, isEmpty);
      expect(read.players, isNotEmpty);
    });

    test('lines from a newer format, or missing what a career needs, are refused', () {
      final json = matchLines(finished().state)!;
      expect(() => parseMatchLines({...json, 'v': matchLinesVersion + 1}), throwsFormatException);
      expect(() => parseMatchLines({...json}..remove('players')), throwsA(isA<TypeError>()));
    });
  });
}
