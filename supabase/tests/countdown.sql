-- supabase/tests/countdown.sql
-- Tests the start countdown (migration 016):
--   * round 1 gets 48 seconds (45 to choose + 3 for "3, 2, 1"),
--   * round 2 and later still get 45 seconds.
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

-- Seconds from now until the room's timer ends (now() is fixed inside one transaction).
create or replace function pg_temp.seconds_left(p_room uuid)
returns int
language sql
as $$
  select extract(epoch from (phase_ends_at - now()))::int from public.rooms where id = p_room;
$$;

create or replace function pg_temp.test_countdown()
returns setof text
language plpgsql
as $$
declare
  v_room    uuid;
  v_players uuid[];
  v_left    int;
  v_r       public.rooms%rowtype;
begin
  select o_room, o_players into v_room, v_players from pg_temp.make_room('TSTCD', 3);
  perform pg_temp.act_as(v_players[1]);
  perform public.start_game(5);

  v_left := pg_temp.seconds_left(v_room);
  perform pg_temp.must(v_left = 48, format('round 1 gets 48 seconds (got %s)', v_left));
  return next 'PASS round 1 = 45 seconds + 3 for the countdown';

  -- choose -> vote -> results -> choose (round 2), each time the timer runs out
  perform pg_temp.expire(v_room);
  perform public.advance_if_expired();
  perform pg_temp.expire(v_room);
  perform public.advance_if_expired();
  perform pg_temp.expire(v_room);
  perform public.advance_if_expired();

  select * into v_r from public.rooms where id = v_room;
  perform pg_temp.must(v_r.phase = 'choose' and v_r.round_number = 2, format('now in round 2 choose (got %s round %s)', v_r.phase, v_r.round_number));
  v_left := pg_temp.seconds_left(v_room);
  perform pg_temp.must(v_left = 45, format('round 2 gets 45 seconds (got %s)', v_left));
  return next 'PASS later rounds keep 45 seconds';

  perform pg_temp.drop_room(v_room, v_players);
end;
$$;

select * from pg_temp.test_countdown();
