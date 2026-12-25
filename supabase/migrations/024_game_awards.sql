-- 024_game_awards.sql
-- Awards for the final screen. They give no points and never say who voted for whom.
--   best_entry     the card or caption with the most votes in one round. Tie: the
--                  one from the earliest round (same round: the smaller random id,
--                  so every phone shows the same one).
--   misunderstood  the player(s) with the most rounds where their entry got no
--                  vote; at least 2 such rounds. Rounds where nobody voted, and
--                  rounds without an entry, do not count. Tie: all of them.
-- An award without a winner is simply not returned.
--
-- The awards are computed when asked, from the game's submissions ("play again"
-- clears them). When a player leaves, their submissions AND the votes they gave
-- are deleted. So each submission now remembers how many votes it had when its
-- round was scored: otherwise a leaving player would change the others' awards,
-- and the difference would show what they had voted for.

-- null = the round was never scored (the host ended a paused game midway); such
-- rounds do not count. Clients cannot read this table at all (018).
alter table public.submissions
  add column votes_received int check (votes_received >= 0);

-- ---------------------------------------------------------------------------
-- private.begin_results: same as 007, plus the first update (votes_received).
-- ---------------------------------------------------------------------------
create or replace function private.begin_results(p_room_id uuid, p_round int)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_max int;
begin
  -- New in 024: remember the votes of every entry of this round.
  update public.submissions s
  set votes_received = (select count(*) from public.votes v where v.submission_id = s.id)
  where s.room_id = p_room_id and s.round_number = p_round;

  -- Most votes any card got this round (0 if nobody voted).
  select coalesce(max(n), 0) into v_max
  from (
    select count(v.voter_id) as n
    from public.submissions s
    left join public.votes v on v.submission_id = s.id
    where s.room_id = p_room_id and s.round_number = p_round
    group by s.id
  ) per_card;

  -- Each player has at most one card per round, so "per player" = "per card".
  update public.players p
  set score = p.score + rv.n + case when v_max > 0 and rv.n = v_max then 1 else 0 end
  from (
    select s.player_id, count(v.voter_id)::int as n
    from public.submissions s
    left join public.votes v on v.submission_id = s.id
    where s.room_id = p_room_id and s.round_number = p_round
    group by s.player_id
  ) rv
  where p.id = rv.player_id and p.room_id = p_room_id;

  update public.rooms
  set phase = 'results',
      phase_ends_at = now() + interval '8 seconds'
  where id = p_room_id;
end;
$$;

revoke all on function private.begin_results(uuid, int) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- public.game_awards
-- ---------------------------------------------------------------------------
create function public.game_awards()
returns table (
  award      text,    -- 'best_entry' or 'misunderstood'
  nicknames  text[],  -- one name for best_entry
  amount     int,     -- best_entry: votes, misunderstood: rounds without a vote
  -- Only for best_entry: what was played, and what it was played for.
  entry_text  text,   -- the caption, or the card's description
  entry_image text,   -- null for a caption
  situation   text,   -- classic mode
  meme_text   text,   -- caption mode: the round's meme
  meme_image  text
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

  -- Entries of ALL rounds with their owners: only when the game is over.
  if v_room.phase <> 'finished' then
    raise exception using errcode = 'P0001', message = 'wrong_phase';
  end if;

  return query
  select 'best_entry', array[pl.nickname], best.n,
         coalesce(c.text, best.caption), c.image_url,
         sc.text, m.text, m.image_url
  from (
    select s.round_number, s.player_id, s.card_id, s.caption, s.votes_received as n
    from public.submissions s
    where s.room_id = v_room.id and s.votes_received > 0
    order by s.votes_received desc, s.round_number, s.id
    limit 1
  ) best
  join public.players pl on pl.id = best.player_id
  left join public.meme_cards c on c.id = best.card_id
  -- Classic: the situation of that round.
  left join public.room_situations rs on rs.room_id = v_room.id and rs.round_number = best.round_number
  left join public.situation_cards sc on sc.id = rs.situation_id
  -- Caption mode: room_memes (023) has no round number, but every round shows
  -- exactly one new meme. So counting back from the newest: the newest belongs
  -- to the last round, the one before it to the round before, and so on.
  left join (
    select rm.card_id,
           v_room.round_number + 1 - row_number() over (order by rm.shown_at desc) as round_number
    from public.room_memes rm
    where rm.room_id = v_room.id
  ) shown on v_room.game_mode = 'caption' and shown.round_number = best.round_number
  left join public.meme_cards m on m.id = shown.card_id;

  return query
  with entries as (
    select s.round_number, s.player_id, s.votes_received as n
    from public.submissions s
    where s.room_id = v_room.id and s.votes_received is not null
  ),
  unloved as (
    select e.player_id, count(*)::int as rounds
    from entries e
    where e.n = 0
      and exists (select 1 from entries e2 where e2.round_number = e.round_number and e2.n > 0)
    group by e.player_id
    having count(*) >= 2
  )
  select 'misunderstood', array_agg(pl.nickname order by pl.nickname), max(u.rounds),
         null::text, null::text, null::text, null::text, null::text
  from unloved u
  join public.players pl on pl.id = u.player_id
  where u.rounds = (select max(rounds) from unloved)
  having count(*) > 0;  -- no row at all when nobody qualifies
end;
$$;

revoke all on function public.game_awards() from public, anon;
grant execute on function public.game_awards() to authenticated;
