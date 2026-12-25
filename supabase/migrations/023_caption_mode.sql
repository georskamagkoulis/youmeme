-- 023_caption_mode.sql
-- New game mode "caption" (Λεζάντα): everyone sees the SAME meme and secretly
-- writes a caption; then the room votes for the best one.
--
-- Phases, voting and scoring are shared with the classic mode. Differences:
--   * rooms.game_mode says which mode is played (host, in the lobby);
--   * a round has a meme (rooms.current_meme_id) instead of a situation;
--   * nobody holds cards; a submission is a text (submissions.caption);
--   * writing takes 60 seconds (choosing a card: 45);
--   * no caption in time = no entry in this round (there is nothing to pick at
--     random), but the player still votes;
--   * fewer than 2 captions = nothing to vote on: choose -> results, no points.
--
-- A caption comes back in the same "text" column as a card's text, with no
-- image, and vote_options only GAINS a column (is_mine). So the client that is
-- live today keeps working after this migration.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
alter table public.rooms
  add column game_mode text not null default 'classic'
    check (game_mode in ('classic', 'caption')),
  add column current_meme_id bigint references public.meme_cards (id) on delete set null;

-- A submission is a card OR a caption, never both and never none.
alter table public.submissions
  alter column card_id drop not null,
  add column caption text check (char_length(caption) between 1 and 80),
  add constraint submissions_card_or_caption check ((card_id is null) <> (caption is null));

-- When each meme was last shown in a room. It is never cleared, so a new game
-- in the same room starts with memes the room has not seen yet.
-- Clients never need it: RLS on, no policies (same as room_situations, 008).
create table public.room_memes (
  room_id  uuid   not null references public.rooms (id) on delete cascade,
  card_id  bigint not null references public.meme_cards (id) on delete cascade,
  shown_at timestamptz not null,
  primary key (room_id, card_id)
);

alter table public.room_memes enable row level security;
revoke all on public.room_memes from anon, authenticated;

-- ---------------------------------------------------------------------------
-- private.pick_meme: a random meme the room has not seen; if it has seen them
-- all, the one shown longest ago. With more memes than rounds (88 > 10) a meme
-- never repeats inside a game.
-- ---------------------------------------------------------------------------
create function private.pick_meme(p_room_id uuid)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_meme bigint;
begin
  select m.id into v_meme
  from public.meme_cards m
  left join public.room_memes rm on rm.room_id = p_room_id and rm.card_id = m.id
  where m.image_url is not null
  order by rm.shown_at nulls first, random()
  limit 1;

  if v_meme is null then
    raise exception using errcode = 'P0001', message = 'deck_empty';
  end if;

  -- clock_timestamp() = the real time now (now() is frozen inside a transaction).
  insert into public.room_memes (room_id, card_id, shown_at)
  values (p_room_id, v_meme, clock_timestamp())
  on conflict (room_id, card_id) do update set shown_at = excluded.shown_at;

  return v_meme;
end;
$$;

