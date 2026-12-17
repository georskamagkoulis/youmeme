// Race-condition test: fires many identical requests at the same moment and
// checks that the server accepts exactly one of them.
//
// Run: node --env-file=.env.local loadtest/race.mjs
// Uses only the public anon key (same as the app). Creates 4 anonymous test
// users and one room; everyone leaves the room at the end.

import { createClient } from '@supabase/supabase-js';

const URL = process.env.VITE_SUPABASE_URL;
const KEY = process.env.VITE_SUPABASE_ANON_KEY;
if (!URL || !KEY) throw new Error('Missing VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY');

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const results = [];  // { name, pass, detail }
const latencies = []; // ms of every rpc call

function check(name, pass, detail = '') {
  results.push({ name, pass, detail });
  console.log(`${pass ? 'PASS' : 'FAIL'}  ${name}${detail ? '  (' + detail + ')' : ''}`);
}

async function newPlayer(nickname) {
  const sb = createClient(URL, KEY, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data, error } = await sb.auth.signInAnonymously();
  if (error) throw new Error(`sign in failed: ${error.message}`);
  return { sb, id: data.user.id, nickname };
}

// Timed rpc call. Returns { data, error } like supabase-js.
async function rpc(p, fn, args) {
  const t = performance.now();
  const res = await p.sb.rpc(fn, args);
  latencies.push(performance.now() - t);
  return res;
}

// Fires all calls at once and counts how many succeeded.
async function burst(calls) {
  const res = await Promise.all(calls.map((c) => c()));
  const ok = res.filter((r) => !r.error);
  const errors = [...new Set(res.filter((r) => r.error).map((r) => r.error.message))];
  return { res, ok, errors };
}

async function room(p) {
  const { data, error } = await p.sb.from('rooms').select('*').single();
  if (error) throw new Error(`read room: ${error.message}`);
  return data;
}

async function myUnusedHand(p) {
  const { data, error } = await p.sb.from('hands').select('card_id').eq('player_id', p.id).eq('used', false);
  if (error) throw new Error(`read hand: ${error.message}`);
  return data.map((h) => h.card_id);
}

// Keeps the players "active" while we wait for a timer (server marks
// a player inactive after 30 s without a heartbeat).
async function waitUntil(players, isoTime, extraMs = 1500) {
  const target = new Date(isoTime).getTime() + extraMs;
  while (Date.now() < target) {
    await Promise.all(players.map((p) => p.sb.rpc('heartbeat')));
    await sleep(Math.min(8000, Math.max(0, target - Date.now())));
  }
}

function handsDisjoint(hands) {
  const all = hands.flat();
  return new Set(all).size === all.length;
}

