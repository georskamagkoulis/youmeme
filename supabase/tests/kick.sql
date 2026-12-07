-- supabase/tests/kick.sql
-- Tests kick_player (migration 017):
--   * only the host, only in the lobby,
--   * not yourself, not a player of another room,
--   * the kicked player is gone, the others and the host stay.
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

create or replace function pg_temp.test_kick()
returns setof text
language plpgsql
as $$
declare
  v_room    uuid;
  v_players uuid[];
  v_other   uuid;
  v_others  uuid[];
begin
  select o_room, o_players into v_room, v_players from pg_temp.make_room('TSTKK', 4);
  select o_room, o_players into v_other, v_others from pg_temp.make_room('TSTKP', 3);

  -- 1. Only the host
  perform pg_temp.act_as(v_players[2]);
  perform pg_temp.expect_error(format('select public.kick_player(%L)', v_players[3]), 'not_host', 'non-host kicks');
  return next 'PASS only the host can kick';

  -- 2. Not yourself, not someone from another room
  perform pg_temp.act_as(v_players[1]);
  perform pg_temp.expect_error(format('select public.kick_player(%L)', v_players[1]), 'cannot_kick_self', 'host kicks self');
  perform pg_temp.expect_error(format('select public.kick_player(%L)', v_others[2]), 'player_not_found', 'kick from another room');
  perform pg_temp.must((select count(*) from public.players where room_id = v_other) = 3, 'the other room is untouched');
  return next 'PASS not yourself, not a player of another room';

  -- 3. The host kicks P4: P4 is gone, the others and the host stay
  perform public.kick_player(v_players[4]);
  perform pg_temp.must(not exists (select 1 from public.players where id = v_players[4]), 'P4 is out');
  perform pg_temp.must((select count(*) from public.players where room_id = v_room) = 3, '3 players left');
  perform pg_temp.must((select host_player_id from public.rooms where id = v_room) = v_players[1], 'host unchanged');
  return next 'PASS the host removes a player, everyone else stays';

  -- 4. Not during a game
  perform public.start_game(5);
  perform pg_temp.expect_error(format('select public.kick_player(%L)', v_players[3]), 'wrong_phase', 'kick during a game');
  return next 'PASS nobody can be kicked during a game';

  perform pg_temp.drop_room(v_room, v_players);
  perform pg_temp.drop_room(v_other, v_others);
end;
$$;

select * from pg_temp.test_kick();
