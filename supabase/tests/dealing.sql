-- supabase/tests/dealing.sql
-- Tests the dealing rule of migration 010:
--   * every hand has 7 unused cards at the start of each round,
--   * a player never gets the same card twice in a game,
--   * a card is never in two hands at the same time,
--   * another player MAY get a card someone else already played,
--   * with many players the game lasts much longer than with the old rule,
--   * only image cards are dealt (011).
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

-- Creates n fake users + a room (player 1 = host).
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

-- The three rules every hand must follow at the start of a round.
create or replace function pg_temp.check_hands(p_room uuid, p_label text)
returns void
language plpgsql
as $$
declare
  v_ok boolean;
begin
  -- every active player holds exactly 7 unused cards
  select coalesce(bool_and(n = 7), false) into v_ok
  from (
    select count(h.card_id) filter (where not h.used) as n
    from public.players p
    left join public.hands h on h.player_id = p.id and h.room_id = p_room
    where p.room_id = p_room and p.is_active
    group by p.id
  ) per_player;
  perform pg_temp.must(v_ok, p_label || ': every hand has 7 unused cards');

  -- nobody got the same card twice
  perform pg_temp.must(not exists (
    select 1 from public.hands where room_id = p_room
    group by player_id, card_id having count(*) > 1
  ), p_label || ': no player got the same card twice');

  -- no card is in two hands right now
  perform pg_temp.must(not exists (
    select 1 from public.hands where room_id = p_room and not used
    group by card_id having count(*) > 1
  ), p_label || ': no card is in two hands at once');
end;
$$;

-- ---------------------------------------------------------------------------
-- Test 1: 3 players, 7 rounds, the normal path
-- ---------------------------------------------------------------------------
create or replace function pg_temp.test_three_players()
returns setof text
language plpgsql
as $$
declare
  v_room    uuid;
  v_players uuid[];
  v_phase   text;
begin
  select o_room, o_players into v_room, v_players from pg_temp.make_room('TSTDL', 3);

  perform pg_temp.act_as(v_players[1]);
  perform public.start_game(7);

  for r in 1..7 loop
    perform pg_temp.check_hands(v_room, format('round %s', r));
    -- choose -> vote (random cards), vote -> results, results -> next round
    perform pg_temp.expire(v_room);
    perform pg_temp.must(public.advance_if_expired(), format('round %s: choose -> vote', r));
    perform pg_temp.expire(v_room);
    perform pg_temp.must(public.advance_if_expired(), format('round %s: vote -> results', r));
    perform pg_temp.expire(v_room);
    perform pg_temp.must(public.advance_if_expired(), format('round %s: results -> next', r));
  end loop;

  select phase into v_phase from public.rooms where id = v_room;
  perform pg_temp.must(v_phase = 'finished', '3 players play all 7 rounds');

  perform pg_temp.must(not exists (
    select 1 from public.hands h join public.meme_cards m on m.id = h.card_id
    where h.room_id = v_room and m.image_url is null
  ), 'only image cards are dealt');
  return next 'PASS only image cards are dealt';
  return next 'PASS 3 players, 7 rounds: 7 cards each round, no repeats, never in two hands';

  perform pg_temp.drop_room(v_room, v_players);
end;
$$;

-- ---------------------------------------------------------------------------
-- Test 2: 8 players, 10 rounds. Worst case, refilling for round r needs
-- r + 55 cards (49 in the other hands + this player's r + 5 old cards + 1 new).
-- So the game must reach at least round (deck size - 55).
-- With the old rule (each card once per room) 60 cards ended it after round 1.
-- ---------------------------------------------------------------------------
create or replace function pg_temp.test_eight_players()
returns setof text
language plpgsql
as $$
declare
  v_room    uuid;
  v_players uuid[];
  v_phase   text;
  v_round   int;
  v_last    int := 0;
  v_deck    int;
  v_shared  int;
  v_steps   int := 0;
begin
  -- Only image cards are dealt since 011.
  select count(*) into v_deck from public.meme_cards where image_url is not null;
  perform pg_temp.must(v_deck >= 56, format('8 players need at least 56 cards to start (deck %s)', v_deck));
  select o_room, o_players into v_room, v_players from pg_temp.make_room('TSTDM', 8);

  perform pg_temp.act_as(v_players[1]);
  perform public.start_game(10);

  loop
    select phase, round_number into v_phase, v_round from public.rooms where id = v_room;
    exit when v_phase = 'finished';

    if v_phase = 'choose' and v_round <> v_last then
      perform pg_temp.check_hands(v_room, format('8 players, round %s', v_round));
      v_last := v_round;
    end if;

    v_steps := v_steps + 1;
    perform pg_temp.must(v_steps <= 30, '8 players: game ends within 10 rounds');
    perform pg_temp.expire(v_room);
    perform pg_temp.must(public.advance_if_expired(), format('step %s (%s) moves on', v_steps, v_phase));
  end loop;

  select round_number into v_round from public.rooms where id = v_room;
  perform pg_temp.must(v_round >= least(10, v_deck - 55),
    format('8 players reach round %s (deck %s), got %s', least(10, v_deck - 55), v_deck, v_round));

  select count(*) into v_shared
  from (
    select card_id from public.hands where room_id = v_room
    group by card_id having count(distinct player_id) > 1
  ) s;

  -- More hand rows than cards in the deck => some card MUST have gone to two players.
  if (select count(*) from public.hands where room_id = v_room) > v_deck then
    perform pg_temp.must(v_shared > 0, 'a played card was dealt to another player');
  end if;

  return next format('PASS 8 players, 10 rounds, deck %s: game reached round %s', v_deck, v_round);
  return next format('PASS %s cards went to a second player after being played', v_shared);

  perform pg_temp.drop_room(v_room, v_players);
end;
$$;

select * from pg_temp.test_three_players()
union all
select * from pg_temp.test_eight_players();
