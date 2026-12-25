-- supabase/tests/awards.sql
-- Tests the final screen awards (migration 024):
--   * only for players of the room, only when the game is finished,
--   * best entry: most votes in one round, a tie goes to the earliest round,
--   * misunderstood genius: 2+ rounds without a vote, ties share it, rounds
--     where nobody voted, or that were never scored, do not count,
--   * a player who leaves does not change the others' awards,
--   * the right situation / meme comes with the best entry, also when the room
--     played another caption game before.
-- Run the WHOLE file in the Supabase SQL Editor. Fake rooms are deleted at the
-- end. If a check fails, everything stops with an error and Postgres undoes
-- all the test's changes automatically.

create or replace function pg_temp.must(p_ok boolean, p_what text)
returns void
language plpgsql
as $$
begin
  if p_ok is not true then
    raise exception 'FAIL: %', p_what;
  end if;
end;
$$;

create or replace function pg_temp.act_as(p_user uuid)
returns void
language sql
as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
$$;

create or replace function pg_temp.make_room(p_code text, p_count int, out o_room uuid, out o_players uuid[])
language plpgsql
as $$
declare
  v_id uuid;
begin
  o_players := array[]::uuid[];
  for i in 1..p_count loop
    v_id := gen_random_uuid();
    insert into auth.users (id) values (v_id);
    o_players := o_players || v_id;
  end loop;

  insert into public.rooms (code, host_player_id) values (p_code, o_players[1]) returning id into o_room;
  for i in 1..p_count loop
    insert into public.players (id, room_id, nickname) values (o_players[i], o_room, 'P' || i);
  end loop;
end;
$$;

create or replace function pg_temp.drop_room(p_room uuid, p_players uuid[])
returns void
language sql
as $$
  delete from public.rooms where id = p_room;
  delete from auth.users where id = any (p_players);
$$;

create or replace function pg_temp.expect_error(p_sql text, p_code text, p_what text)
returns void
language plpgsql
as $$
begin
  execute p_sql;
  raise exception 'FAIL: % (no error)', p_what;
exception when others then
  if sqlerrm <> p_code then
    raise exception 'FAIL: % (got "%", expected "%")', p_what, sqlerrm, p_code;
  end if;
end;
$$;

-- One round, written directly and then scored by the real begin_results
-- (unless p_scored is false: a game ended in the middle of a vote). p_votes[i] = which player (1-4) player i
-- voted for, 0 = no vote. In caption mode player i's caption is "round-i".
create or replace function pg_temp.play_round(p_room uuid, p uuid[], p_round int, p_votes int[], p_captions boolean, p_scored boolean default true)
returns void
language plpgsql
as $$
declare
  v_subs uuid[] := array[]::uuid[];
  v_id   uuid;
begin
  for i in 1..4 loop
    if p_captions then
      insert into public.submissions (room_id, round_number, player_id, caption)
      values (p_room, p_round, p[i], p_round || '-' || i) returning id into v_id;
    else
      insert into public.submissions (room_id, round_number, player_id, card_id)
      values (p_room, p_round, p[i], (select id from public.meme_cards where image_url is not null order by id offset p_round * 4 + i limit 1))
      returning id into v_id;
    end if;
    v_subs := v_subs || v_id;
  end loop;
  for i in 1..4 loop
    if p_votes[i] > 0 then
      insert into public.votes (room_id, round_number, voter_id, submission_id)
      values (p_room, p_round, p[i], v_subs[p_votes[i]]);
    end if;
  end loop;
  if p_scored then
    perform private.begin_results(p_room, p_round);
    update public.rooms set phase = 'finished', phase_ends_at = null where id = p_room;
  end if;
end;
$$;

create or replace function pg_temp.test_awards()
returns setof text
language plpgsql
as $$
declare
  v_room     uuid;
  p          uuid[];
  v_stranger uuid := gen_random_uuid();
  a          record;
  v_memes    bigint[] := array[]::bigint[];
