-- supabase/tests/categories.sql
-- Tests situation categories (migration 012):
--   * the old 30 draft situations are gone, every situation has a category,
--   * every category has at least 10 situations (enough for the longest game),
--   * start_game without categories = Γενικά only,
--   * only the chosen categories are played, and both can be mixed,
--   * bad category lists are rejected, and so is a category with too few situations.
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

create or replace function pg_temp.test_categories()
returns setof text
language plpgsql
as $$
declare
  v_room    uuid;
  v_players uuid[];
  v_cats    text[];
  v_ok      boolean;
  v_small   text;  -- categories with too few situations
begin
  -- The data itself
  perform pg_temp.must(not exists (select 1 from public.situation_cards where category_id is null),
    'every situation has a category');
  -- No exact numbers here: they change whenever situations are added.
  select string_agg(format('%s: %s', x.id, x.n), ', ') into v_small
  from (
    select c.id, count(sc.id) as n
    from public.categories c
    left join public.situation_cards sc on sc.category_id = c.id
    group by c.id
  ) x
  where x.n < 10;
  perform pg_temp.must(v_small is null, format('every category has at least 10 situations (too few: %s)', v_small));
  perform pg_temp.must(not exists (
    select 1 from public.situation_cards where text = 'Όταν λες ότι θα φύγεις νωρίς από το πάρτι'
  ), 'the old draft situations are gone');
  return next 'PASS every category has at least 10 situations, old drafts deleted';

  select o_room, o_players into v_room, v_players from pg_temp.make_room('TSTCT', 3);
  perform pg_temp.act_as(v_players[1]);

  -- Bad lists are rejected before anything changes
  perform pg_temp.expect_error($q$select public.start_game(5, array['nope'])$q$, 'invalid_categories', 'unknown category');
  perform pg_temp.expect_error($q$select public.start_game(5, array[]::text[])$q$, 'invalid_categories', 'empty list');
  perform pg_temp.expect_error($q$select public.start_game(5, array['general', null])$q$, 'invalid_categories', 'null in list');
  perform pg_temp.expect_error($q$select public.start_game(5, null)$q$, 'invalid_categories', 'null list');

  insert into public.categories (id, name, sort_order) values ('test_empty', 'Άδεια', 99);
  perform pg_temp.expect_error($q$select public.start_game(5, array['test_empty'])$q$, 'not_enough_situations', 'category with 0 situations');
  delete from public.categories where id = 'test_empty';
  return next 'PASS bad category lists and too-small categories are rejected';

  -- Default (old clients, tests): Γενικά only
  perform public.start_game(5);
  select categories into v_cats from public.rooms where id = v_room;
  perform pg_temp.must(v_cats = array['general'], 'start_game without categories = general');
  perform pg_temp.play_to_end(v_room);
  select bool_and(sc.category_id = 'general') into v_ok
  from public.room_situations rs
  join public.situation_cards sc on sc.id = rs.situation_id
  where rs.room_id = v_room;
  perform pg_temp.must(v_ok, 'default game plays only Γενικά');
  return next 'PASS no categories given = Γενικά only';
  perform public.play_again();

  -- Φοιτητές only: every situation played is a student one
  perform public.start_game(10, array['students']);
  perform pg_temp.play_to_end(v_room);
  select bool_and(sc.category_id = 'students') and count(*) = 10 into v_ok
  from public.room_situations rs
  join public.situation_cards sc on sc.id = rs.situation_id
  where rs.room_id = v_room;
  perform pg_temp.must(v_ok, '10 rounds of Φοιτητές only');
  return next 'PASS one category: only its situations are played';
  perform public.play_again();

  -- Both, given in any order and with a duplicate: stored once each, in sort order
  perform public.start_game(5, array['students', 'general', 'students']);
  select categories into v_cats from public.rooms where id = v_room;
  perform pg_temp.must(v_cats = array['general', 'students'], format('both categories stored cleanly (got %s)', v_cats));
  perform pg_temp.play_to_end(v_room);
  select bool_and(sc.category_id in ('general', 'students')) into v_ok
  from public.room_situations rs
  join public.situation_cards sc on sc.id = rs.situation_id
  where rs.room_id = v_room;
  -- (Which of the two comes up is random, so we do not require both to appear.)
  perform pg_temp.must(v_ok, 'mixed game only uses the two chosen categories');
  return next 'PASS both categories: mixed, stored once each';

  perform pg_temp.drop_room(v_room, v_players);
end;
$$;

select * from pg_temp.test_categories();