const players = [];
try {
  console.log('Signing in 4 anonymous test players...');
  for (const n of ['RaceHost', 'RaceB', 'RaceC', 'RaceD']) players.push(await newPlayer(n));
  const [A, B, C, D] = players;

  // ---- 1. Join race: room for 3, three people join at once -> only 2 fit.
  const created = await rpc(A, 'create_room', { p_nickname: A.nickname });
  if (created.error) throw new Error(`create_room: ${created.error.message}`);
  const code = created.data[0].code;
  const s = await rpc(A, 'update_settings', { p_total_rounds: 5, p_categories: ['general'], p_max_players: 3 });
  if (s.error) throw new Error(`update_settings: ${s.error.message}`);

  const join = await burst([B, C, D].map((p) => () => rpc(p, 'join_room', { p_code: code, p_nickname: p.nickname })));
  const { count } = await A.sb.from('players').select('*', { count: 'exact', head: true });
  check('join race: room of 3 never overfills', join.ok.length === 2 && count === 3,
    `${join.ok.length} joined, ${count} players, errors: ${join.errors.join(',')}`);

  // The 3 who got in play the game (whoever won the join race).
  const inRoom = [A, ...[B, C, D].filter((_, i) => !join.res[i].error)];
  const [P1, P2, P3] = inRoom;

  // ---- 2. Start race: host taps "start" 10 times at once.
  const start = await burst(Array.from({ length: 10 }, () =>
    () => rpc(A, 'start_game', { p_total_rounds: 5, p_categories: ['general'] })));
  let r = await room(A);
  check('start race: game starts exactly once', start.ok.length === 1 && r.round_number === 1 && r.phase === 'choose',
    `${start.ok.length} ok, round ${r.round_number}, errors: ${start.errors.join(',')}`);

  // ---- 3. Dealing: 7 cards each, no card in two hands.
  let hands = await Promise.all(inRoom.map(myUnusedHand));
  check('deal round 1: 7 cards each, no card in two hands',
    hands.every((h) => h.length === 7) && handsDisjoint(hands), hands.map((h) => h.length).join('/'));

  // ---- 4. Double submit: P1 sends two different cards, 10 times, at once.
  const [c1, c2] = hands[0];
  const sub = await burst(Array.from({ length: 10 }, (_, i) =>
    () => rpc(P1, 'submit_card', { p_card_id: i % 2 ? c1 : c2 })));
  const used = 7 - (await myUnusedHand(P1)).length;
  const mine = await rpc(P1, 'my_submission');
  check('double submit: exactly one card played', sub.ok.length === 1 && used === 1 && mine.data?.length === 1,
    `${sub.ok.length} ok, ${used} used, errors: ${sub.errors.join(',')}`);

  // The other two submit normally -> the server moves to the vote phase.
  for (const [i, p] of [[1, P2], [2, P3]]) {
    const e = (await rpc(p, 'submit_card', { p_card_id: hands[i][0] })).error;
    if (e) throw new Error(`submit ${p.nickname}: ${e.message}`);
  }
  r = await room(A);
  check('all submitted -> vote phase', r.phase === 'vote', r.phase);

  // ---- 5. Double vote: P1 votes 10 times at once (for both other cards).
  async function othersOptions(p) {
    const own = (await rpc(p, 'my_submission')).data[0].id;
    return (await rpc(p, 'vote_options')).data.filter((o) => o.card_id !== own);
  }
  const opts1 = await othersOptions(P1);
  const vote = await burst(Array.from({ length: 10 }, (_, i) =>
    () => rpc(P1, 'cast_vote', { p_submission_id: opts1[i % opts1.length].submission_id })));
  check('double vote: exactly one vote counted', vote.ok.length === 1,
    `${vote.ok.length} ok, errors: ${vote.errors.join(',')}`);

  // P2 votes once, P3 does not vote, so the round ends by the timer.
  const opts2 = await othersOptions(P2);
  await rpc(P2, 'cast_vote', { p_submission_id: opts2[0].submission_id });

  // ---- 6. Double scoring: when the timer ends, every phone asks to advance at once.
  r = await room(A);
  console.log('Waiting for the 30 s vote timer...');
  await waitUntil(inRoom, r.phase_ends_at);
  const adv = await burst(inRoom.flatMap((p) => Array.from({ length: 10 }, () => () => rpc(p, 'advance_if_expired'))));
  const advTrue = adv.ok.filter((x) => x.data === true).length;
  const res = (await rpc(P1, 'round_results')).data;
  const expected = res.reduce((n, x) => n + x.votes + (x.is_winner ? 1 : 0), 0);
  const { data: ps } = await A.sb.from('players').select('score');
  const total = ps.reduce((n, x) => n + x.score, 0);
  check('timer race (vote->results): advanced once, scored once', advTrue === 1 && total === expected,
    `${advTrue} advanced, total score ${total}, expected ${expected}`);

  // ---- 7. Next round race: results timer ends, everyone advances at once.
  r = await room(A);
  console.log('Waiting for the 8 s results timer...');
  await waitUntil(inRoom, r.phase_ends_at);
  const adv2 = await burst(inRoom.flatMap((p) => Array.from({ length: 10 }, () => () => rpc(p, 'advance_if_expired'))));
  const adv2True = adv2.ok.filter((x) => x.data === true).length;
  r = await room(A);
  hands = await Promise.all(inRoom.map(myUnusedHand));
  check('timer race (results->round 2): exactly one new round', adv2True === 1 && r.round_number === 2 && r.phase === 'choose',
    `${adv2True} advanced, round ${r.round_number}, phase ${r.phase}`);
  check('deal round 2: 7 cards each, no card in two hands',
    hands.every((h) => h.length === 7) && handsDisjoint(hands), hands.map((h) => h.length).join('/'));
} catch (e) {
  check('test ran to the end', false, e.message);
} finally {
  // Cleanup: leave the room (deletes the room when the last player leaves).
  await Promise.all(players.map((p) => p.sb.rpc('leave_room')));
  await Promise.all(players.map((p) => p.sb.auth.signOut()));
}

latencies.sort((a, b) => a - b);
const pct = (q) => latencies.length ? latencies[Math.min(latencies.length - 1, Math.floor(q * latencies.length))].toFixed(0) : '-';
console.log(`\n${results.filter((x) => x.pass).length}/${results.length} checks passed`);
console.log(`rpc calls: ${latencies.length}, latency p50 ${pct(0.5)} ms, p95 ${pct(0.95)} ms, p99 ${pct(0.99)} ms`);
process.exit(results.every((x) => x.pass) ? 0 : 1);
