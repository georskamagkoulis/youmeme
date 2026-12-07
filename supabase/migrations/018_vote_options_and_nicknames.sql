-- 018_vote_options_and_nicknames.sql
-- Two fixes from the pre-playtest security review.
--
-- 1. Submission order no longer leaks who played what.
--    Until now clients could read public.submissions directly in the vote
--    phase. Without an "order by", Postgres usually returns rows in the order
--    they were inserted = the order people tapped "Στείλε". Someone who
--    watched the room could guess owners. Now clients cannot read the table at
--    all; public.vote_options() returns the cards ordered by their random uuid
--    (gen_random_uuid, 006), which has nothing to do with who sent first, and
--    is the same order on every phone and on every reload.
--
-- 2. Nicknames lose invisible and direction-changing characters (zero-width
--    spaces, right-to-left marks, control characters), so nobody can join as
--    a look-alike copy of a friend's name.

-- ---------------------------------------------------------------------------
-- 1. public.vote_options(): this round's cards, without owners.
--    Same rules as the old RLS policy (006): only a member of the room, only
--    once the current round is in vote / results / finished.
-- ---------------------------------------------------------------------------
create function public.vote_options()
returns table (submission_id uuid, card_id bigint, text text, image_url text)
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
    select s.id, s.card_id, m.text, m.image_url
    from public.submissions s
    join public.meme_cards m on m.id = s.card_id
    where s.room_id = v_room.id
      and s.round_number = v_room.round_number
    order by s.id; -- random uuid: unrelated to who submitted first
end;
$$;

revoke all on function public.vote_options() from public, anon;
grant execute on function public.vote_options() to authenticated;

-- Clients no longer read the table itself (the server functions still do).
drop policy submissions_select_revealed on public.submissions;
revoke all on public.submissions from anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. private.clean_nickname (001): same as before, plus removing invisible
--    characters first:
--      U+200B-U+200F  zero-width spaces/joiners, left-to-right/right-to-left marks
--      U+202A-U+202E  direction embeddings and overrides
--      U+2060-U+2069  word joiner, invisible operators, direction isolates
--      U+FEFF         zero-width no-break space
--      [:cntrl:]      control characters (tabs and newlines become spaces first)
-- ---------------------------------------------------------------------------
create or replace function private.clean_nickname(p_nickname text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v text := coalesce(p_nickname, '');
begin
  v := regexp_replace(v, '\s+', ' ', 'g');                                         -- tabs, newlines -> space
  v := regexp_replace(v, '[​-‏‪-‮⁠-⁩﻿]', '', 'g'); -- invisible marks
  v := regexp_replace(v, '[[:cntrl:]]', '', 'g');                                   -- other control characters
  v := regexp_replace(btrim(v), ' +', ' ', 'g');

  if char_length(v) < 1 or char_length(v) > 20 then
    raise exception using errcode = 'P0001', message = 'invalid_nickname';
  end if;
  return v;
end;
$$;
