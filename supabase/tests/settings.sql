-- supabase/tests/settings.sql
-- Tests room settings (migration 015):
--   * the host saves rounds, categories and max players in the lobby,
--   * only the host, only in the lobby,
--   * bad values are rejected, and max players never below the players inside,
--   * join_room respects max_players ("room_full").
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

create or replace function pg_temp.test_settings()
returns setof text
language plpgsql
as $$
declare
  v_room    uuid;
  v_players uuid[];
  v_r       public.rooms%rowtype;
  v_extra   uuid[] := array[gen_random_uuid(), gen_random_uuid()];
begin
  select o_room, o_players into v_room, v_players from pg_temp.make_room('TSTST', 3);

  select * into v_r from public.rooms where id = v_room;
  perform pg_temp.must(v_r.max_players = 8, 'a new room allows 8 players');

  -- 1. The host saves everything at once
  perform pg_temp.act_as(v_players[1]);
  perform public.update_settings(9, array['students', 'general'], 4);
  select * into v_r from public.rooms where id = v_room;
  perform pg_temp.must(v_r.total_rounds = 9, 'rounds saved');
  perform pg_temp.must(v_r.categories = array['general', 'students'], format('categories saved in order (got %s)', v_r.categories));
  perform pg_temp.must(v_r.max_players = 4, 'max players saved');
  return next 'PASS the host saves rounds, categories and max players';

  -- 2. Only the host
  perform pg_temp.act_as(v_players[2]);
  perform pg_temp.expect_error($q$select public.update_settings(5, array['general'], 8)$q$, 'not_host', 'non-host cannot change settings');
  return next 'PASS only the host can change settings';

  -- 3. Bad values
  perform pg_temp.act_as(v_players[1]);
  perform pg_temp.expect_error($q$select public.update_settings(4, array['general'], 8)$q$, 'invalid_rounds', '4 rounds');
  perform pg_temp.expect_error($q$select public.update_settings(11, array['general'], 8)$q$, 'invalid_rounds', '11 rounds');
  perform pg_temp.expect_error($q$select public.update_settings(7, array['nope'], 8)$q$, 'invalid_categories', 'unknown category');
  perform pg_temp.expect_error($q$select public.update_settings(7, array[]::text[], 8)$q$, 'invalid_categories', 'no category');
  perform pg_temp.expect_error($q$select public.update_settings(7, array['general'], 9)$q$, 'invalid_max_players', '9 players');
  perform pg_temp.expect_error($q$select public.update_settings(7, array['general'], 2)$q$, 'invalid_max_players', '2 players');
  return next 'PASS bad rounds, categories and max players are rejected';

  -- 4. join_room respects max_players: limit 4, 3 inside -> 1 more fits, then full
  insert into auth.users (id) values (v_extra[1]), (v_extra[2]);
  perform pg_temp.act_as(v_extra[1]);
  perform public.join_room('TSTST', 'P4');
  perform pg_temp.act_as(v_extra[2]);
  perform pg_temp.expect_error($q$select public.join_room('TSTST', 'P5')$q$, 'room_full', '5th player with limit 4');
  return next 'PASS join_room stops at the room''s max players';

  -- 5. Max players never below the players already inside (4 now)
  perform pg_temp.act_as(v_players[1]);
  perform pg_temp.expect_error($q$select public.update_settings(7, array['general'], 3)$q$, 'too_many_players', 'limit 3 with 4 inside');
  return next 'PASS max players cannot go below the players inside';

  -- 6. Not in the lobby
  perform public.update_settings(5, array['general'], 8);
  perform public.start_game(5);
  perform pg_temp.expect_error($q$select public.update_settings(6, array['general'], 8)$q$, 'wrong_phase', 'settings during a game');
  return next 'PASS settings cannot change during a game';

  perform pg_temp.drop_room(v_room, v_players || v_extra);
end;
$$;

select * from pg_temp.test_settings();
