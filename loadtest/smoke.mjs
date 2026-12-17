// Smoke test / baseline: ONE user, calls one after another, no load.
// Shows how fast a single call is (mostly network distance to Supabase).
//
// Run: node --env-file=.env.local loadtest/smoke.mjs

import { createClient } from '@supabase/supabase-js';

const sb = createClient(process.env.VITE_SUPABASE_URL, process.env.VITE_SUPABASE_ANON_KEY,
  { auth: { persistSession: false, autoRefreshToken: false } });

const { error } = await sb.auth.signInAnonymously();
if (error) throw new Error(error.message);

const tests = {
  'select meme_decks (tiny table)': () => sb.from('meme_decks').select('id'),
  'rpc heartbeat (no room)': () => sb.rpc('heartbeat'),
  'select situation count': () => sb.from('situation_cards').select('*', { count: 'exact', head: true }),
};

for (const [name, fn] of Object.entries(tests)) {
  const ms = [];
  for (let i = 0; i < 20; i++) {
    const t = performance.now();
    await fn();
    ms.push(performance.now() - t);
  }
  ms.sort((a, b) => a - b);
  console.log(`${name.padEnd(32)} min ${ms[0].toFixed(0)}  p50 ${ms[10].toFixed(0)}  max ${ms[19].toFixed(0)} ms`);
}
await sb.auth.signOut();
