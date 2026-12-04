-- supabase/tests/scoring.sql
-- Tests for private.begin_results (scoring). Run the WHOLE file in the
-- Supabase SQL Editor. Each case builds a fake room with 4 players,
-- scores one round, checks the scores, and deletes its test data.
-- A failing case stops everything with an error, and Postgres then undoes
-- all of the test's changes automatically.
--
-- p_votes[i] = which player's card player i voted for (0 = did not vote).
-- p_expected[i] = player i's score after the round.

create or replace function pg_temp.run_case(p_name text, p_code text, p_votes int[], p_expected int[])
returns text
language plpgsql
as $$
declare
  v_room    uuid;
  v_players uuid[] := array[]::uuid[];
  v_subs    uuid[] := array[]::uuid[];
  v_cards   bigint[];
  v_id      uuid;
  v_scores  int[];
  v_phase   text;
begin
  select array_agg(id order by id) into v_cards
  from (select id from public.meme_cards order by id limit 4) c;

  -- 4 fake users -> 1 room -> 4 players
  for i in 1..4 loop
    v_id := gen_random_uuid();
    insert into auth.users (id) values (v_id);
    v_players := v_players || v_id;
  end loop;

  insert into public.rooms (code, host_player_id, phase, round_number)
  values (p_code, v_players[1], 'vote', 1)
  returning id into v_room;

  for i in 1..4 loop
    insert into public.players (id, room_id, nickname) values (v_players[i], v_room, 'P' || i);
  end loop;

  -- every player submits one card
  for i in 1..4 loop
    insert into public.submissions (room_id, round_number, player_id, card_id)
    values (v_room, 1, v_players[i], v_cards[i])
    returning id into v_id;
    v_subs := v_subs || v_id;
  end loop;

  -- votes
  for i in 1..4 loop
    if p_votes[i] > 0 then
      insert into public.votes (room_id, round_number, voter_id, submission_id)
      values (v_room, 1, v_players[i], v_subs[p_votes[i]]);
    end if;
  end loop;

  -- the code under test
  perform private.begin_results(v_room, 1);

  select array_agg(score order by nickname) into v_scores
  from public.players where room_id = v_room;
  select phase into v_phase from public.rooms where id = v_room;

  -- clean up (players, submissions, votes go with the room via cascade)
  delete from public.rooms where id = v_room;
  delete from auth.users where id = any (v_players);

  if v_scores is distinct from p_expected then
    raise exception 'FAIL %: expected scores %, got %', p_name, p_expected, v_scores;
  end if;
  if v_phase <> 'results' then
    raise exception 'FAIL %: expected phase results, got %', p_name, v_phase;
  end if;

  return 'PASS ' || p_name;
end;
$$;

select pg_temp.run_case('one clear winner',     'TSTAA', array[3, 3, 1, 3], array[1, 0, 4, 0])
union all
select pg_temp.run_case('two-way tie',          'TSTBB', array[2, 1, 1, 2], array[3, 3, 0, 0])
union all
select pg_temp.run_case('three-way tie at 1',   'TSTCC', array[2, 3, 1, 0], array[2, 2, 2, 0])
union all
select pg_temp.run_case('nobody voted',         'TSTDD', array[0, 0, 0, 0], array[0, 0, 0, 0]);