revoke all on function private.pick_meme(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- private.clean_caption: one line, no control or invisible characters, 1-80.
-- Same idea as clean_nickname (018), but U+200D stays: it joins emoji
-- (for example the family emoji), and so do the emoji variation selectors
-- U+FE00-FE0F. A caption made only of those counts as empty.
-- ---------------------------------------------------------------------------
create function private.clean_caption(p_text text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v text := coalesce(p_text, '');
begin
  v := regexp_replace(v, '[\s\u00A0]+', ' ', 'g');  -- tabs, newlines, no-break space -> space
  v := regexp_replace(v, '[\u0001-\u001F\u007F-\u009F\u00AD\u034F\u061C\u115F\u1160\u2800\u3164\uFFA0\u200B\u200C\u200E\u200F\u202A-\u202E\u2060-\u2069\uFEFF]', '', 'g');
  v := regexp_replace(btrim(v), ' +', ' ', 'g');

  if btrim(regexp_replace(v, '[\u200D\uFE00-\uFE0F]', '', 'g')) = '' or char_length(v) > 80 then
    raise exception using errcode = 'P0001', message = 'invalid_caption';
  end if;
  return v;
end;
$$;

revoke all on function private.clean_caption(text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- public.submit_caption: the caption version of submit_card (009), same checks.
-- (submit_card needs no change: in caption mode nobody has cards in hand.)
-- ---------------------------------------------------------------------------
create function public.submit_caption(p_text text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid     uuid := auth.uid();
  v_room    public.rooms;
  v_missing int;
begin
  v_room := private.lock_my_room(v_uid);

  if v_room.paused_seconds is not null then
    raise exception using errcode = 'P0001', message = 'paused';
  end if;

  if v_room.phase <> 'choose' or v_room.game_mode <> 'caption' then
    raise exception using errcode = 'P0001', message = 'wrong_phase';
  end if;

  if now() > v_room.phase_ends_at then
    raise exception using errcode = 'P0001', message = 'time_up';
  end if;

  if exists (
    select 1 from public.submissions
    where room_id = v_room.id and round_number = v_room.round_number and player_id = v_uid
  ) then
    raise exception using errcode = 'P0001', message = 'already_submitted';
  end if;

  insert into public.submissions (room_id, round_number, player_id, caption)
  values (v_room.id, v_room.round_number, v_uid, private.clean_caption(p_text));

  -- Everyone active has written: no need to wait for the timer.
  select count(*) into v_missing
  from public.players p
  where p.room_id = v_room.id
    and p.is_active
    and not exists (
      select 1 from public.submissions s
      where s.room_id = v_room.id and s.round_number = v_room.round_number and s.player_id = p.id
    );

  if v_missing = 0 then
    perform private.begin_vote(v_room.id, v_room.round_number);
  end if;
end;
$$;

revoke all on function public.submit_caption(text) from public, anon;
grant execute on function public.submit_caption(text) to authenticated;

-- ---------------------------------------------------------------------------
-- private.begin_vote: same as 010 for the classic mode. Caption mode: nobody
-- gets a random entry, and with fewer than 2 captions the vote is skipped.
-- ---------------------------------------------------------------------------
create or replace function private.begin_vote(p_room_id uuid, p_round int)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_mode   text;
  v_count  int;
  v_player uuid;
  v_card   bigint;
begin
  select game_mode into v_mode from public.rooms where id = p_room_id;

  if v_mode = 'caption' then  -- new in 023
    select count(*) into v_count
    from public.submissions
    where room_id = p_room_id and round_number = p_round;

    if v_count < 2 then
      perform private.begin_results(p_room_id, p_round);  -- no votes = no points
      return;
    end if;
  else
    for v_player in
      select p.id from public.players p
      where p.room_id = p_room_id
        and p.is_active
        and not exists (
          select 1 from public.submissions s
          where s.room_id = p_room_id and s.round_number = p_round and s.player_id = p.id
        )
    loop
      select card_id into v_card
      from public.hands
      where room_id = p_room_id and player_id = v_player and not used
      order by random()
      limit 1;

      continue when v_card is null;

      insert into public.submissions (room_id, round_number, player_id, card_id)
      values (p_room_id, p_round, v_player, v_card);

      update public.hands set used = true
      where room_id = p_room_id and player_id = v_player and card_id = v_card;
    end loop;
  end if;

  update public.rooms
  set phase = 'vote',
      phase_ends_at = now() + interval '30 seconds'
  where id = p_room_id;
end;
$$;

revoke all on function private.begin_vote(uuid, int) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- private.after_results: same as 010, plus the caption branch.
-- ---------------------------------------------------------------------------
create or replace function private.after_results(p_room_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_room      public.rooms%rowtype;
  v_next      int;
  v_situation bigint;  -- stays null in caption mode
  v_meme      bigint;  -- stays null in classic mode
  v_seconds   int := 45;
begin
  select * into v_room from public.rooms where id = p_room_id;

  if v_room.round_number < v_room.total_rounds then
    v_next := v_room.round_number + 1;

    -- A block with "exception" works like try/catch: if it fails, every
    -- change made inside it (new hand rows, new situation) is rolled back.
    begin
      if v_room.game_mode = 'caption' then  -- new in 023
        v_meme    := private.pick_meme(p_room_id);
        v_seconds := 60;
      else
        perform private.deal_cards(p_room_id, v_next);
        v_situation := private.pick_situation(p_room_id, v_next);
      end if;

      -- Last, so clients refetching on this change already find their new cards.
      update public.rooms
      set phase                = 'choose',
          round_number         = v_next,
          current_situation_id = v_situation,
          current_meme_id      = v_meme,
          phase_ends_at        = now() + make_interval(secs => v_seconds)
      where id = p_room_id;
      return;
    exception when others then
      if sqlstate <> 'P0001' or sqlerrm <> 'deck_empty' then
        raise;  -- a real error: re-throw it
      end if;
      -- deck_empty: fall through and finish the game
    end;
  end if;

  -- Last round played, or not enough cards to refill every hand.
  update public.rooms
  set phase = 'finished',
      phase_ends_at = null
  where id = p_room_id;
end;
$$;

revoke all on function private.after_results(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- public.start_game: same as 016, plus the caption branch at the end. The mode
-- is the room's saved game_mode. The categories are checked in both modes (a
-- room always has valid ones), so switching back to classic just works.
-- ---------------------------------------------------------------------------
create or replace function public.start_game(
  p_total_rounds int    default 7,
  p_categories   text[] default array['general']
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid        uuid := auth.uid();
  v_room       public.rooms;
  v_active     int;
  v_situation  bigint;  -- stays null in caption mode
  v_meme       bigint;  -- stays null in classic mode
  v_seconds    int := 48;  -- 45 + 3 for the "3, 2, 1" countdown
  v_categories text[];
  v_available  int;
begin
  v_room := private.lock_my_room(v_uid);
  perform private.refresh_activity(v_room.id);
  select * into v_room from public.rooms where id = v_room.id;  -- host may have changed

  if v_room.host_player_id <> v_uid then
    raise exception using errcode = 'P0001', message = 'not_host';
  end if;

  if v_room.phase <> 'lobby' then
    raise exception using errcode = 'P0001', message = 'wrong_phase';
  end if;

  if p_total_rounds is null or p_total_rounds not between 5 and 10 then
    raise exception using errcode = 'P0001', message = 'invalid_rounds';
  end if;

  -- Clean the list: no nulls, no duplicates, only categories that exist.
  select array_agg(c.id order by c.sort_order) into v_categories
  from public.categories c
  where c.id = any (p_categories);

  if v_categories is null
     or cardinality(v_categories) > 10  -- same limit as the rooms.categories check
     or cardinality(v_categories) <> (select count(distinct x) from unnest(p_categories) x where x is not null)
     or exists (select 1 from unnest(p_categories) x where x is null) then
    raise exception using errcode = 'P0001', message = 'invalid_categories';
  end if;

  -- Enough situations for every round (situations never repeat in a game).
  select count(*) into v_available
  from public.situation_cards
  where category_id = any (v_categories);

  if v_available < p_total_rounds then
    raise exception using errcode = 'P0001', message = 'not_enough_situations';
  end if;

  select count(*) into v_active
  from public.players
  where room_id = v_room.id and is_active;

  if v_active < 3 then
    raise exception using errcode = 'P0001', message = 'not_enough_players';
  end if;

  delete from public.votes           where room_id = v_room.id;
  delete from public.submissions     where room_id = v_room.id;
  delete from public.hands           where room_id = v_room.id;
  delete from public.room_situations where room_id = v_room.id;
  update public.players set score = 0 where room_id = v_room.id;

  -- Before pick_situation, which reads the room's categories.
  update public.rooms set categories = v_categories where id = v_room.id;

  if v_room.game_mode = 'caption' then  -- new in 023
    v_meme    := private.pick_meme(v_room.id);
    v_seconds := 63;  -- 60 + 3 for the countdown
  else
    v_situation := private.pick_situation(v_room.id, 1);
    perform private.deal_cards(v_room.id, 1);
  end if;

  update public.rooms
  set phase                = 'choose',
      round_number         = 1,
      total_rounds         = p_total_rounds,
      current_situation_id = v_situation,
      current_meme_id      = v_meme,
      phase_ends_at        = now() + make_interval(secs => v_seconds)
  where id = v_room.id;
end;
$$;

revoke all on function public.start_game(int, text[]) from public, anon;
grant execute on function public.start_game(int, text[]) to authenticated;

-- ---------------------------------------------------------------------------
-- public.play_again: same as 019, plus: clears the meme, and a caption game
-- (no situations) does not wipe the remembered situations of the last classic one.
-- ---------------------------------------------------------------------------
create or replace function public.play_again()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid  uuid := auth.uid();
  v_room public.rooms;
begin
  v_room := private.lock_my_room(v_uid);

  if v_room.host_player_id <> v_uid then
    raise exception using errcode = 'P0001', message = 'not_host';
  end if;

  if v_room.phase <> 'finished' then
    raise exception using errcode = 'P0001', message = 'wrong_phase';
  end if;

  if v_room.game_mode = 'classic' then  -- condition new in 023
    delete from public.room_last_situations where room_id = v_room.id;
    insert into public.room_last_situations (room_id, situation_id)
    select room_id, situation_id from public.room_situations where room_id = v_room.id;
  end if;

  delete from public.votes           where room_id = v_room.id;
  delete from public.submissions     where room_id = v_room.id;
  delete from public.hands           where room_id = v_room.id;
  delete from public.room_situations where room_id = v_room.id;
  update public.players set score = 0 where room_id = v_room.id;

  update public.rooms
  set phase                = 'lobby',
      round_number         = 0,
      current_situation_id = null,
      current_meme_id      = null,
      phase_ends_at        = null
  where id = v_room.id;
end;
$$;

revoke all on function public.play_again() from public, anon;
grant execute on function public.play_again() to authenticated;

-- ---------------------------------------------------------------------------
-- public.update_settings: same as 015, plus p_game_mode (null = keep it).
-- A new parameter makes a NEW function in Postgres (like overloading in Java),
-- so the old one is dropped. Calls with 3 arguments still work.
-- ---------------------------------------------------------------------------
drop function public.update_settings(int, text[], int);

create function public.update_settings(
  p_total_rounds int,
  p_categories   text[],
  p_max_players  int,
  p_game_mode    text default null
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid        uuid := auth.uid();
  v_room       public.rooms;
  v_categories text[];
  v_available  int;
  v_players    int;
begin
  v_room := private.lock_my_room(v_uid);

  if v_room.host_player_id <> v_uid then
    raise exception using errcode = 'P0001', message = 'not_host';
  end if;

  if v_room.phase <> 'lobby' then
    raise exception using errcode = 'P0001', message = 'wrong_phase';
  end if;

  if p_game_mode is not null and p_game_mode not in ('classic', 'caption') then  -- new in 023
    raise exception using errcode = 'P0001', message = 'invalid_mode';
  end if;

  if p_total_rounds is null or p_total_rounds not between 5 and 10 then
    raise exception using errcode = 'P0001', message = 'invalid_rounds';
  end if;

  -- Categories: the same cleaning rules as start_game (012).
  select array_agg(c.id order by c.sort_order) into v_categories
  from public.categories c
  where c.id = any (p_categories);

  if v_categories is null
     or cardinality(v_categories) > 10
     or cardinality(v_categories) <> (select count(distinct x) from unnest(p_categories) x where x is not null)
     or exists (select 1 from unnest(p_categories) x where x is null) then
    raise exception using errcode = 'P0001', message = 'invalid_categories';
  end if;

  select count(*) into v_available
  from public.situation_cards
  where category_id = any (v_categories);

  if v_available < p_total_rounds then
    raise exception using errcode = 'P0001', message = 'not_enough_situations';
  end if;

  -- Max players: 3-8, and never below the players already in the room.
  if p_max_players is null or p_max_players not between 3 and 8 then
    raise exception using errcode = 'P0001', message = 'invalid_max_players';
  end if;

  select count(*) into v_players from public.players where room_id = v_room.id;
  if p_max_players < v_players then
    raise exception using errcode = 'P0001', message = 'too_many_players';
  end if;

  update public.rooms
  set total_rounds = p_total_rounds,
      categories   = v_categories,
      max_players  = p_max_players,
      game_mode    = coalesce(p_game_mode, game_mode)
  where id = v_room.id;
end;
$$;

revoke all on function public.update_settings(int, text[], int, text) from public, anon;
grant execute on function public.update_settings(int, text[], int, text) to authenticated;

-- ---------------------------------------------------------------------------
-- The three functions that show submissions: same rules as before. Changes:
-- "left join" (a caption has no card), and text = card or caption.
-- vote_options also gets is_mine: captions have no card id, and two players may
-- write the same text, so the phone could not tell which one is its own.
-- It only says "yours / not yours" about the caller, never who wrote the rest.
-- ---------------------------------------------------------------------------
create or replace function public.my_submission()  -- was 006
returns table (id bigint, text text, image_url text)
language sql
stable
security definer
set search_path = ''
as $$
  select m.id, coalesce(m.text, s.caption), m.image_url
  from public.submissions s
  join public.rooms r           on r.id = s.room_id and r.round_number = s.round_number
  left join public.meme_cards m on m.id = s.card_id
  where s.player_id = (select auth.uid());
$$;

drop function public.vote_options();  -- new column = new return type: drop + create

create function public.vote_options()  -- was 018
returns table (submission_id uuid, card_id bigint, text text, image_url text, is_mine boolean)
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid  uuid := auth.uid();
  v_room public.rooms;
begin
  if v_uid is null then
    raise exception using errcode = 'P0001', message = 'not_authenticated';
  end if;

  select r.* into v_room
  from public.rooms r
  join public.players p on p.room_id = r.id
  where p.id = v_uid;

  if not found then
    raise exception using errcode = 'P0001', message = 'room_not_found';
  end if;

  if v_room.phase not in ('vote', 'results', 'finished') then
    raise exception using errcode = 'P0001', message = 'wrong_phase';
  end if;

  return query
    select s.id, s.card_id, coalesce(m.text, s.caption), m.image_url, s.player_id = v_uid
    from public.submissions s
    left join public.meme_cards m on m.id = s.card_id
    where s.room_id = v_room.id
      and s.round_number = v_room.round_number
    order by s.id; -- random uuid: unrelated to who submitted first
end;
$$;

create or replace function public.round_results()  -- was 011
returns table (
  submission_id uuid,
  card_text     text,
  card_image    text,
  nickname      text,
  votes         int,
  is_winner     boolean,
  is_mine       boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_uid  uuid := auth.uid();
  v_room public.rooms%rowtype;
begin
  select r.* into v_room
  from public.rooms r
  join public.players p on p.room_id = r.id
  where p.id = v_uid;

  if not found then
    raise exception using errcode = 'P0001', message = 'room_not_found';
  end if;

  -- Owners stay secret until voting has ended.
  if v_room.phase not in ('results', 'finished') then
    raise exception using errcode = 'P0001', message = 'wrong_phase';
  end if;

  return query
  with counted as (
    select s.id, coalesce(m.text, s.caption) as text, m.image_url, pl.nickname, s.player_id,
           count(v.voter_id)::int as n
    from public.submissions s
    left join public.meme_cards m on m.id = s.card_id
    join public.players pl        on pl.id = s.player_id
    left join public.votes v      on v.submission_id = s.id
    where s.room_id = v_room.id and s.round_number = v_room.round_number
    group by s.id, m.text, s.caption, m.image_url, pl.nickname, s.player_id
  )
  select c.id, c.text, c.image_url, c.nickname, c.n,
         c.n > 0 and c.n = (select max(n) from counted),
         c.player_id = v_uid
  from counted c
  order by c.n desc, c.nickname;
end;
$$;

revoke all on function public.my_submission(), public.vote_options(), public.round_results() from public, anon;
grant execute on function public.my_submission(), public.vote_options(), public.round_results() to authenticated;
