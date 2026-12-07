-- supabase/tests/vote_options.sql
-- Tests migration 018:
--   * clients cannot read public.submissions any more,
--   * vote_options() returns this round's cards only in vote/results, only to
--     members, never with the owner, in the same order every time,
--   * nicknames lose invisible characters.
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

create or replace function pg_temp.test_vote_options()
returns setof text
language plpgsql
as $$
declare
  v_room     uuid;
  v_players  uuid[];
  v_stranger uuid := gen_random_uuid();
  v_first    text;
  v_second   text;
  v_count    int;
begin
  -- 1. The table itself is closed to clients.
  perform pg_temp.must(not has_table_privilege('authenticated', 'public.submissions', 'select'), 'authenticated cannot select submissions');
  perform pg_temp.must(not has_table_privilege('anon', 'public.submissions', 'select'), 'anon cannot select submissions');
  perform pg_temp.must(not has_function_privilege('anon', 'public.vote_options()', 'execute'), 'anon cannot call vote_options');
  return next 'PASS clients cannot read the submissions table';

  -- 2. Not during the choose phase.
  select o_room, o_players into v_room, v_players from pg_temp.make_room('TSTVQ', 3);
  perform pg_temp.act_as(v_players[1]);
  perform public.start_game(5);
  perform pg_temp.expect_error('select * from public.vote_options()', 'wrong_phase', 'cards visible while choosing');
  return next 'PASS no cards while players are still choosing';

  -- 3. In the vote phase: 3 cards, the same order twice, no owner column.
  perform pg_temp.play_any_card(v_room, v_players[1]);
  perform pg_temp.play_any_card(v_room, v_players[2]);
  perform pg_temp.play_any_card(v_room, v_players[3]); -- the last one moves the room to vote
  perform pg_temp.must((select phase from public.rooms where id = v_room) = 'vote', 'room is in vote');

  perform pg_temp.act_as(v_players[2]);
  select count(*) into v_count from public.vote_options();
  perform pg_temp.must(v_count = 3, format('3 cards in vote (got %s)', v_count));
  select string_agg(submission_id::text, ',') into v_first from public.vote_options();
  select string_agg(submission_id::text, ',') into v_second from public.vote_options();
  perform pg_temp.must(v_first = v_second, 'same order on every call');
  perform pg_temp.must(
    not exists (
      select 1 from information_schema.routines r
      join information_schema.parameters p on p.specific_name = r.specific_name
      where r.routine_schema = 'public' and r.routine_name = 'vote_options' and p.parameter_name ilike '%player%'
    ),
    'no owner column in vote_options');
  return next 'PASS vote phase: every card, stable order, no owner';

  -- 4. Someone who is not in the room gets nothing.
  insert into auth.users (id) values (v_stranger);
  perform pg_temp.act_as(v_stranger);
  perform pg_temp.expect_error('select * from public.vote_options()', 'room_not_found', 'stranger sees cards');
  delete from auth.users where id = v_stranger;
  return next 'PASS a stranger cannot see the cards';

  perform pg_temp.drop_room(v_room, v_players);

  -- 5. Nicknames: invisible characters are removed, so a look-alike is the same name.
  perform pg_temp.must(private.clean_nickname('Μα' || chr(8203) || 'ρία') = 'Μαρία', 'zero-width space removed');
  perform pg_temp.must(private.clean_nickname(chr(8238) || 'Άκης') = 'Άκης', 'right-to-left override removed');
  perform pg_temp.must(private.clean_nickname('  Νίκος' || chr(9) || 'Π  ') = 'Νίκος Π', 'tab becomes a space, ends trimmed');
  perform pg_temp.expect_error(format('select private.clean_nickname(%L)', chr(8203) || chr(8203)), 'invalid_nickname', 'only invisible characters');
  return next 'PASS nicknames lose invisible characters';
end;
$$;

select * from pg_temp.test_vote_options();
