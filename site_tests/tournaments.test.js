// Tests for the website's tournament pages (site/tournaments.js): the
// helpers that decide what a page says, and the rules that keep it safe.
// Run from the repo root with: node --test site_tests
'use strict';

// Dates are worded in the reader's time zone; the tests read in India's.
process.env.TZ = 'Asia/Kolkata';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const site = path.join(__dirname, '..', 'site');
const h = require(path.join(site, 'tournaments.js'));
const source = fs.readFileSync(path.join(site, 'tournaments.js'), 'utf8');

/** [text] with its no-break spaces as plain ones, to compare words. */
const plain = (text) => String(text).replace(/\u00a0/g, ' ');

const teams = [
  { id: 'a', name: 'Lions', logoUrl: null },
  { id: 'b', name: 'Tigers', logoUrl: null },
  { id: 'c', name: 'Kings', logoUrl: null },
];

/** A finished match's card, as a fixture carries it: Tigers 30/2 lost to Lions 31/0. */
function card(id) {
  return {
    id, stage: 'finished', status: 'Lions won by 10 wickets', oversPerInnings: 1,
    teams: [teams[0], teams[1]],
    innings: [
      { battingTeamId: 'b', team: 'Tigers', runs: 30, wickets: 2, overs: '1', score: '30/2' },
      { battingTeamId: 'a', team: 'Lions', runs: 31, wickets: 0, overs: '0.5', score: '31/0' },
    ],
    result: { kind: 'wickets', winnerTeamId: 'a', margin: 10 },
  };
}

function player(id, name, bat, bowl, mvp) {
  return {
    id, name, teamId: 'a', teamName: 'Lions', mvp,
    bat: Object.assign({ innings: 2, runs: 0, fours: 0, sixes: 0, highText: '-' }, bat),
    bowl: Object.assign({ overs: '0', wickets: 0, bestText: '-' }, bowl),
  };
}

/** A league of three with a final: one result, one being played, one to come, the final not set up. */
function view(extra) {
  return Object.assign({
    v: 1, id: 'cup', name: 'Night Cup', format: 'league', oversPerInnings: 1, teamCount: 3,
    city: 'Chennai', ballTypeLabel: 'Tennis ball', venue: 'Marina Ground',
    dates: { first: '2026-12-05T04:30:00.000Z', last: '2026-12-12T04:30:00.000Z' },
    stage: 'underway', finished: 1, total: 4, champion: null, playerOfTheTournament: null,
    teams,
    fixtures: [
      { id: 'f1', label: 'Match 1', teamAId: 'a', teamBId: 'b', scheduledAt: '2026-12-05T04:30:00.000Z', matchId: 'm1', match: card('m1') },
      { id: 'f2', label: 'Match 2', teamAId: 'a', teamBId: 'c', scheduledAt: null, matchId: 'm2', live: true, match: null },
      { id: 'f3', label: 'Match 3', teamAId: 'b', teamBId: 'c', scheduledAt: '2026-12-12T04:30:00.000Z', matchId: null, match: null },
    ],
    tables: [{ name: null, rows: [
      { teamId: 'a', name: 'Lions', played: 1, won: 1, lost: 0, tied: 0, noResults: 0, points: 2, netRunRateText: '+7.20', form: ['won'] },
      { teamId: 'b', name: 'Tigers', played: 1, won: 0, lost: 1, tied: 0, noResults: 0, points: 0, netRunRateText: '-7.20', form: ['lost'] },
    ] }],
    bracket: [{ id: 'final', label: 'Final', round: 'Final', a: { teamId: null, name: '1st in the table' }, b: { teamId: null, name: '2nd in the table' }, winnerTeamId: null }],
    prizes: [{ title: 'Winner', reward: '₹10,000' }],
    entryFee: 2000,
    rules: 'Tennis ball',
    stats: {
      matches: 1,
      players: [
        player('a1', 'Arun', { runs: 31, fours: 4, sixes: 2, highText: '31*' }, {}, 40),
        player('a2', 'Bala', { runs: 4, fours: 1 }, { overs: '1', wickets: 2, bestText: '2/30' }, 55),
        player('b1', 'Charles', { runs: 20, fours: 2, sixes: 1, highText: '20' }, {}, 22),
      ],
      leaders: { batting: ['a1', 'b1', 'a2'], bowling: ['a2'], mvp: ['a2', 'a1', 'b1'], boundaries: ['a1', 'b1', 'a2'] },
    },
    ownerName: 'Aswin',
  }, extra);
}

// ---- a cup in a line -------------------------------------------------------

