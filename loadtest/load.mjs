// Load test: many rooms play at the same time, like real phones would.
// Measures latency (p50/p95/p99) per call and the error rate.
//
// Run: node --env-file=.env.local loadtest/load.mjs [rooms] [rounds]
// Default 6 rooms x 4 players = 24 anonymous test users, 2 rounds per room.
// Uses only the public anon key. Everyone leaves their room at the end.

import { createClient } from '@supabase/supabase-js';

const URL = process.env.VITE_SUPABASE_URL;
const KEY = process.env.VITE_SUPABASE_ANON_KEY;
if (!URL || !KEY) throw new Error('Missing VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY');

const ROOMS = Number(process.argv[2] ?? 6);
const ROUNDS = Number(process.argv[3] ?? 2);
const PER_ROOM = 4;

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const think = () => sleep(1000 + Math.random() * 3000); // 1-4 s, like a person
const stats = {};   // call name -> [ms]
const errors = {};  // "call: message" -> count
let calls = 0;

function record(name, ms, error) {
  calls++;
  (stats[name] ??= []).push(ms);
  if (error) {
    const k = `${name}: ${error.message}`;
    errors[k] = (errors[k] ?? 0) + 1;
  }
}

async function rpc(p, fn, args) {
  const t = performance.now();
  const res = await p.sb.rpc(fn, args);
  record(fn, performance.now() - t, res.error);
  return res;
}

async function select(p, name, query) {
  const t = performance.now();
  const res = await query(p.sb);
  record(name, performance.now() - t, res.error);
  return res;
}

async function newPlayer(nickname) {
  const sb = createClient(URL, KEY, { auth: { persistSession: false, autoRefreshToken: false } });
  const t = performance.now();
  const { data, error } = await sb.auth.signInAnonymously();
  record('auth.signInAnonymously', performance.now() - t, error);
  if (error) throw new Error(`sign in failed: ${error.message}`);
  return { sb, id: data.user.id, nickname };
}

// What a phone fetches when Realtime says "something changed".
async function refetch(p) {
  const [room] = await Promise.all([
    select(p, 'select rooms', (sb) => sb.from('rooms').select('*').single()),
    select(p, 'select players', (sb) => sb.from('players').select('id,nickname,score,is_active')),
    select(p, 'select hands', (sb) => sb.from('hands').select('card_id,used').eq('player_id', p.id)),
  ]);
  return room.data;
}

async function waitPhase(p, phases, maxMs = 60000) {
  const end = Date.now() + maxMs;
  while (Date.now() < end) {
    const r = await refetch(p);
    if (r && phases.includes(r.phase)) return r;
    await sleep(1000);
  }
  throw new Error(`${p.nickname}: timeout waiting for ${phases}`);
}

async function playRound(p, round) {
  await waitPhase(p, ['choose']);
  await think();
  const hand = (await select(p, 'select hands', (sb) =>
    sb.from('hands').select('card_id').eq('player_id', p.id).eq('used', false))).data;
  await rpc(p, 'submit_card', { p_card_id: hand[Math.floor(Math.random() * hand.length)].card_id });
  await rpc(p, 'round_progress');

  await waitPhase(p, ['vote']);
  await think();
  const own = (await rpc(p, 'my_submission')).data?.[0]?.id;
  const opts = ((await rpc(p, 'vote_options')).data ?? []).filter((o) => o.card_id !== own);
  if (opts.length) await rpc(p, 'cast_vote', { p_submission_id: opts[Math.floor(Math.random() * opts.length)].submission_id });

  const r = await waitPhase(p, ['results', 'finished']);
  await rpc(p, 'round_results');
  if (p.isHost && r.phase === 'results' && round < ROUNDS) {
    await sleep(1500);
    await rpc(p, 'next_round');
  }
}

async function playRoom(i, players) {
  const [host, ...others] = players;
  host.isHost = true;
  const created = await rpc(host, 'create_room', { p_nickname: host.nickname });
  if (created.error) throw new Error(`room ${i}: ${created.error.message}`);
  await Promise.all(others.map((p) => rpc(p, 'join_room', { p_code: created.data[0].code, p_nickname: p.nickname })));
  await Promise.all(players.map(refetch));
  const s = await rpc(host, 'start_game', { p_total_rounds: 5, p_categories: ['general', 'students'] });
  if (s.error) throw new Error(`room ${i} start: ${s.error.message}`);
  for (let round = 1; round <= ROUNDS; round++) {
    await Promise.all(players.map((p) => playRound(p, round)));
  }
}

const all = [];
let heartbeat;
const t0 = performance.now();
let failed = null;
try {
  console.log(`Signing in ${ROOMS * PER_ROOM} anonymous test players...`);
  for (let i = 0; i < ROOMS * PER_ROOM; i++) all.push(await newPlayer(`Load${i}`));

  // Every phone sends a heartbeat every 10 s.
  heartbeat = setInterval(() => all.forEach((p) => rpc(p, 'heartbeat')), 10000);

  console.log(`${ROOMS} rooms play ${ROUNDS} rounds at the same time...`);
  const rooms = Array.from({ length: ROOMS }, (_, i) => all.slice(i * PER_ROOM, (i + 1) * PER_ROOM));
  const outcome = await Promise.allSettled(rooms.map((ps, i) => playRoom(i, ps)));
  outcome.forEach((o, i) => { if (o.status === 'rejected') console.log(`room ${i} FAILED: ${o.reason.message}`); });
  if (outcome.some((o) => o.status === 'rejected')) failed = 'some rooms did not finish';
} catch (e) {
  failed = e.message;
} finally {
  clearInterval(heartbeat);
  await Promise.all(all.map((p) => p.sb.rpc('leave_room')));
  await Promise.all(all.map((p) => p.sb.auth.signOut()));
}

const secs = (performance.now() - t0) / 1000;
const pct = (arr, q) => arr[Math.min(arr.length - 1, Math.floor(q * arr.length))].toFixed(0);
const allMs = Object.values(stats).flat().sort((a, b) => a - b);
const errCount = Object.values(errors).reduce((a, b) => a + b, 0);

console.log('\ncall                       n    p50   p95   p99 (ms)');
for (const [name, arr] of Object.entries(stats).sort()) {
  arr.sort((a, b) => a - b);
  console.log(`${name.padEnd(24)} ${String(arr.length).padStart(4)} ${pct(arr, 0.5).padStart(6)} ${pct(arr, 0.95).padStart(5)} ${pct(arr, 0.99).padStart(5)}`);
}
console.log(`${'ALL'.padEnd(24)} ${String(allMs.length).padStart(4)} ${pct(allMs, 0.5).padStart(6)} ${pct(allMs, 0.95).padStart(5)} ${pct(allMs, 0.99).padStart(5)}`);
console.log(`\n${calls} calls in ${secs.toFixed(0)} s = ${(calls / secs).toFixed(1)} req/s, errors ${errCount} (${(100 * errCount / calls).toFixed(2)}%)`);
for (const [k, n] of Object.entries(errors)) console.log(`  ${n}x ${k}`);

const p95 = Number(pct(allMs, 0.95));
const pass = !failed && p95 < 500 && errCount / calls < 0.01;
console.log(`\n${pass ? 'PASS' : 'FAIL'}: p95 ${p95} ms (< 500), errors < 1%${failed ? ', ' + failed : ''}`);
process.exit(pass ? 0 : 1);
