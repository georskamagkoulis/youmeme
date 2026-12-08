-- supabase/tests/new_situations.sql
-- Tests "play again" with new situations (migration 019):
--   * the second game shares NO situation with the first,
--   * only the LAST game is remembered (a third game may reuse the first's),
--   * a category too small to avoid repeats still works (old ones are reused),
--   * players cannot read room_last_situations.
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

create or replace function pg_temp.expire(p_room uuid)
returns void
language sql
as $$
  update public.rooms set phase_ends_at = now() - interval '1 second' where id = p_room;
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

-- Plays every round of the room's game (no cards sent, no votes) until finished.
create or replace function pg_temp.play_to_end(p_room uuid)
returns void
language plpgsql
as $$
declare
  v_phase text;
  v_steps int := 0;
begin
  loop
    select phase into v_phase from public.rooms where id = p_room;
    exit when v_phase = 'finished';
    v_steps := v_steps + 1;
    perform pg_temp.must(v_steps <= 30, 'game ends within 10 rounds');
    perform pg_temp.expire(p_room);
    perform pg_temp.must(public.advance_if_expired(), format('step %s (%s) moves on', v_steps, v_phase));
  end loop;
end;
$$;

-- The situations played in the room's current game.
create or replace function pg_temp.played(p_room uuid)
returns bigint[]
language sql
as $$
  select coalesce(array_agg(situation_id order by situation_id), array[]::bigint[])
  from public.room_situations where room_id = p_room;
$$;

create or replace function pg_temp.test_new_situations()
returns setof text
language plpgsql
as $$
declare
  v_room    uuid;
  v_players uuid[];
  v_game1   bigint[];
  v_game2   bigint[];
  v_game3   bigint[];
  v_last    bigint[];
  v_ok      boolean;
begin
  select o_room, o_players into v_room, v_players from pg_temp.make_room('TSTNS', 3);
  perform pg_temp.act_as(v_players[1]);

  -- Game 1 and game 2, 10 rounds each, same category
  perform public.start_game(10, array['students']);
  perform pg_temp.play_to_end(v_room);
  v_game1 := pg_temp.played(v_room);
  perform pg_temp.must(cardinality(v_game1) = 10, 'game 1 played 10 situations');

  perform public.play_again();
  select array_agg(situation_id order by situation_id) into v_last
  from public.room_last_situations where room_id = v_room;
  perform pg_temp.must(v_last = v_game1, 'play_again remembers game 1''s 10 situations');
  return next 'PASS play_again remembers the situations of the game just played';

  perform public.start_game(10, array['students']);
  perform pg_temp.play_to_end(v_room);
  v_game2 := pg_temp.played(v_room);
  perform pg_temp.must(cardinality(v_game2) = 10, 'game 2 played 10 situations');
  perform pg_temp.must(not (v_game1 && v_game2),
    format('game 2 shares no situation with game 1 (shared: %s)',
      (select array_agg(x) from unnest(v_game1) x where x = any (v_game2))));
  return next 'PASS game 2 has no situation from game 1';

  -- Only the last game is remembered
  perform public.play_again();
  select array_agg(situation_id order by situation_id) into v_last
  from public.room_last_situations where room_id = v_room;
  perform pg_temp.must(v_last = v_game2, 'after game 2 only game 2 is remembered');
  return next 'PASS only the last game is remembered';

  -- A small category (15 situations): game 2 must use ALL 5 unplayed ones,
  -- and fill the other 5 rounds with old ones (no deck_empty).
  insert into public.categories (id, name, sort_order) values ('test_small', 'Μικρή', 99);
  insert into public.situation_cards (text, category_id)
  select 'Δοκιμαστική κατάσταση ' || i, 'test_small' from generate_series(1, 15) i;

  perform public.start_game(10, array['test_small']);
  perform pg_temp.play_to_end(v_room);
  v_game3 := pg_temp.played(v_room);
  perform public.play_again();
  perform public.start_game(10, array['test_small']);   -- must not fail with deck_empty
  perform pg_temp.play_to_end(v_room);
  select bool_and(sc.id = any (pg_temp.played(v_room))) into v_ok
  from public.situation_cards sc
  where sc.category_id = 'test_small' and not (sc.id = any (v_game3));
  perform pg_temp.must(v_ok, 'small category: all 5 unplayed situations come first');
  perform pg_temp.must(cardinality(pg_temp.played(v_room)) = 10, 'small category: still 10 rounds');
  return next 'PASS new situations first, old ones only to fill a small category';

  -- Players cannot read the table (RLS on, no policies, no grants)
  begin
    set local role authenticated;
    perform 1 from public.room_last_situations;
    v_ok := false;
  exception when insufficient_privilege then
    v_ok := true;
  end;
  reset role;
  perform pg_temp.must(v_ok, 'authenticated cannot read room_last_situations');

  begin
    set local role anon;
    perform 1 from public.room_last_situations;
    v_ok := false;
  exception when insufficient_privilege then
    v_ok := true;
  end;
  reset role;
  perform pg_temp.must(v_ok, 'anon cannot read room_last_situations');
  return next 'PASS players cannot read room_last_situations';

  -- Clean up
  perform pg_temp.drop_room(v_room, v_players);
  delete from public.situation_cards where category_id = 'test_small';
  delete from public.categories where id = 'test_small';
end;
$$;

select * from pg_temp.test_new_situations();
