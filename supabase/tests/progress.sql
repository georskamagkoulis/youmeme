-- supabase/tests/progress.sql
-- Tests round_progress (migration 014):
--   * choose phase: counts who played, out of the connected players,
--   * vote phase: counts who voted,
--   * a disconnected player is not counted (not waited for),
--   * lobby / not in a room: no row.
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

-- p_user votes for the first submission that is not their own.
create or replace function pg_temp.vote_any(p_room uuid, p_user uuid)
returns void
language plpgsql
as $$
declare
  v_sub uuid;
begin
  select s.id into v_sub
  from public.submissions s
  join public.rooms r on r.id = s.room_id and r.round_number = s.round_number
  where s.room_id = p_room and s.player_id <> p_user
  limit 1;
  perform pg_temp.act_as(p_user);
  perform public.cast_vote(v_sub);
end;
$$;

-- round_progress as seen by p_user, as 'done/total' ('none' = no row).
create or replace function pg_temp.progress_of(p_user uuid)
returns text
language plpgsql
as $$
declare
  v_done  int;
  v_total int;
begin
  perform pg_temp.act_as(p_user);
  select done, total into v_done, v_total from public.round_progress();
  if not found then
    return 'none';
  end if;
  return v_done || '/' || v_total;
end;
$$;

create or replace function pg_temp.test_progress()
returns setof text
language plpgsql
as $$
declare
  v_room    uuid;
  v_players uuid[];
  v_got     text;
begin
  select o_room, o_players into v_room, v_players from pg_temp.make_room('TSTPG', 4);

  -- Lobby: nothing to count
  v_got := pg_temp.progress_of(v_players[1]);
  perform pg_temp.must(v_got = 'none', format('lobby gives no row (got %s)', v_got));

  perform pg_temp.act_as(v_players[1]);
  perform public.start_game(5);
  v_got := pg_temp.progress_of(v_players[2]);
  perform pg_temp.must(v_got = '0/4', format('start of choose = 0/4 (got %s)', v_got));
  return next 'PASS lobby = no row, start of a round = 0/4';

  -- Choose: two players play; everyone sees 2/4 (also those who did not play)
  perform pg_temp.play_any_card(v_room, v_players[1]);
  perform pg_temp.play_any_card(v_room, v_players[2]);
  v_got := pg_temp.progress_of(v_players[3]);
  perform pg_temp.must(v_got = '2/4', format('two cards played = 2/4 (got %s)', v_got));
  return next 'PASS choose phase counts who played';

  -- A disconnected player is not counted: P4 goes inactive -> 2/3
  update public.players set is_active = false where id = v_players[4];
  v_got := pg_temp.progress_of(v_players[1]);
  perform pg_temp.must(v_got = '2/3', format('inactive player not counted = 2/3 (got %s)', v_got));
  update public.players set is_active = true where id = v_players[4];
  return next 'PASS disconnected players are not waited for';

  -- Vote: the last two play -> vote phase starts at 0/4, one vote -> 1/4
  perform pg_temp.play_any_card(v_room, v_players[3]);
  perform pg_temp.play_any_card(v_room, v_players[4]);
  perform pg_temp.must((select phase from public.rooms where id = v_room) = 'vote', 'everyone played -> vote');
  v_got := pg_temp.progress_of(v_players[1]);
  perform pg_temp.must(v_got = '0/4', format('start of vote = 0/4 (got %s)', v_got));
  perform pg_temp.vote_any(v_room, v_players[2]);
  v_got := pg_temp.progress_of(v_players[1]);
  perform pg_temp.must(v_got = '1/4', format('one vote = 1/4 (got %s)', v_got));
  return next 'PASS vote phase counts who voted';

  -- Everyone votes -> results phase: nothing to count any more
  perform pg_temp.vote_any(v_room, v_players[1]);
  perform pg_temp.vote_any(v_room, v_players[3]);
  perform pg_temp.vote_any(v_room, v_players[4]);
  perform pg_temp.must((select phase from public.rooms where id = v_room) = 'results', 'everyone voted -> results');
  v_got := pg_temp.progress_of(v_players[1]);
  perform pg_temp.must(v_got = 'none', format('results phase gives no row (got %s)', v_got));
  return next 'PASS results phase = no row';

  -- Not in any room: no row
  perform pg_temp.drop_room(v_room, v_players);
  v_got := pg_temp.progress_of(gen_random_uuid());
  perform pg_temp.must(v_got = 'none', format('not in a room gives no row (got %s)', v_got));
  return next 'PASS not in a room = no row';
end;
$$;

select * from pg_temp.test_progress();