test('cupDates words a cup\'s dates as the app does', () => {
  assert.equal(plain(h.cupDates({ first: '2026-12-05T04:30:00Z', last: '2026-12-12T04:30:00Z' })), '5–12 Dec');
  assert.equal(plain(h.cupDates({ first: '2026-12-05T04:30:00Z', last: '2026-12-05T10:30:00Z' })), '5 Dec');
  assert.equal(plain(h.cupDates({ first: '2026-11-28T04:30:00Z', last: '2026-12-03T04:30:00Z' })), '28 Nov – 3 Dec');
  assert.equal(plain(h.cupDates(null)), '', 'no game is dated');
  assert.equal(plain(h.cupDates({ first: 'soon', last: 'later' })), '');
});

test('a date never breaks across lines', () => {
  assert.equal(h.shortDate('2026-12-05T04:30:00Z'), '5\u00a0Dec');
});

test('dates are the reader\'s day, not the server\'s', () => {
  // 8 pm UTC on the 5th is already the 6th in India.
  assert.equal(plain(h.shortDate('2026-12-05T20:00:00Z')), '6 Dec');
});

test('cupFacts gives the town, the ball and the dates, whichever are known', () => {
  assert.equal(plain(h.cupFacts(view())), 'Chennai · Tennis ball · 5–12 Dec');
  assert.equal(plain(h.cupFacts(view({ city: null, dates: null }))), 'Tennis ball');
  assert.equal(plain(h.cupFacts({})), '');
});

test('cupShape says how big the cup is and how it is played', () => {
  assert.equal(h.cupShape(view()), '3 teams · 1 over · League');
  assert.equal(h.cupShape(view({ format: 'knockout', teamCount: 16, oversPerInnings: 8 })), '16 teams · 8 overs · Knockout');
  assert.equal(h.cupShape(view({ format: 'swiss' })), '3 teams · 1 over', 'a format this page does not know');
});

test('progress counts finished matches', () => {
  assert.equal(h.progressText(view()), '1 of 4 played');
  assert.equal(h.progressPercent(view()), 25);
  assert.equal(h.progressText(view({ stage: 'upcoming', finished: 0 })), '4 matches to play');
  assert.equal(h.progressText(view({ stage: 'upcoming', finished: 0, total: 1 })), '1 match to play');
  assert.equal(h.progressText(view({ finished: 0, total: 0 })), 'No matches set yet');
  assert.equal(h.progressPercent(view({ finished: 0, total: 0 })), 0);
  assert.equal(h.progressPercent(view({ finished: 9, total: 4 })), 100, 'never past the end of the bar');
});

test('groupCups sorts the list by stage and keeps the API\'s order', () => {
  const groups = h.groupCups([
    { id: '1', stage: 'finished' }, { id: '2', stage: 'underway' }, { id: '3', stage: 'upcoming' },
    { id: '4', stage: 'underway' }, { id: '5', stage: 'paused' },
  ]);
  assert.deepEqual(groups.underway.map((c) => c.id), ['2', '4', '5'], 'an unknown stage reads as being played');
  assert.deepEqual(groups.upcoming.map((c) => c.id), ['3']);
  assert.deepEqual(groups.finished.map((c) => c.id), ['1']);
  assert.deepEqual(h.groupCups(null), { underway: [], upcoming: [], finished: [] });
});

test('stageLabel names each stage', () => {
  assert.equal(h.stageLabel('finished'), 'Finished');
  assert.equal(h.stageLabel('upcoming'), 'Upcoming');
  assert.equal(h.stageLabel('underway'), 'Being played');
});

// ---- fixtures --------------------------------------------------------------

test('fixtureWhen words a time like the app', () => {
  assert.equal(plain(h.fixtureWhen('2026-12-05T04:30:00Z')), 'Sat 5 Dec, 10:00 AM');
  assert.equal(plain(h.fixtureWhen('2026-12-05T06:35:00Z')), 'Sat 5 Dec, 12:05 PM');
  assert.equal(plain(h.fixtureWhen('2026-12-05T18:45:00Z')), 'Sun 6 Dec, 12:15 AM');
  assert.equal(plain(h.fixtureWhen(null)), '');
});

test('a fixture reads as a result, live, to come or no longer needed', () => {
  const [result, live, tocome] = view().fixtures;
  assert.equal(h.fixtureKind(result), 'result');
  assert.equal(h.fixtureKind(live), 'live');
  assert.equal(h.fixtureKind(tocome), 'tocome');
  assert.equal(h.fixtureKind({ unneeded: true, match: null }), 'unneeded');

  assert.equal(plain(h.fixtureStatus(result)), 'Lions won by 10 wickets');
  assert.equal(plain(h.fixtureStatus(live)), 'Live', 'before its match has been read');
  assert.equal(plain(h.fixtureStatus(live, { status: 'Kings need 4 runs from 3 balls' })), 'Kings need 4 runs from 3 balls');
  assert.equal(plain(h.fixtureStatus(tocome)), 'Sat 12 Dec, 10:00 AM');
  assert.equal(plain(h.fixtureStatus({ scheduledAt: null, match: null })), 'Not started');
  assert.equal(plain(h.fixtureStatus({ unneeded: true, match: null })), 'Not needed: the result changed');
});

