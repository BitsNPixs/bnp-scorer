/* BNP Scorer on the web: the tournaments list (tournaments.html) and one
   tournament (tournament.html?id=…), read from the public API. The server
   works out every table, bracket and leaderboard with the app's own engine
   (tournamentView in packages/match_view); this file only lays it out, with
   the pieces of the match pages (matches.js, loaded first).

   Text from the API is always set with textContent, never as HTML. The
   helpers at the top touch no page and are tested with Node (site_tests/). */
(function (root) {
  'use strict';

  var inNode = typeof module !== 'undefined' && module.exports;
  var M = inNode ? null : root.BnpMatches;
  var h = inNode ? require('./matches.js') : M.helpers;

  var MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  var DAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  /* The newest view format this page reads (tournamentViewVersion). */
  var VIEW_VERSION = 1;

  /* How many players each leaderboard shows. */
  var LEADERS = 5;

  // ---- helpers (no page needed) -----------------------------------------

  function list(value) {
    return Array.isArray(value) ? value : [];
  }

  /** "1 match", "3 matches": a count with the right word. */
  function some(count, one, many) {
    return count + ' ' + (count === 1 ? one : many);
  }

  /** "5 Dec", in the reader's time zone, kept on one line; '' for what is
      not a date. */
  function shortDate(iso) {
    var d = new Date(iso);
    return isNaN(d) ? '' : d.getDate() + '\u00a0' + MONTHS[d.getMonth()];
  }

  /** "10–18 Dec", "28 Nov – 3 Dec", or one day, as the app words a cup's dates. */
  function cupDates(dates) {
    if (!dates) return '';
    var first = new Date(dates.first);
    var last = new Date(dates.last);
    if (isNaN(first) || isNaN(last)) return '';
    if (first.getFullYear() === last.getFullYear() && first.getMonth() === last.getMonth()) {
      return first.getDate() === last.getDate() ? shortDate(first) : first.getDate() + '–' + shortDate(last);
    }
    return shortDate(first) + ' – ' + shortDate(last);
  }

  /** "Marthandam · Tennis ball · 10–18 Dec"; '' when the organiser gave none of it. */
  function cupFacts(cup) {
    return [cup.city, cup.ballTypeLabel, cupDates(cup.dates)].filter(Boolean).join(' · ');
  }

  /** "4 teams · 6 overs · League". */
  function cupShape(cup) {
    var format = cup.format === 'knockout' ? 'Knockout' : cup.format === 'league' ? 'League' : null;
    return [h.plural(cup.teamCount, 'team'), h.plural(cup.oversPerInnings, 'over'), format].filter(Boolean).join(' · ');
  }

  /** "4 of 7 played", or that nothing has started. */
  function progressText(cup) {
    if (!cup.total) return 'No matches set yet';
    if (!cup.finished && cup.stage === 'upcoming') return some(cup.total, 'match', 'matches') + ' to play';
    return cup.finished + ' of ' + cup.total + ' played';
  }

  /** How much of the cup is played, 0 to 100. */
  function progressPercent(cup) {
    return cup.total > 0 ? Math.max(0, Math.min(100, Math.round(100 * cup.finished / cup.total))) : 0;
  }

  /** The word on a cup's pill. An unknown stage reads as under way. */
  function stageLabel(stage) {
    return stage === 'finished' ? 'Finished' : stage === 'upcoming' ? 'Upcoming' : 'Being played';
  }

  /** The list in three groups, each in the order the API gave. */
  function groupCups(cups) {
    var groups = { underway: [], upcoming: [], finished: [] };
    list(cups).forEach(function (cup) {
      (groups[cup.stage] || groups.underway).push(cup);
    });
    return groups;
  }

  /** "Sat 5 Dec, 9:00 AM", in the reader's time zone. */
  function fixtureWhen(iso) {
    var d = new Date(iso);
    if (!iso || isNaN(d)) return '';
    var hour = d.getHours() % 12 === 0 ? 12 : d.getHours() % 12;
    var minute = String(d.getMinutes()).padStart(2, '0');
    return DAYS[d.getDay()] + ' ' + shortDate(d) + ', ' + hour + ':' + minute + ' ' + (d.getHours() < 12 ? 'AM' : 'PM');
  }

  /** Where a fixture stands: "result", "live", "unneeded" or "tocome". */
  function fixtureKind(fixture) {
    if (fixture.unneeded) return 'unneeded';
    if (fixture.match) return 'result';
    return fixture.live ? 'live' : 'tocome';
  }

  /** The line under a fixture, in the app's words. [live] is the match being
      played, once the page has read it. */
  function fixtureStatus(fixture, live) {
    switch (fixtureKind(fixture)) {
      case 'unneeded': return 'Not needed: the result changed';
      case 'result': return fixture.match.status;
      case 'live': return (live && live.status) || 'Live';
      default: return fixtureWhen(fixture.scheduledAt) || 'Not started';
    }
  }

  /** A fixture's two sides for its rows: with scores once there is a match
      to read them from ([live] for one being played), names alone before. */
  function fixtureSides(fixture, view, live) {
    var match = fixture.match || live;
    if (match && list(match.teams).length === 2) return h.sides(match);
    var teams = {};
    list(view.teams).forEach(function (team) { teams[team.id] = team; });
    return [fixture.teamAId, fixture.teamBId].map(function (id) {
      return { team: teams[id] || { id: id, name: 'To be decided', logoUrl: null }, innings: null, winner: false, batting: false };
    });
  }

  /** The Matches tab in three lists: being played, to come in fixture
      order, and results with the latest first. */
  function fixtureGroups(view) {
    var groups = { live: [], tocome: [], results: [] };
    list(view.fixtures).forEach(function (fixture) {
      var kind = fixtureKind(fixture);
      (kind === 'live' ? groups.live : kind === 'result' ? groups.results : groups.tocome).push(fixture);
    });
    groups.results.reverse();
    return groups;
  }

  /** The matches being played, whose scores come from their own pages. */
  function liveMatchIds(view) {
    return list(view.fixtures).filter(function (f) { return fixtureKind(f) === 'live' && f.matchId; })
      .map(function (f) { return f.matchId; });
  }

  /** Whether the Prizes tab has anything to show. */
  function hasPrizes(view) {
    return list(view.prizes).length > 0 || typeof view.entryFee === 'number' || Boolean(String(view.rules || '').trim());
  }

  /** The tabs of a tournament page. A knockout cup has no table and a plain
      league no bracket, as in the app. */
  function tabsOfCup(view) {
    var tabs = [{ key: 'matches', label: 'Matches' }];
    if (list(view.bracket).length) tabs.push({ key: 'bracket', label: 'Bracket' });
    if (list(view.tables).length) tabs.push({ key: 'table', label: 'Table' });
    tabs.push({ key: 'stats', label: 'Stats' });
    if (hasPrizes(view)) tabs.push({ key: 'prizes', label: 'Prizes' });
    return tabs;
  }

  /** The bracket by round, first round first: "Semi-finals", "Final". */
  function bracketRounds(view) {
    var rounds = [];
    list(view.bracket).forEach(function (game) {
      var last = rounds[rounds.length - 1];
      if (!last || last.round !== game.round) rounds.push(last = { round: game.round, games: [] });
      last.games.push(game);
    });
    rounds.forEach(function (r) {
      r.title = r.games.length === 1 || String(r.round).indexOf('Round of') === 0 ? r.round : r.round + 's';
    });
    return rounds;
  }

  /** The fixture a bracket game became, or null until it is set up. */
  function fixtureOfGame(view, game) {
    var found = list(view.fixtures).filter(function (f) { return f.id === game.id; });
    return found.length ? found[0] : null;
  }

  /** "W L W", newest last, for a team's form; results this page does not
      know are left out. */
  function formLetters(row) {
    var letters = { won: 'W', lost: 'L', tied: 'T', noResult: 'N' };
    return list(row.form).map(function (o) { return letters[o]; }).filter(Boolean);
  }

  /** A table's columns: ties and no-results only when some team has one. */
  function tableColumns(rows) {
    function any(key) { return list(rows).some(function (r) { return r[key] > 0; }); }
    var columns = [['P', 'played'], ['W', 'won'], ['L', 'lost']];
    if (any('tied')) columns.push(['T', 'tied']);
    if (any('noResults')) columns.push(['NR', 'noResults']);
    columns.push(['Pts', 'points'], ['NRR', 'netRunRateText']);
    return columns;
  }

  var BOARDS = [
    { key: 'batting', title: 'Most runs',
      value: function (p) { return p.bat.runs; },
      detail: function (p) { return p.bat.innings + ' innings · best ' + p.bat.highText; } },
    { key: 'bowling', title: 'Most wickets',
      value: function (p) { return p.bowl.wickets; },
      detail: function (p) { return p.bowl.overs + ' ov · best ' + p.bowl.bestText; } },
    { key: 'mvp', title: 'Most valuable',
      value: function (p) { return p.mvp; },
      detail: function (p) { return p.bat.runs + ' runs · ' + h.plural(p.bowl.wickets, 'wicket'); } },
    { key: 'boundaries', title: 'Most boundaries',
      value: function (p) { return p.bat.fours + p.bat.sixes; },
      detail: function (p) { return h.plural(p.bat.fours, 'four') + ' · ' + some(p.bat.sixes, 'six', 'sixes'); } },
  ];

  /** The leaderboards, each in the order the server ranked it, the top
      [limit] players: `[{key, title, rows: [{name, teamName, value, detail}]}]`.
      A board nobody is on yet is left out. */
  function leaderboards(view, limit) {
    var stats = view.stats || {};
    var players = {};
    list(stats.players).forEach(function (p) { players[p.id] = p; });
    var orders = stats.leaders || {};
    return BOARDS.map(function (board) {
      var rows = list(orders[board.key]).map(function (id) { return players[id]; })
        .filter(function (p) { return p && p.bat && p.bowl; })
        .slice(0, limit || LEADERS)
        .map(function (p) {
          return { id: p.id, name: p.name, teamName: p.teamName || '', value: board.value(p), detail: board.detail(p) };
        });
      return { key: board.key, title: board.title, rows: rows };
    }).filter(function (board) { return board.rows.length; });
  }

  /** "₹2,50,000", grouped the Indian way as the app prints money. */
  function rupees(amount) {
    var digits = String(Math.abs(Math.trunc(amount)));
    var split = digits.length > 3 ? digits.length - 3 : 0;
    var groups = [digits.slice(split)];
    for (var end = split; end > 0; end -= 2) groups.unshift(digits.slice(end < 2 ? 0 : end - 2, end));
    return (amount < 0 ? '-' : '') + '₹' + groups.join(',');
  }

  /** How long before asking for the cup again, or null to stop: a finished
      cup rests; one with a match in play is asked sooner, for its end. */
  function cupRefreshMs(view) {
    if (view.stage === 'finished') return null;
    return liveMatchIds(view).length ? 30000 : 120000;
  }

  /** Whether this page can read [view]; one from a newer format is refused
      whole, as the app does, never half shown. */
  function readable(view) {
    return Boolean(view) && !(typeof view.v === 'number' && view.v > VIEW_VERSION);
  }

  var helpers = {
    shortDate: shortDate, cupDates: cupDates, cupFacts: cupFacts, cupShape: cupShape,
    progressText: progressText, progressPercent: progressPercent, stageLabel: stageLabel,
    groupCups: groupCups, fixtureWhen: fixtureWhen, fixtureKind: fixtureKind, fixtureStatus: fixtureStatus,
    fixtureSides: fixtureSides, fixtureGroups: fixtureGroups, liveMatchIds: liveMatchIds,
    hasPrizes: hasPrizes, tabsOfCup: tabsOfCup, bracketRounds: bracketRounds, fixtureOfGame: fixtureOfGame,
    formLetters: formLetters, tableColumns: tableColumns, leaderboards: leaderboards, rupees: rupees,
    cupRefreshMs: cupRefreshMs, readable: readable,
  };
  if (inNode) {
    module.exports = helpers;
    return;
  }

  // ---- page building ----------------------------------------------------

  var doc = root.document;
  var el = M.ui.el;
  var link = M.ui.link;

  function cupLogo(cup) {
    var logo = h.trustedLogo(cup.logoUrl);
    if (!logo) return el('span', 'cup-logo', h.initials(cup.name));
    var img = el('img', 'cup-logo');
    img.src = logo;
    img.alt = '';
    img.width = 48;
    img.height = 48;
    return img;
  }

  function stagePill(stage) {
    var kind = stage === 'finished' ? 'finished' : stage === 'upcoming' ? 'stopped' : 'live';
    return el('span', 'pill ' + kind, stageLabel(stage));
  }

  function progressBar(cup) {
    var bar = el('span', 'bar', null, el('span'));
    bar.firstChild.style.width = progressPercent(cup) + '%';
    bar.setAttribute('aria-hidden', 'true');
    return el('div', 'progress', null, bar, el('span', 'muted', progressText(cup)));
  }

  function cupNotice(page, title, text) {
    M.ui.notice(page, title, text, 'tournaments.html', 'See all tournaments');
  }

  // ---- the list -----------------------------------------------------------

  function cupCard(cup) {
    var card = link('tournament.html?id=' + encodeURIComponent(cup.id), null, 'card cup');
    var facts = cupFacts(cup);
    card.appendChild(el('div', 'cup-head', null, cupLogo(cup),
      el('div', 'cup-name', null, el('strong', null, cup.name), facts ? el('span', 'muted', facts) : null)));
    card.appendChild(el('p', 'cup-shape', cupShape(cup)));
    if (cup.champion) {
      card.appendChild(el('p', 'champion', null, el('span', 'label', 'Champions'), el('strong', null, cup.champion.name)));
    } else {
      card.appendChild(progressBar(cup));
    }
    if (cup.ownerName) card.appendChild(el('p', 'by', 'Organised by ' + cup.ownerName));
    return card;
  }

  function initList() {
    var page = doc.getElementById('page');
    M.ui.keepFresh(function () {
      return M.ui.fetchJson('/v1/tournaments?limit=50').then(function (body) {
        var groups = groupCups(body ? body.tournaments : []);
        var out = [];
        [['underway', 'Being played'], ['upcoming', 'Coming up'], ['finished', 'Finished']].forEach(function (group) {
          var cups = groups[group[0]];
          if (!cups.length) return;
          var grid = el('div', 'cards');
          cups.forEach(function (cup) { grid.appendChild(cupCard(cup)); });
          out.push(el('section', 'group', null, el('h2', null, group[1]), grid));
        });
        if (!out.length) {
          out.push(el('section', 'notice', null, el('h1', null, 'No tournaments yet'),
            el('p', null, 'When a signed-in organiser sets up a tournament in BNP Scorer, it shows here with its fixtures, table and results.')));
        }
        page.replaceChildren.apply(page, out);
        return groups.underway.length ? 60000 : 300000;
      }, function (error) {
        if (!page.querySelector('.card')) {
          page.replaceChildren(el('section', 'notice', null, el('h1', null, 'Could not load tournaments'),
            el('p', null, 'Check your connection. This page tries again by itself.')));
        }
        throw error;
      });
    });
  }

  // ---- one tournament -----------------------------------------------------

  function heroOf(view) {
    var hero = el('section', 'hero-card cup-hero');
    hero.appendChild(el('div', 'meta', null, stagePill(view.stage), el('span', 'where', view.venue || '')));
    var facts = cupFacts(view);
    hero.appendChild(el('div', 'cup-head', null, cupLogo(view),
      el('div', 'cup-name', null, el('h1', null, view.name), facts ? el('span', null, facts) : null)));
    hero.appendChild(el('p', 'cup-shape', cupShape(view)));
    if (view.champion) {
      hero.appendChild(el('p', 'potm champion', null, el('span', 'label', 'Champions'), el('strong', null, view.champion.name)));
    } else {
      hero.appendChild(progressBar(view));
    }
    if (view.playerOfTheTournament) {
      var best = view.playerOfTheTournament;
      hero.appendChild(el('p', 'potm', null, el('span', 'label', 'Player of the tournament'),
        el('strong', null, best.name), best.teamName ? el('span', 'muted', best.teamName) : null));
    }
    return hero;
  }

  function fixtureCard(fixture, view, live) {
    var kind = fixtureKind(fixture);
    var opens = fixture.matchId && (kind === 'live' || kind === 'result');
    var card = opens ? link('match.html?id=' + encodeURIComponent(fixture.matchId), null, 'fixture') : el('div', 'fixture');
    var when = kind === 'tocome' ? '' : fixtureWhen(fixture.scheduledAt);
    var where = [fixture.venue, when].filter(Boolean).join(' · ');
    card.appendChild(el('div', 'meta', null, el('span', 'label', fixture.label),
      kind === 'live' ? M.ui.pill('live') : null, el('span', 'where', where)));
    fixtureSides(fixture, view, live).forEach(function (side) {
      var row = el('div', 'side' + (side.winner || side.batting || kind === 'tocome' ? ' strong' : ''));
      row.appendChild(M.ui.badge(side.team));
      row.appendChild(el('span', 'name', side.team.name));
      if (side.innings) {
        row.appendChild(el('span', 'score', side.innings.score));
        row.appendChild(el('span', 'overs', '(' + side.innings.overs + ')'));
      }
      card.appendChild(row);
    });
    card.appendChild(el('p', 'status' + (kind === 'tocome' || kind === 'unneeded' ? ' quiet' : ''), fixtureStatus(fixture, live)));
    return card;
  }

  function matchesPanel(view, lives) {
    var panel = el('div', 'fixtures');
    var groups = fixtureGroups(view);
    [['live', 'Being played'], ['tocome', 'To come'], ['results', 'Results']].forEach(function (group) {
      var fixtures = groups[group[0]];
      if (!fixtures.length) return;
      panel.appendChild(el('h3', null, group[1]));
      var grid = el('div', 'cards');
      fixtures.forEach(function (f) { grid.appendChild(fixtureCard(f, view, lives[f.matchId])); });
      panel.appendChild(grid);
    });
    if (!panel.childNodes.length) panel.appendChild(el('p', 'muted', 'No matches set yet.'));
    return panel;
  }

  function tablePanel(view) {
    var panel = el('div', 'panel');
    view.tables.forEach(function (table) {
      var columns = tableColumns(table.rows);
      var t = el('table', 'sheet points');
      if (table.name) t.appendChild(el('caption', null, table.name));
      var head = el('tr');
      var team = el('th', 'first', 'Team');
      team.scope = 'col';
      head.appendChild(team);
      columns.forEach(function (c) {
        var th = el('th', null, c[0]);
        th.scope = 'col';
        head.appendChild(th);
      });
      t.appendChild(el('thead', null, null, head));
      var body = el('tbody');
      list(table.rows).forEach(function (row) {
        var form = el('span', 'form');
        formLetters(row).forEach(function (letter) { form.appendChild(el('span', 'f-' + letter, letter)); });
        var first = el('th', 'first', null, el('span', 'who', row.name), form.childNodes.length ? form : null);
        first.scope = 'row';
        var tr = el('tr', null, null, first);
        columns.forEach(function (c) { tr.appendChild(el('td', c[1] === 'points' ? 'pts' : null, row[c[1]])); });
        body.appendChild(tr);
      });
      t.appendChild(body);
      panel.appendChild(t);
    });
    panel.appendChild(el('p', 'muted small', 'Two points for a win, one for a tie or no result. NRR is net run rate.'));
    return panel;
  }

  function bracketPanel(view) {
    var panel = el('div', 'bracket');
    bracketRounds(view).forEach(function (round) {
      var column = el('section', 'round', null, el('h3', null, round.title));
      round.games.forEach(function (game) {
        var fixture = fixtureOfGame(view, game);
        var opens = fixture && fixture.matchId && fixtureKind(fixture) !== 'tocome' && fixtureKind(fixture) !== 'unneeded';
        var box = opens ? link('match.html?id=' + encodeURIComponent(fixture.matchId), null, 'game') : el('div', 'game');
        box.appendChild(el('span', 'label', game.label));
        [game.a, game.b].forEach(function (side) {
          var won = side.teamId && side.teamId === game.winnerTeamId;
          var row = el('div', 'slot' + (won ? ' won' : '') + (side.teamId ? '' : ' open'), null, el('span', 'name', side.name));
          if (side.bye) row.appendChild(el('span', 'muted', 'bye'));
          if (won) row.appendChild(el('span', 'tick', 'Won'));
          box.appendChild(row);
        });
        if (fixture && fixtureKind(fixture) === 'result') box.appendChild(el('p', 'muted small', fixture.match.status));
        if (fixture && fixtureKind(fixture) === 'live') box.appendChild(el('p', 'status', 'Being played'));
        column.appendChild(box);
      });
      panel.appendChild(column);
    });
    return panel;
  }

  function statsPanel(view) {
    var boards = leaderboards(view);
    if (!boards.length) {
      return el('div', 'panel', null, el('p', 'muted pad', 'Stats appear here once a match has finished.'));
    }
    var grid = el('div', 'boards');
    boards.forEach(function (board) {
      var box = el('section', 'panel board', null, el('h3', null, board.title));
      var rows = el('ol');
      board.rows.forEach(function (row, i) {
        rows.appendChild(el('li', i === 0 ? 'top' : null, null,
          el('span', 'rank', i + 1),
          el('span', 'who', null, el('strong', null, row.name), el('span', 'muted', [row.teamName, row.detail].filter(Boolean).join(' · '))),
          el('span', 'num', row.value)));
      });
      box.appendChild(rows);
      grid.appendChild(box);
    });
    return grid;
  }

  function prizesPanel(view) {
    var panel = el('div', 'panel prizes');
    if (list(view.prizes).length) {
      panel.appendChild(el('h3', null, 'Prizes'));
      var rows = el('ul');
      view.prizes.forEach(function (prize) {
        rows.appendChild(el('li', null, null, el('span', 'muted', prize.title), el('strong', null, prize.reward)));
      });
      panel.appendChild(rows);
    }
    if (typeof view.entryFee === 'number') {
      panel.appendChild(el('h3', null, 'Entry fee'));
      panel.appendChild(el('p', 'fee', null, el('strong', null, rupees(view.entryFee)), el('span', 'muted', 'a team')));
    }
    if (String(view.rules || '').trim()) {
      panel.appendChild(el('h3', null, 'Rules and notes'));
      panel.appendChild(el('p', 'rules', view.rules));
    }
    return panel;
  }

  function initCup() {
    var page = doc.getElementById('page');
    var id = h.matchIdFrom(root.location.search);
    if (!id) return cupNotice(page, 'No tournament chosen', 'This link does not name a tournament.');
    var chosen = null;
    var shown = null;
    var lives = {};   // the matches being played, by id, as last read

    function draw() {
      var view = shown;
      var tabs = tabsOfCup(view);
      if (!tabs.some(function (t) { return t.key === chosen; })) chosen = 'matches';
      var out = [heroOf(view)];
      var bar = el('div', 'tabs scroll');
      bar.setAttribute('role', 'tablist');
      tabs.forEach(function (tab) {
        var button = el('button', tab.key === chosen ? 'on' : null, tab.label);
        button.type = 'button';
        button.setAttribute('role', 'tab');
        button.setAttribute('aria-selected', tab.key === chosen ? 'true' : 'false');
        button.addEventListener('click', function () { chosen = tab.key; draw(); });
        bar.appendChild(button);
      });
      out.push(bar);
      out.push(chosen === 'bracket' ? bracketPanel(view) : chosen === 'table' ? tablePanel(view)
        : chosen === 'stats' ? statsPanel(view) : chosen === 'prizes' ? prizesPanel(view) : matchesPanel(view, lives));
      out.push(el('p', 'by', 'Organised by ' + (view.ownerName || 'an organiser') +
        ' with BNP Scorer. Results update as each match is scored.'));
      page.replaceChildren.apply(page, out);
      doc.title = view.name + ' · BNP Scorer';
    }

    /* The score of each match being played comes from the match itself: the
       tournament's view changes only when a match starts or ends. */
    function readLives(view) {
      var ids = liveMatchIds(view);
      Object.keys(lives).forEach(function (key) { if (ids.indexOf(key) < 0) delete lives[key]; });
      return Promise.all(ids.map(function (matchId) {
        return M.ui.fetchJson('/v1/matches/' + encodeURIComponent(matchId)).then(function (match) {
          if (match) lives[matchId] = match;
        }, function () { /* The fixture still says it is live. */ });
      }));
    }

    M.ui.keepFresh(function () {
      return M.ui.fetchJson('/v1/tournaments/' + encodeURIComponent(id)).then(function (view) {
        if (!view) {
          shown = null;
          cupNotice(page, 'Tournament not found', 'This tournament is no longer published, or the link is wrong.');
          return null;
        }
        if (!readable(view)) {
          shown = null;
          cupNotice(page, 'This page needs an update', 'This tournament was made by a newer version of BNP Scorer. Reload the page in a while.');
          return null;
        }
        shown = view;
        draw();
        return readLives(view).then(function () {
          if (shown === view && liveMatchIds(view).length) draw();
          return cupRefreshMs(view);
        });
      }, function (error) {
        if (!page.querySelector('.hero-card')) {
          cupNotice(page, 'Could not load the tournament', 'Check your connection. This page tries again by itself.');
        }
        throw error;
      });
    });
  }

  root.BnpTournaments = { initList: initList, initCup: initCup };
})(typeof window !== 'undefined' ? window : globalThis);
