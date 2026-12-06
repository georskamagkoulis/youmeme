-- supabase/tests/leave.sql
-- Tests leaving a running game (migration 013):
--   * a player can leave mid-game; their hand and submission are gone,
--   * if everyone still in the room has played, the game moves on at once,
--   * the host leaving hands the role over; fewer than 3 left = pause,
--   * the last player out deletes the room.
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

-- p_user plays the first unused card of their hand.
create or replace function pg_temp.play_any_card(p_room uuid, p_user uuid)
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

create or replace function pg_temp.test_leave()
returns setof text
language plpgsql
as $$
declare
  v_room    uuid;
  v_players uuid[];
  v_r       public.rooms%rowtype;
begin
  select o_room, o_players into v_room, v_players from pg_temp.make_room('TSTLV', 5);
  perform pg_temp.act_as(v_players[1]);
  perform public.start_game(5);

  -- 1. P5 plays a card, then leaves in the middle of the choose phase.
  perform pg_temp.play_any_card(v_room, v_players[5]);
  perform pg_temp.act_as(v_players[5]);
  perform public.leave_room();

  perform pg_temp.must(not exists (select 1 from public.players where id = v_players[5]), 'P5 is out of the room');
  perform pg_temp.must(not exists (select 1 from public.hands where player_id = v_players[5]), 'P5''s hand is gone');
  perform pg_temp.must(not exists (select 1 from public.submissions where player_id = v_players[5]), 'P5''s card of this round is gone');
  select * into v_r from public.rooms where id = v_room;
  perform pg_temp.must(v_r.phase = 'choose' and v_r.paused_seconds is null, 'game goes on with 4 players');
  return next 'PASS a player can leave a running game, their cards go with them';

  -- 2. P1-P3 play; P4 leaves without playing -> everyone left has played -> vote.
  perform pg_temp.play_any_card(v_room, v_players[1]);
  perform pg_temp.play_any_card(v_room, v_players[2]);
  perform pg_temp.play_any_card(v_room, v_players[3]);
  perform pg_temp.act_as(v_players[4]);
  perform public.leave_room();
  select * into v_r from public.rooms where id = v_room;
  perform pg_temp.must(v_r.phase = 'vote', format('no waiting for a player who left (phase %s)', v_r.phase));
  return next 'PASS the game does not wait for a player who left';

  -- 3. The host leaves: P2 or P3 becomes host (test players all join at the
  --    same instant, so which one is random), only 2 left -> paused.
  perform pg_temp.act_as(v_players[1]);
  perform public.leave_room();
  select * into v_r from public.rooms where id = v_room;
  perform pg_temp.must(v_r.host_player_id in (v_players[2], v_players[3]), 'host role moved to a player still in the room');
  perform pg_temp.must(v_r.paused_seconds is not null, 'fewer than 3 players -> paused');
  return next 'PASS host leaving hands over the role, fewer than 3 = pause';

  -- 4. The last two leave: the room is deleted.
  perform pg_temp.act_as(v_players[3]);
  perform public.leave_room();
  perform pg_temp.act_as(v_players[2]);
  perform public.leave_room();
  perform pg_temp.must(not exists (select 1 from public.rooms where id = v_room), 'empty room is deleted');
  return next 'PASS the last player out deletes the room';

  perform pg_temp.drop_room(v_room, v_players);
end;
$$;

select * from pg_temp.test_leave();