begin
  select o_room, o_players into v_room, p from pg_temp.make_room('TSTAW', 4);

  -- 1. Access
  perform pg_temp.must(not has_function_privilege('anon', 'public.game_awards()', 'execute'), 'anon cannot call game_awards');
  perform pg_temp.act_as(p[2]);
  for a in select unnest(array['lobby', 'choose', 'vote', 'results']) as phase loop
    update public.rooms set phase = a.phase where id = v_room;
    perform pg_temp.expect_error('select * from public.game_awards()', 'wrong_phase', 'awards during ' || a.phase);
  end loop;
  update public.rooms set phase = 'finished', round_number = 5, total_rounds = 5 where id = v_room;
  insert into auth.users (id) values (v_stranger);
  perform pg_temp.act_as(v_stranger);
  perform pg_temp.expect_error('select * from public.game_awards()', 'room_not_found', 'stranger sees awards');
  delete from auth.users where id = v_stranger;
  return next 'PASS awards only for the room, only after the game';

  -- 2. Nothing played: no awards
  perform pg_temp.act_as(p[1]);
  perform pg_temp.must(not exists (select 1 from public.game_awards()), 'no entries = no awards');
  return next 'PASS no awards for an empty game';

  -- 3. Classic. Votes per player: round 1: P1 2, P2 1, P3 1. Round 2: P2 3, P1 1.
  --    Round 3: P3 3, P2 1 (ties round 2's best). Round 4: nobody voted.
  --    Without a vote: P4 in rounds 1, 2, 3; P3 in 2; P1 in 3.
  insert into public.room_situations (room_id, round_number, situation_id)
  select v_room, row_number() over (order by id), id from (select id from public.situation_cards order by id limit 5) x;
  perform pg_temp.play_round(v_room, p, 1, array[2, 1, 1, 3], false);
  perform pg_temp.play_round(v_room, p, 2, array[2, 1, 2, 2], false);
  perform pg_temp.play_round(v_room, p, 3, array[3, 3, 2, 3], false);
  perform pg_temp.play_round(v_room, p, 4, array[0, 0, 0, 0], false);

  select * into a from public.game_awards() where award = 'best_entry';
  perform pg_temp.must(a.nicknames = array['P2'] and a.amount = 3, format('best entry: P2 with 3 votes (got %s, %s)', a.nicknames, a.amount));
  perform pg_temp.must(a.situation = (select sc.text from public.room_situations rs join public.situation_cards sc on sc.id = rs.situation_id
    where rs.room_id = v_room and rs.round_number = 2), 'situation of round 2');
  perform pg_temp.must(a.entry_image is not null and a.meme_image is null, 'a card, no shared meme');
  return next 'PASS best card: most votes, a tie goes to the earliest round';

  select * into a from public.game_awards() where award = 'misunderstood';
  perform pg_temp.must(a.nicknames = array['P4'] and a.amount = 3, format('P4, 3 rounds, round 4 not counted (got %s, %s)', a.nicknames, a.amount));

  -- Round 5 was cut short: P1 has 3 votes, P3 and P4 none, but it was never scored
  perform pg_temp.play_round(v_room, p, 5, array[2, 1, 1, 1], false, false);
  select * into a from public.game_awards() where award = 'misunderstood';
  perform pg_temp.must(a.nicknames = array['P4'] and a.amount = 3, 'an unscored round does not count');
  return next 'PASS a round that was never scored does not count';

  -- P4 leaves (with their entries and votes). P4 gave P2 one of the 3 votes of
  -- round 2, and P3 the only vote of round 1: neither may change.
  delete from public.players where id = p[4];
  select * into a from public.game_awards() where award = 'best_entry';
  perform pg_temp.must(a.nicknames = array['P2'] and a.amount = 3, format('best entry keeps its 3 votes (got %s, %s)', a.nicknames, a.amount));
  perform pg_temp.must(not exists (select 1 from public.game_awards() where award = 'misunderstood'), 'P1, P3: 1 round without a vote is not enough');
  return next 'PASS a player who leaves does not change the others'' awards';

  -- A tie
  insert into public.players (id, room_id, nickname) values (p[4], v_room, 'P4');
  delete from public.submissions where room_id = v_room;
  perform pg_temp.play_round(v_room, p, 1, array[2, 4, 2, 2], false);
  perform pg_temp.play_round(v_room, p, 2, array[2, 4, 2, 2], false);
  select * into a from public.game_awards() where award = 'misunderstood';
  perform pg_temp.must(a.nicknames = array['P1', 'P3'] and a.amount = 2, format('tie: P1 and P3 with 2 (got %s, %s)', a.nicknames, a.amount));
  return next 'PASS misunderstood genius: 2+ rounds, ties share it, unvoted rounds do not count';

  -- 4. Caption mode: an earlier game showed 5 other memes; this one stopped in round 3
  delete from public.submissions where room_id = v_room;
  delete from public.room_situations where room_id = v_room;
  update public.rooms set game_mode = 'caption', round_number = 3 where id = v_room;
  for i in 1..8 loop
    v_memes := v_memes || private.pick_meme(v_room);
    -- Real rounds are many seconds apart; here all 8 run within a moment.
    update public.room_memes set shown_at = now() - interval '1 hour' + make_interval(secs => i * 60)
    where room_id = v_room and card_id = v_memes[i];
  end loop;
  perform pg_temp.play_round(v_room, p, 1, array[2, 1, 1, 3], true);
  perform pg_temp.play_round(v_room, p, 2, array[2, 1, 2, 2], true);
  perform pg_temp.play_round(v_room, p, 3, array[2, 1, 1, 3], true);
  select * into a from public.game_awards() where award = 'best_entry';
  perform pg_temp.must(a.entry_text = '2-2' and a.entry_image is null and a.situation is null, 'best caption is from round 2');
  perform pg_temp.must(a.meme_image = (select image_url from public.meme_cards where id = v_memes[7]), 'with the meme of round 2 (the 7th shown)');
  return next 'PASS best caption comes with its own meme';

  perform pg_temp.drop_room(v_room, p);
end;
$$;

select * from pg_temp.test_awards();
