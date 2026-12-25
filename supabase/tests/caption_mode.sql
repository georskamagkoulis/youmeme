-- supabase/tests/caption_mode.sql
-- Tests the caption mode (migration 023):
--   * the host picks the mode in the lobby; old 3-argument calls keep it,
--   * a round has a meme, no situation and no hands; memes do not repeat,
--   * captions are cleaned and checked, one per player, hidden until the vote,
--   * scoring works, a missing caption gets no random entry,
--   * fewer than 2 captions skip the vote, and classic still works afterwards.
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

create or replace function pg_temp.expire(p_room uuid)
returns void
language sql
as $$
  update public.rooms set phase_ends_at = now() - interval '1 second' where id = p_room;
$$;

create or replace function pg_temp.write_as(p_user uuid, p_text text)
returns void
language plpgsql
as $$
begin
  perform pg_temp.act_as(p_user);
  perform public.submit_caption(p_text);
end;
$$;

create or replace function pg_temp.test_caption_mode()
returns setof text
language plpgsql
as $$
declare
  v_room    uuid;
  p         uuid[];
  r         public.rooms%rowtype;
  v_memes   bigint[] := array[]::bigint[];
  v_sub     uuid;
  v_count   int;
  v_seconds int;
  v_images  int;
begin
  select o_room, o_players into v_room, p from pg_temp.make_room('TSTCM', 3);

  -- 1. Settings
  perform pg_temp.act_as(p[2]);
  perform pg_temp.expect_error($q$select public.update_settings(5, array['general'], 8, 'caption')$q$, 'not_host', 'non-host changes mode');
  perform pg_temp.act_as(p[1]);
  perform pg_temp.expect_error($q$select public.update_settings(5, array['general'], 8, 'nope')$q$, 'invalid_mode', 'unknown mode');
  perform public.update_settings(5, array['general'], 8, 'caption');
  perform public.update_settings(5, array['general'], 8);
  select * into r from public.rooms where id = v_room;
  perform pg_temp.must(r.game_mode = 'caption', 'mode saved, and kept by a 3-argument call');
  return next 'PASS only the host picks the mode';

  -- 2. Start
  perform public.start_game(5);
  select * into r from public.rooms where id = v_room;
  v_seconds := round(extract(epoch from r.phase_ends_at - now()));
  perform pg_temp.must(r.phase = 'choose' and r.current_meme_id is not null and r.current_situation_id is null, 'meme, no situation');
  perform pg_temp.must(v_seconds = 63, format('63 seconds in round 1 (got %s)', v_seconds));
  perform pg_temp.must(not exists (select 1 from public.hands where room_id = v_room), 'no hands');
  v_memes := v_memes || r.current_meme_id;
  return next 'PASS a caption round has a meme and 60+3 seconds';

  -- 3. Bad captions
  perform pg_temp.expect_error($q$select public.submit_caption('   ')$q$, 'invalid_caption', 'spaces only');
  perform pg_temp.expect_error($q$select public.submit_caption(null)$q$, 'invalid_caption', 'null');
  perform pg_temp.expect_error(format('select public.submit_caption(%L)', chr(8203) || chr(8205)), 'invalid_caption', 'invisible only');
  perform pg_temp.expect_error(format('select public.submit_caption(%L)', chr(12644) || chr(10240) || chr(160)), 'invalid_caption', 'blank-looking characters only');
  perform pg_temp.expect_error(format('select public.submit_caption(%L)', repeat('α', 81)), 'invalid_caption', '81 characters');
  perform pg_temp.expect_error(format('select public.submit_card(%s)', r.current_meme_id), 'card_not_in_hand', 'playing a card in caption mode');
  perform pg_temp.must(private.clean_caption(repeat('α', 80)) = repeat('α', 80), '80 characters are fine');
  perform pg_temp.must(private.clean_caption('  Όταν' || chr(10) || ' λες "5 λεπτά"  ') = 'Όταν λες "5 λεπτά"', 'newline becomes a space');
  perform pg_temp.must(private.clean_caption('α' || chr(8238) || 'β') = 'αβ', 'direction override removed');
  perform pg_temp.must(private.clean_caption(chr(128104) || chr(8205) || chr(128105)) = chr(128104) || chr(8205) || chr(128105), 'joined emoji kept');
  perform pg_temp.must(private.clean_caption(chr(10084) || chr(65039)) = chr(10084) || chr(65039), 'heart emoji kept');
  return next 'PASS captions are cleaned and checked';

  -- 4. Secret until the vote
  perform pg_temp.write_as(p[1], 'Πρώτη');
  perform pg_temp.expect_error($q$select public.submit_caption('ξανά')$q$, 'already_submitted', 'second caption');
  perform pg_temp.must((select text from public.my_submission()) = 'Πρώτη', 'I see my own caption');
  perform pg_temp.act_as(p[2]);
  perform pg_temp.must(not exists (select 1 from public.my_submission()), 'others do not see it in my_submission');
  perform pg_temp.expect_error('select * from public.vote_options()', 'wrong_phase', 'captions visible while writing');
  perform pg_temp.must(not has_column_privilege('authenticated', 'public.submissions', 'caption', 'select'), 'no direct read of captions');
  perform pg_temp.must(not has_table_privilege('authenticated', 'public.room_memes', 'select'), 'no direct read of room_memes');
  perform pg_temp.must(not has_function_privilege('anon', 'public.submit_caption(text)', 'execute'), 'anon cannot submit');
  return next 'PASS captions are hidden until the vote';

  -- 5. Vote and scoring: P1 gets 2 votes (+1 bonus), P2 gets 1
  perform pg_temp.write_as(p[2], 'Δεύτερη');
  perform pg_temp.write_as(p[3], 'Τρίτη');
  perform pg_temp.must((select phase from public.rooms where id = v_room) = 'vote', 'all wrote -> vote');
  select count(*) into v_count from public.vote_options() where text in ('Πρώτη', 'Δεύτερη', 'Τρίτη') and image_url is null;
  perform pg_temp.must(v_count = 3, '3 captions to vote on');
  perform pg_temp.expect_error('select * from public.round_results()', 'wrong_phase', 'owners visible while voting');
  select id into v_sub from public.submissions where room_id = v_room and player_id = p[1];
  perform pg_temp.act_as(p[1]);
  perform pg_temp.expect_error(format('select public.cast_vote(%L)', v_sub), 'cannot_vote_own', 'own caption');
  perform pg_temp.act_as(p[2]);
  perform public.cast_vote(v_sub);
  perform pg_temp.act_as(p[3]);
  perform public.cast_vote(v_sub);
  perform pg_temp.act_as(p[1]);
  perform public.cast_vote((select id from public.submissions where room_id = v_room and player_id = p[2]));
  perform pg_temp.must((select array_agg(score order by nickname) from public.players where room_id = v_room) = array[3, 1, 0], 'scores 3, 1, 0');
  perform pg_temp.must((select card_text from public.round_results() where is_winner) = 'Πρώτη', 'winner in round_results');
  return next 'PASS voting and scoring work with captions';

  -- 6. Round 2: one player writes nothing -> 2 entries, still a vote
  perform public.next_round();
  select * into r from public.rooms where id = v_room;
  v_seconds := round(extract(epoch from r.phase_ends_at - now()));
  perform pg_temp.must(r.round_number = 2 and v_seconds = 60, '60 seconds in round 2');
  v_memes := v_memes || r.current_meme_id;
  perform pg_temp.write_as(p[1], 'ίδια');
  perform pg_temp.write_as(p[2], 'ίδια');  -- the same text on purpose
  perform pg_temp.expire(v_room);
  perform pg_temp.must(public.advance_if_expired(), 'timer moves on');
  perform pg_temp.must((select phase from public.rooms where id = v_room) = 'vote', '2 captions -> vote');
  perform pg_temp.must((select count(*) from public.vote_options()) = 2, 'no random entry for the third player');
  perform pg_temp.act_as(p[2]);
  perform pg_temp.must((select array_agg(submission_id) from public.vote_options() where is_mine)
    = (select array_agg(id) from public.submissions where room_id = v_room and round_number = 2 and player_id = p[2]), 'same text: only my own is marked');
  perform pg_temp.act_as(p[3]);
  perform pg_temp.must(not exists (select 1 from public.vote_options() where is_mine), 'wrote nothing: none is mine');
  perform public.cast_vote((select id from public.submissions where room_id = v_room and round_number = 2 and player_id = p[2]));
  perform pg_temp.expire(v_room);
  perform public.advance_if_expired();
  return next 'PASS no caption = no entry, but that player still votes';

  -- 7. Rounds 3 (one caption) and 4, 5 (none): straight to results, no points
  for i in 3..5 loop
    perform pg_temp.act_as(p[1]);
    perform public.next_round();
    v_memes := v_memes || (select current_meme_id from public.rooms where id = v_room);
    select sum(score) into v_count from public.players where room_id = v_room;
    if i = 3 then
      perform public.submit_caption('μόνη');
    end if;
    perform pg_temp.expire(v_room);
    perform public.advance_if_expired();
    perform pg_temp.must((select phase from public.rooms where id = v_room) = 'results', format('round %s skips the vote', i));
    perform pg_temp.must((select sum(score) from public.players where room_id = v_room) = v_count, 'no points');
  end loop;
  perform pg_temp.must((select count(distinct x) from unnest(v_memes) x) = 5, '5 different memes in 5 rounds');
  return next 'PASS fewer than 2 captions skip the vote; memes do not repeat';

  -- 8. The next game continues with unseen memes
  perform public.next_round();
  perform pg_temp.must((select phase from public.rooms where id = v_room) = 'finished', 'finished after round 5');
  perform public.play_again();
  select * into r from public.rooms where id = v_room;
  perform pg_temp.must(r.phase = 'lobby' and r.current_meme_id is null and r.game_mode = 'caption', 'lobby: meme cleared, mode kept');
  select count(*) into v_images from public.meme_cards where image_url is not null;
  for i in 1..(v_images - 5) loop
    v_memes := v_memes || private.pick_meme(v_room);
  end loop;
  perform pg_temp.must((select count(distinct x) from unnest(v_memes) x) = v_images, 'every meme once before any repeat');
  perform pg_temp.must(private.pick_meme(v_room) = v_memes[1], 'then the one shown longest ago');
  return next 'PASS a new game shows memes the room has not seen';

  -- 9. Back to classic
  perform public.update_settings(5, array['general'], 8, 'classic');
  perform public.start_game(5);
  select * into r from public.rooms where id = v_room;
  perform pg_temp.must(r.current_situation_id is not null and r.current_meme_id is null, 'classic: situation, no meme');
  perform pg_temp.must((select count(*) from public.hands where room_id = v_room) = 21, 'classic: 7 cards each');
  perform pg_temp.expect_error($q$select public.submit_caption('γεια')$q$, 'wrong_phase', 'caption in a classic game');
  perform pg_temp.expire(v_room);
  perform public.advance_if_expired();
  perform pg_temp.must((select count(*) from public.vote_options() where image_url is not null) = 3, 'classic: random cards on timeout');
  return next 'PASS classic mode still works in the same room';

  perform pg_temp.drop_room(v_room, p);
end;
$$;

select * from pg_temp.test_caption_mode();
