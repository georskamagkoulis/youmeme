-- 007_votes.sql
-- Vote phase: each player votes for one card (not their own),
-- vote -> results when everyone voted or the timer ran out, then scoring.

-- ---------------------------------------------------------------------------
-- Table
-- ---------------------------------------------------------------------------
create table public.votes (
  room_id       uuid not null references public.rooms (id) on delete cascade,
  round_number  int  not null check (round_number >= 1),
  voter_id      uuid not null,
  submission_id uuid not null references public.submissions (id) on delete cascade,
  created_at    timestamptz not null default now(),
  primary key (room_id, round_number, voter_id),  -- one vote per player per round
  foreign key (voter_id, room_id) references public.players (id, room_id) on delete cascade
);
-- "You cannot vote for your own card" needs data from another table
-- (submissions.player_id), which a CHECK constraint cannot read.
-- It is enforced in cast_vote, the only way to write a vote.

-- ---------------------------------------------------------------------------
-- RLS: clients cannot read or write votes at all.
-- Your own vote comes from my_vote(), the totals from round_results().
-- ---------------------------------------------------------------------------
alter table public.votes enable row level security;
revoke all on public.votes from anon, authenticated;

-- ---------------------------------------------------------------------------
-- private.begin_results: score the round and move vote -> results.
--   * 1 point per vote received, to the card's owner
--   * +1 bonus to every owner of a top card (ties share it), only if anyone voted
-- The caller must hold the room lock and have checked the phase.
-- ---------------------------------------------------------------------------
create function private.begin_results(p_room_id uuid, p_round int)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_max int;
begin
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
-- public.cast_vote
-- ---------------------------------------------------------------------------
create function public.cast_vote(p_submission_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid     uuid := auth.uid();
  v_room    public.rooms;
  v_owner   uuid;
  v_missing int;
begin
  v_room := private.lock_my_room(v_uid);

  if v_room.phase <> 'vote' then
    raise exception using errcode = 'P0001', message = 'wrong_phase';
  end if;

  if now() > v_room.phase_ends_at then
    raise exception using errcode = 'P0001', message = 'time_up';
  end if;

  select player_id into v_owner
  from public.submissions
  where id = p_submission_id and room_id = v_room.id and round_number = v_room.round_number;

  if not found then
    raise exception using errcode = 'P0001', message = 'invalid_submission';
  end if;

  if v_owner = v_uid then
    raise exception using errcode = 'P0001', message = 'cannot_vote_own';
  end if;

  if exists (
    select 1 from public.votes
    where room_id = v_room.id and round_number = v_room.round_number and voter_id = v_uid
  ) then
    raise exception using errcode = 'P0001', message = 'already_voted';
  end if;

  insert into public.votes (room_id, round_number, voter_id, submission_id)
  values (v_room.id, v_room.round_number, v_uid, p_submission_id);

  -- Everyone active has voted: no need to wait for the timer.
  select count(*) into v_missing
  from public.players p
  where p.room_id = v_room.id
    and p.is_active
    and not exists (
      select 1 from public.votes v
      where v.room_id = v_room.id and v.round_number = v_room.round_number and v.voter_id = p.id
    );

  if v_missing = 0 then
    perform private.begin_results(v_room.id, v_room.round_number);
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- public.advance_if_expired: now also closes the vote phase.
-- ---------------------------------------------------------------------------
create or replace function public.advance_if_expired()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_room public.rooms;
begin
  v_room := private.lock_my_room(auth.uid());

  if v_room.phase_ends_at is null or now() < v_room.phase_ends_at then
    return false;
  end if;

  if v_room.phase = 'choose' then
    perform private.begin_vote(v_room.id, v_room.round_number);
    return true;
  elsif v_room.phase = 'vote' then
    perform private.begin_results(v_room.id, v_room.round_number);
    return true;
  end if;

  return false;
end;
$$;

-- ---------------------------------------------------------------------------
-- public.my_vote: the submission I voted for this round (or null).
-- ---------------------------------------------------------------------------
create function public.my_vote()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select v.submission_id
  from public.votes v
  join public.rooms r on r.id = v.room_id and r.round_number = v.round_number
  where v.voter_id = (select auth.uid());
$$;

-- ---------------------------------------------------------------------------
-- public.round_results: who played which card and how many votes it got.
-- Only after voting ended (results / finished): before that, owners are secret.
-- ---------------------------------------------------------------------------
create function public.round_results()
returns table (
  submission_id uuid,
  card_text     text,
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

  if v_room.phase not in ('results', 'finished') then
    raise exception using errcode = 'P0001', message = 'wrong_phase';
  end if;

  return query
  with counted as (
    select s.id, m.text, pl.nickname, s.player_id, count(v.voter_id)::int as n
    from public.submissions s
    join public.meme_cards m on m.id = s.card_id
    join public.players pl   on pl.id = s.player_id
    left join public.votes v on v.submission_id = s.id
    where s.room_id = v_room.id and s.round_number = v_room.round_number
    group by s.id, m.text, pl.nickname, s.player_id
  )
  select c.id, c.text, c.nickname, c.n,
         c.n > 0 and c.n = (select max(n) from counted),
         c.player_id = v_uid
  from counted c
  order by c.n desc, c.nickname;
end;
$$;

revoke all on function public.cast_vote(uuid)  from public, anon;
revoke all on function public.my_vote()        from public, anon;
revoke all on function public.round_results()  from public, anon;
grant execute on function public.cast_vote(uuid) to authenticated;
grant execute on function public.my_vote()       to authenticated;
grant execute on function public.round_results() to authenticated;
