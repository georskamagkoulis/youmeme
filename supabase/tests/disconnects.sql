-- supabase/tests/disconnects.sql
-- Tests heartbeats, inactive players, host hand-over, pause and resume.
-- Run the WHOLE file in the Supabase SQL Editor. The fake room is deleted at
-- the end. If a check fails, everything stops with an error and Postgres
-- undoes all the test's changes automatically.
--
-- Tricks used:
--   * act_as() sets the JWT claim, so auth.uid() returns that fake player.
--   * go_offline() pretends a player's last heartbeat was a minute ago
--     (inside one transaction now() never moves, so we cannot just wait).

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

create or replace function pg_temp.go_offline(p_user uuid)
returns void
language sql
as $$
  insert into public.player_presence (player_id, last_seen_at)
  values (p_user, now() - interval '1 minute')
  on conflict (player_id) do update set last_seen_at = excluded.last_seen_at;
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

-- Plays one card from the given player's hand.
create or replace function pg_temp.play_card(p_user uuid, p_room uuid)
returns void
language plpgsql
as $$
declare
  v_card bigint;
begin
  select card_id into v_card from public.hands
  where room_id = p_room and player_id = p_user and not used
  limit 1;
  perform pg_temp.act_as(p_user);
  perform public.submit_card(v_card);
end;
$$;

create or replace function pg_temp.test_disconnects()
returns setof text
language plpgsql
as $$
declare
  v_room    uuid;
  v_players uuid[] := array[]::uuid[];
  v_id      uuid;
  v_sub     uuid;
  r         public.rooms%rowtype;
begin
  -- 4 fake users -> 1 room (player 1 = host)
  for i in 1..4 loop
    v_id := gen_random_uuid();
    insert into auth.users (id) values (v_id);
    v_players := v_players || v_id;
  end loop;
  insert into public.rooms (code, host_player_id) values ('TSTPP', v_players[1]) returning id into v_room;
  for i in 1..4 loop
    insert into public.players (id, room_id, nickname) values (v_players[i], v_room, 'P' || i);
  end loop;

  perform pg_temp.act_as(v_players[1]);
  perform public.start_game(5);

  -- P1, P2, P3 send a card. P4 does not, and then disappears.
  perform pg_temp.play_card(v_players[1], v_room);
  perform pg_temp.play_card(v_players[2], v_room);
  perform pg_temp.play_card(v_players[3], v_room);
  select * into r from public.rooms where id = v_room;
  perform pg_temp.must(r.phase = 'choose', 'still waiting for P4');

  perform pg_temp.go_offline(v_players[4]);
  perform pg_temp.act_as(v_players[1]);
  perform public.heartbeat();

  perform pg_temp.must(
    not (select is_active from public.players where id = v_players[4]),
    'P4 is inactive after missing heartbeats');
  return next 'PASS a player without heartbeats becomes inactive (not removed)';

  select * into r from public.rooms where id = v_room;
  perform pg_temp.must(r.phase = 'vote', 'everyone ACTIVE sent a card -> vote');
  return next 'PASS the game stops waiting for a player who left';

  -- The host disappears too: only P2 and P3 are left.
  perform pg_temp.go_offline(v_players[1]);
  perform pg_temp.act_as(v_players[2]);
  perform public.heartbeat();

  select * into r from public.rooms where id = v_room;
  perform pg_temp.must(
    r.host_player_id <> v_players[1]
    and (select is_active from public.players where id = r.host_player_id),
    'host role moved to an active player');
  return next 'PASS host role moves to an active player';

  perform pg_temp.must(
    r.paused_seconds = 30 and r.phase_ends_at is null,
    format('paused with 30s left (got paused_seconds=%s)', r.paused_seconds));
  return next 'PASS fewer than 3 active players -> game paused, timer frozen';

  select id into v_sub from public.submissions
  where room_id = v_room and player_id <> v_players[2]
  limit 1;
  perform pg_temp.expect_error(format('select public.cast_vote(%L)', v_sub), 'paused', 'no votes while paused');
  perform pg_temp.must(not public.advance_if_expired(), 'timer cannot expire while paused');
  return next 'PASS no moves while paused';

  -- P4 comes back (e.g. unlocked the phone): 3 active again.
  perform pg_temp.act_as(v_players[4]);
  perform public.heartbeat();

  select * into r from public.rooms where id = v_room;
  perform pg_temp.must(
    (select is_active from public.players where id = v_players[4])
    and r.paused_seconds is null
    and r.phase = 'vote'
    and r.phase_ends_at = now() + interval '30 seconds',
    'resumed in vote with the same 30 seconds');
  return next 'PASS a returning player resumes the game with the time that was left';

  delete from public.rooms where id = v_room;
  delete from auth.users where id = any (v_players);
end;
$$;

-- A paused game must not trap anyone: players can leave, the host can end it.
create or replace function pg_temp.test_paused_exit()
returns setof text
language plpgsql
as $$
declare
  v_room    uuid;
  v_players uuid[] := array[]::uuid[];
  v_id      uuid;
  r         public.rooms%rowtype;
begin
  for i in 1..3 loop
    v_id := gen_random_uuid();
    insert into auth.users (id) values (v_id);
    v_players := v_players || v_id;
  end loop;
  insert into public.rooms (code, host_player_id) values ('TSTPX', v_players[1]) returning id into v_room;
  for i in 1..3 loop
    insert into public.players (id, room_id, nickname) values (v_players[i], v_room, 'P' || i);
  end loop;

  perform pg_temp.act_as(v_players[1]);
  perform public.start_game(5);

  -- P3 disappears for good -> paused
  perform pg_temp.go_offline(v_players[3]);
  perform public.heartbeat();
  select * into r from public.rooms where id = v_room;
  perform pg_temp.must(r.paused_seconds is not null, 'paused with 2 players');

  -- a non-host cannot end it, but can leave
  perform pg_temp.act_as(v_players[2]);
  perform pg_temp.expect_error('select public.end_paused_game()', 'not_host', 'non-host cannot end the game');
  perform public.leave_room();
  perform pg_temp.must(not exists (select 1 from public.players where id = v_players[2]), 'P2 left the paused game');
  return next 'PASS a player can leave a paused game';

  -- the host ends it -> finished, final scores visible
  perform pg_temp.act_as(v_players[1]);
  perform public.end_paused_game();
  select * into r from public.rooms where id = v_room;
  perform pg_temp.must(r.phase = 'finished' and r.paused_seconds is null and r.phase_ends_at is null,
    'host ended the paused game -> finished');
  return next 'PASS the host can end a paused game';

  delete from public.rooms where id = v_room;
  delete from auth.users where id = any (v_players);
end;
$$;

select * from pg_temp.test_disconnects()
union all
select * from pg_temp.test_paused_exit();