test('a fixture shows names before it starts and scores once there is a match', () => {
  const v = view();
  const before = h.fixtureSides(v.fixtures[2], v);
  assert.deepEqual(before.map((s) => [s.team.name, s.innings]), [['Tigers', null], ['Kings', null]]);

  const after = h.fixtureSides(v.fixtures[0], v);
  assert.deepEqual(after.map((s) => [s.team.name, s.innings.score, s.winner]), [['Tigers', '30/2', false], ['Lions', '31/0', true]],
    'batting order first, the winner marked');

  const live = Object.assign(card('m2'), { state: 'live', result: null });
  assert.equal(h.fixtureSides(v.fixtures[1], v, live)[1].innings.score, '31/0', 'a live fixture reads its match');
});

test('a side whose team is not on the page is still drawn', () => {
  const sides = h.fixtureSides({ teamAId: 'a', teamBId: 'zz', match: null }, view());
  assert.deepEqual(sides.map((s) => s.team.name), ['Lions', 'To be decided']);
});

test('the Matches tab lists live games, then those to come, then results newest first', () => {
  const second = Object.assign({}, view().fixtures[0], { id: 'f4', label: 'Match 4' });
  const groups = h.fixtureGroups(view({ fixtures: view().fixtures.concat([second, { id: 'so', unneeded: true, match: null }]) }));
  assert.deepEqual(groups.live.map((f) => f.id), ['f2']);
  assert.deepEqual(groups.tocome.map((f) => f.id), ['f3', 'so']);
  assert.deepEqual(groups.results.map((f) => f.id), ['f4', 'f1']);
});

test('only matches being played are read for their score', () => {
  assert.deepEqual(h.liveMatchIds(view()), ['m2']);
  assert.deepEqual(h.liveMatchIds(view({ fixtures: [] })), []);
  assert.deepEqual(h.liveMatchIds({}), []);
});

// ---- tabs, table, bracket ----------------------------------------------------

test('tabs follow what the cup has, as in the app', () => {
  const keys = (v) => h.tabsOfCup(v).map((t) => t.key);
  assert.deepEqual(keys(view()), ['matches', 'bracket', 'table', 'stats', 'prizes']);
  assert.deepEqual(keys(view({ tables: [] })), ['matches', 'bracket', 'stats', 'prizes'], 'a knockout cup has no table');
  assert.deepEqual(keys(view({ bracket: [] })), ['matches', 'table', 'stats', 'prizes'], 'a plain league has no bracket');
  assert.deepEqual(keys(view({ prizes: [], entryFee: null, rules: ' ' })), ['matches', 'bracket', 'table', 'stats']);
  assert.deepEqual(keys(view({ prizes: [], entryFee: 0, rules: null })), ['matches', 'bracket', 'table', 'stats', 'prizes'], 'a free cup says so');
});

test('table columns show ties and no-results only when there are some', () => {
  const rows = view().tables[0].rows;
  assert.deepEqual(h.tableColumns(rows).map((c) => c[0]), ['P', 'W', 'L', 'Pts', 'NRR']);
  const rained = rows.concat([{ tied: 1, noResults: 2 }]);
  assert.deepEqual(h.tableColumns(rained).map((c) => c[0]), ['P', 'W', 'L', 'T', 'NR', 'Pts', 'NRR']);
});

test('formLetters reads a team\'s form and skips what it does not know', () => {
  assert.deepEqual(h.formLetters({ form: ['won', 'lost', 'tied', 'noResult', 'forfeit'] }), ['W', 'L', 'T', 'N']);
  assert.deepEqual(h.formLetters({}), []);
});

test('the bracket is grouped by round, with plural titles', () => {
  const rounds = h.bracketRounds({ bracket: [
    { id: 'r1', round: 'Round of 16' }, { id: 'r2', round: 'Round of 16' },
    { id: 'sf1', round: 'Semi-final' }, { id: 'sf2', round: 'Semi-final' }, { id: 'final', round: 'Final' },
  ] });
  assert.deepEqual(rounds.map((r) => [r.title, r.games.length]), [['Round of 16', 2], ['Semi-finals', 2], ['Final', 1]]);
  assert.deepEqual(h.bracketRounds({}), []);
});

