-- supabase/tests/rounds.sql
-- Tests whole games through the same public RPCs the app calls:
-- start_game -> rounds (advance_if_expired / next_round) -> finished -> play_again.
-- Run the WHOLE file in the Supabase SQL Editor. Fake rooms are deleted at the
-- end. If a check fails, everything stops with an error and Postgres undoes
-- all the test's changes automatically.
--
-- Tricks used:
--   * act_as() sets the same JWT claim Supabase sets for real requests,
--     so auth.uid() returns that fake player.
--   * expire() moves the room's timer into the past instead of waiting.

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

-- Creates n fake users + a room (player 1 = host). Returns the player ids.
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
  delete from public.rooms where id = p_room;  -- cascades to players, hands, submissions, votes, situations
  delete from auth.users where id = any (p_players);
$$;

-- Runs fn and checks that it fails with exactly the expected error code.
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

-- ---------------------------------------------------------------------------
-- Test 1: 3 players, 5 rounds, the normal path
-- ---------------------------------------------------------------------------
create or replace function pg_temp.test_normal_game()
returns setof text
language plpgsql
as $$
declare
  v_room    uuid;
  v_players uuid[];
  v_phase   text;
  v_round   int;
  v_ok      boolean;
begin
  select o_room, o_players into v_room, v_players from pg_temp.make_room('TSTRR', 3);

  perform pg_temp.act_as(v_players[1]);
  perform public.start_game(5);
  select phase, round_number into v_phase, v_round from public.rooms where id = v_room;
  perform pg_temp.must(v_phase = 'choose' and v_round = 1, 'start_game -> choose, round 1');
  return next 'PASS start_game moves to choose, round 1';

  -- From here a NON-host drives the timers, like any phone would.
  perform pg_temp.act_as(v_players[2]);

  for r in 1..5 loop
    select bool_and(n = 7) into v_ok
    from (
      select count(h.card_id) filter (where not h.used) as n
      from public.players p
      left join public.hands h on h.player_id = p.id and h.room_id = v_room
      where p.room_id = v_room
      group by p.id
    ) per_player;
    perform pg_temp.must(v_ok, format('round %s: every hand has 7 unused cards', r));

    -- choose -> vote (nobody sent a card: random cards), vote -> results (no votes)
    perform pg_temp.expire(v_room);
    perform pg_temp.must(public.advance_if_expired(), format('round %s: choose -> vote', r));
    perform pg_temp.expire(v_room);
    perform pg_temp.must(public.advance_if_expired(), format('round %s: vote -> results', r));

    if r = 1 then
      -- results timer still running: nothing happens
      perform pg_temp.must(not public.advance_if_expired(), 'advance_if_expired before 8s does nothing');
      perform pg_temp.expect_error('select public.next_round()', 'not_host', 'non-host cannot skip results');
      -- the host can skip the wait
      perform pg_temp.act_as(v_players[1]);
      perform public.next_round();
      perform pg_temp.act_as(v_players[2]);
    else
      perform pg_temp.expire(v_room);
      perform pg_temp.must(public.advance_if_expired(), format('round %s: results -> next', r));
    end if;
  end loop;
  return next 'PASS hands are refilled to 7 every round';
  return next 'PASS only the host can skip results, and only the timer moves on early';

  select count(distinct situation_id) = 5 and count(*) = 5 into v_ok
  from public.room_situations where room_id = v_room;
  perform pg_temp.must(v_ok, '5 rounds used 5 different situations');
  return next 'PASS no situation repeats in a game';

  select phase into v_phase from public.rooms where id = v_room;
  perform pg_temp.must(v_phase = 'finished', 'after the last round the room is finished');
  return next 'PASS last round -> finished';

  perform pg_temp.expect_error('select public.play_again()', 'not_host', 'non-host cannot play again');
  return next 'PASS only the host can play again';

  perform pg_temp.act_as(v_players[1]);
  perform public.play_again();

  select phase = 'lobby' and round_number = 0 and current_situation_id is null into v_ok
  from public.rooms where id = v_room;
  perform pg_temp.must(v_ok, 'play_again -> lobby, round 0');
  perform pg_temp.must(
    not exists (select 1 from public.hands               where room_id = v_room)
    and not exists (select 1 from public.submissions     where room_id = v_room)
    and not exists (select 1 from public.votes           where room_id = v_room)
    and not exists (select 1 from public.room_situations where room_id = v_room)
    and not exists (select 1 from public.players where room_id = v_room and score <> 0),
    'play_again clears hands, submissions, votes, situations and scores');
  return next 'PASS play again clears the last game';

  perform public.start_game(5);
  select phase into v_phase from public.rooms where id = v_room;
  perform pg_temp.must(v_phase = 'choose', 'second game starts');
  return next 'PASS a second game starts in the same room';

  perform pg_temp.drop_room(v_room, v_players);
end;
$$;

-- ---------------------------------------------------------------------------
-- Test 2: 8 players, 10 rounds. The deck may run out before round 10;
-- the game must still reach "finished" instead of getting stuck.
-- ---------------------------------------------------------------------------
create or replace function pg_temp.test_small_deck()
returns setof text
language plpgsql
as $$
declare
  v_room    uuid;
  v_players uuid[];
  v_phase   text;
  v_round   int;
  v_steps   int := 0;
begin
  select o_room, o_players into v_room, v_players from pg_temp.make_room('TSTDK', 8);

  perform pg_temp.act_as(v_players[1]);
  perform public.start_game(10);

  loop
    select phase into v_phase from public.rooms where id = v_room;
    exit when v_phase = 'finished';
    v_steps := v_steps + 1;
    perform pg_temp.must(v_steps <= 30, 'game with 8 players ends within 10 rounds');
    perform pg_temp.expire(v_room);
    perform pg_temp.must(public.advance_if_expired(), format('step %s (%s) moves on', v_steps, v_phase));
  end loop;

  select round_number into v_round from public.rooms where id = v_room;
  return next format('PASS 8 players, 10 rounds: game ends cleanly after round %s', v_round);

  perform pg_temp.drop_room(v_room, v_players);
end;
$$;

select * from pg_temp.test_normal_game()
union all
select * from pg_temp.test_small_deck();
