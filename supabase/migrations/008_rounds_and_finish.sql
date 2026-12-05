-- 008_rounds_and_finish.sql
-- results -> choose (next round) | finished, and finished -> lobby ("play again").
-- Also replaces start_game (from 005) so a new game clears everything from the last one.

-- ---------------------------------------------------------------------------
-- Which situation was played in each round, so it is not repeated in a game.
-- Clients never need it: RLS on, no policies.
-- ---------------------------------------------------------------------------
create table public.room_situations (
  room_id      uuid   not null references public.rooms (id) on delete cascade,
  round_number int    not null check (round_number >= 1),
  situation_id bigint not null references public.situation_cards (id) on delete cascade,
  primary key (room_id, round_number)
);

alter table public.room_situations enable row level security;
revoke all on public.room_situations from anon, authenticated;

-- ---------------------------------------------------------------------------
-- private.pick_situation: a random situation not yet played in this room,
-- recorded for the given round.
-- ---------------------------------------------------------------------------
create function private.pick_situation(p_room_id uuid, p_round int)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_situation bigint;
begin
  select sc.id into v_situation
  from public.situation_cards sc
  where not exists (
    select 1 from public.room_situations rs
    where rs.room_id = p_room_id and rs.situation_id = sc.id
  )
  order by random()
  limit 1;

  if v_situation is null then
    raise exception using errcode = 'P0001', message = 'deck_empty';
  end if;

  insert into public.room_situations (room_id, round_number, situation_id)
  values (p_room_id, p_round, v_situation);

  return v_situation;
end;
$$;

-- ---------------------------------------------------------------------------
-- private.after_results: leave the results phase.
--   rounds remain -> next round (new situation, hands refilled to 7)
--   last round    -> finished
-- The caller must hold the room lock and have checked the phase.
-- ---------------------------------------------------------------------------
create function private.after_results(p_room_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_room      public.rooms%rowtype;
  v_next      int;
  v_situation bigint;
  v_left      int;  -- meme cards not yet dealt in this game
  v_need      int;  -- cards needed to refill every hand to 7
begin
  select * into v_room from public.rooms where id = p_room_id;

  select count(*) into v_left
  from public.meme_cards m
  where not exists (select 1 from public.hands h where h.room_id = p_room_id and h.card_id = m.id);

  select coalesce(sum(greatest(0, 7 - n)), 0) into v_need
  from (
    select count(h.card_id) filter (where not h.used) as n
    from public.players p
    left join public.hands h on h.player_id = p.id and h.room_id = p_room_id
    where p.room_id = p_room_id
    group by p.id
  ) per_player;

  -- Last round played, or the deck cannot refill every hand
  -- (cards never repeat in a game): end the game instead of getting stuck.
  if v_room.round_number >= v_room.total_rounds or v_left < v_need then
    update public.rooms
    set phase = 'finished',
        phase_ends_at = null
    where id = p_room_id;
    return;
  end if;

  v_next := v_room.round_number + 1;
  v_situation := private.pick_situation(p_room_id, v_next);
  perform private.deal_cards(p_room_id, v_next);

  -- Last, so clients refetching on this change already find their new cards.
  update public.rooms
  set phase                = 'choose',
      round_number         = v_next,
      current_situation_id = v_situation,
      phase_ends_at        = now() + interval '45 seconds'
  where id = p_room_id;
end;
$$;

revoke all on function private.pick_situation(uuid, int) from public, anon, authenticated;
revoke all on function private.after_results(uuid)       from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- public.advance_if_expired: now also leaves the results phase after 8 seconds.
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
  elsif v_room.phase = 'vote' then
    perform private.begin_results(v_room.id, v_room.round_number);
  elsif v_room.phase = 'results' then
    perform private.after_results(v_room.id);
  else
    return false;
  end if;

  return true;
end;
$$;

-- ---------------------------------------------------------------------------
-- public.next_round: host skips the rest of the 8 second results wait.
-- ---------------------------------------------------------------------------
create function public.next_round()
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

  if v_room.phase <> 'results' then
    raise exception using errcode = 'P0001', message = 'wrong_phase';
  end if;

  perform private.after_results(v_room.id);
end;
$$;

-- ---------------------------------------------------------------------------
-- public.play_again: host takes a finished room back to the lobby,
-- with everything from the last game cleared.
-- ---------------------------------------------------------------------------
create function public.play_again()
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

  delete from public.votes           where room_id = v_room.id;
  delete from public.submissions     where room_id = v_room.id;
  delete from public.hands           where room_id = v_room.id;
  delete from public.room_situations where room_id = v_room.id;
  update public.players set score = 0 where room_id = v_room.id;

  update public.rooms
  set phase                = 'lobby',
      round_number         = 0,
      current_situation_id = null,
      phase_ends_at        = null
  where id = v_room.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- public.start_game (replaces 005): same checks, but also clears submissions,
-- votes and played situations, and records round 1's situation.
-- ---------------------------------------------------------------------------
create or replace function public.start_game(p_total_rounds int default 7)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid       uuid := auth.uid();
  v_room      public.rooms;
  v_active    int;
  v_situation bigint;
begin
  v_room := private.lock_my_room(v_uid);

  if v_room.host_player_id <> v_uid then
    raise exception using errcode = 'P0001', message = 'not_host';
  end if;

  -- Allowed transition: lobby -> choose only.
  if v_room.phase <> 'lobby' then
    raise exception using errcode = 'P0001', message = 'wrong_phase';
  end if;

  if p_total_rounds is null or p_total_rounds not between 5 and 10 then
    raise exception using errcode = 'P0001', message = 'invalid_rounds';
  end if;

  select count(*) into v_active
  from public.players
  where room_id = v_room.id and is_active;

  if v_active < 3 then
    raise exception using errcode = 'P0001', message = 'not_enough_players';
  end if;

  -- Fresh game: nothing from an earlier game may survive.
  delete from public.votes           where room_id = v_room.id;
  delete from public.submissions     where room_id = v_room.id;
  delete from public.hands           where room_id = v_room.id;
  delete from public.room_situations where room_id = v_room.id;
  update public.players set score = 0 where room_id = v_room.id;

  v_situation := private.pick_situation(v_room.id, 1);
  perform private.deal_cards(v_room.id, 1);

  -- Last, so clients refetching on this change already find their hands.
  update public.rooms
  set phase                = 'choose',
      round_number         = 1,
      total_rounds         = p_total_rounds,
      current_situation_id = v_situation,
      phase_ends_at        = now() + interval '45 seconds'
  where id = v_room.id;
end;
$$;

revoke all on function public.next_round() from public, anon;
revoke all on function public.play_again() from public, anon;
grant execute on function public.next_round() to authenticated;
grant execute on function public.play_again() to authenticated;