test('a bracket game finds the fixture it became', () => {
  const v = view({ fixtures: view().fixtures.concat([{ id: 'final', matchId: 'm9', match: card('m9') }]) });
  assert.equal(h.fixtureOfGame(v, v.bracket[0]).matchId, 'm9');
  assert.equal(h.fixtureOfGame(view(), view().bracket[0]), null, 'not set up yet');
});

// ---- leaderboards and prizes -------------------------------------------------

test('leaderboards keep the server\'s order and never sort by their own rules', () => {
  const boards = h.leaderboards(view());
  assert.deepEqual(boards.map((b) => b.title), ['Most runs', 'Most wickets', 'Most valuable', 'Most boundaries']);
  const runs = boards[0];
  assert.deepEqual(runs.rows.map((r) => [r.name, r.value]), [['Arun', 31], ['Charles', 20], ['Bala', 4]]);
  assert.equal(runs.rows[0].detail, '2 innings · best 31*');
  assert.equal(runs.rows[0].teamName, 'Lions');
  assert.deepEqual(boards[1].rows.map((r) => [r.name, r.value, r.detail]), [['Bala', 2, '1 ov · best 2/30']]);
  assert.deepEqual(boards[2].rows.map((r) => r.name), ['Bala', 'Arun', 'Charles'], 'the server ranked Bala first');
  assert.equal(boards[3].rows[0].detail, '4 fours · 2 sixes');
  assert.equal(boards[3].rows[2].detail, '1 four · 0 sixes');
});

test('leaderboards show the top few, skip unknown players and empty boards', () => {
  const v = view();
  v.stats.leaders.batting = ['ghost', 'a1', 'b1', 'a2'];
  v.stats.leaders.bowling = [];
  const boards = h.leaderboards(v, 2);
  assert.deepEqual(boards.map((b) => b.key), ['batting', 'mvp', 'boundaries']);
  assert.deepEqual(boards[0].rows.map((r) => r.name), ['Arun', 'Charles']);
  assert.deepEqual(h.leaderboards({}), [], 'no stats yet');
});

test('rupees groups the Indian way, as the app prints money', () => {
  assert.equal(h.rupees(0), '₹0');
  assert.equal(h.rupees(500), '₹500');
  assert.equal(h.rupees(2000), '₹2,000');
  assert.equal(h.rupees(250000), '₹2,50,000');
  assert.equal(h.rupees(12345678), '₹1,23,45,678');
});

// ---- keeping fresh -----------------------------------------------------------

test('a cup is asked for again sooner while a match is in play, never once finished', () => {
  assert.equal(h.cupRefreshMs(view()), 30000);
  assert.equal(h.cupRefreshMs(view({ fixtures: [] })), 120000);
  assert.equal(h.cupRefreshMs(view({ stage: 'finished' })), null);
});

test('a view from a newer format is refused whole', () => {
  assert.equal(h.readable(view()), true);
  assert.equal(h.readable(view({ v: 2 })), false);
  assert.equal(h.readable(view({ v: undefined })), true, 'made before versions');
  assert.equal(h.readable(null), false);
});

test('the page reads the same view format as the app', () => {
  const dart = fs.readFileSync(path.join(__dirname, '..', 'packages', 'match_view', 'lib', 'src', 'tournament.dart'), 'utf8');
  const version = dart.match(/const tournamentViewVersion = (\d+);/)[1];
  assert.match(source, new RegExp('VIEW_VERSION = ' + version + ';'));
});

// ---- safety, checked on the source itself -------------------------------------

test('text from the API is never written as HTML', () => {
  for (const risky of ['innerHTML', 'outerHTML', 'insertAdjacentHTML', 'document.write', 'eval(']) {
    assert.equal(source.includes(risky), false, risky);
  }
});

test('the page talks to no server of its own: every request goes through matches.js', () => {
  assert.deepEqual(source.match(/https?:\/\/[^'"\s)]+/g) || [], []);
  assert.equal(source.includes('fetch('), false);
});

test('who has paid is never read or shown', () => {
  assert.equal(/\bpaid\b/.test(source.replace(/\/\*[\s\S]*?\*\/|\/\/.*/g, '')), false);
});

test('the pages load matches.js before tournaments.js', () => {
  for (const page of ['tournaments.html', 'tournament.html']) {
    const html = fs.readFileSync(path.join(site, page), 'utf8');
    const first = html.indexOf('src="matches.js"');
    assert.ok(first > 0 && first < html.indexOf('src="tournaments.js"'), page);
  }
});

test('every page of the site links to the cups', () => {
  for (const page of ['index.html', 'matches.html', 'match.html', 'tournaments.html', 'tournament.html']) {
    assert.ok(fs.readFileSync(path.join(site, page), 'utf8').includes('href="tournaments.html"'), page);
  }
});
