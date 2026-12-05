-- 009_presence.sql
-- Disconnects: heartbeats, inactive players, host hand-over, pause below 3 players.
--
-- Every phone calls heartbeat() every 10 seconds. A player with no heartbeat
-- for 30 seconds becomes inactive (never removed). The server decides, using
-- its own clock; clients only report "I am here".

-- ---------------------------------------------------------------------------
-- Last heartbeat per player. A separate table on purpose: players is in the
-- Realtime publication, and writing to it every 10 seconds would make every
-- phone refetch constantly. players.is_active changes only when it flips.
-- ---------------------------------------------------------------------------
create table public.player_presence (
  player_id    uuid primary key references public.players (id) on delete cascade,
  last_seen_at timestamptz not null default now()
);

alter table public.player_presence enable row level security;
revoke all on public.player_presence from anon, authenticated;

-- Players who exist already start as "just seen". Otherwise the first heartbeat
-- after this migration would mark everyone else inactive and steal the host role.
insert into public.player_presence (player_id, last_seen_at)
select id, now() from public.players
on conflict (player_id) do nothing;

-- Seconds left on the timer when the game was paused; null = not paused.
alter table public.rooms
  add column paused_seconds int check (paused_seconds >= 0);

-- ---------------------------------------------------------------------------
-- private.refresh_activity: the disconnect rules. Caller holds the room lock.
-- ---------------------------------------------------------------------------
create function private.refresh_activity(p_room_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  min_players constant int := 3;
  v_room     public.rooms%rowtype;
  v_active   int;
  v_new_host uuid;
begin
  -- 1. Active = heartbeat in the last 30 seconds. A player who never sent one
  --    yet (just joined) counts from joined_at. Only write rows that flip.
  update public.players p
  set is_active = x.alive
  from (
    select p2.id,
           coalesce(pp.last_seen_at, p2.joined_at) > now() - interval '30 seconds' as alive
    from public.players p2
    left join public.player_presence pp on pp.player_id = p2.id
    where p2.room_id = p_room_id
  ) x
  where p.id = x.id and p.is_active <> x.alive;

  select * into v_room from public.rooms where id = p_room_id;

  -- 2. Host gone: hand the role to the earliest-joined active player.
  if not exists (select 1 from public.players where id = v_room.host_player_id and is_active) then
    select id into v_new_host
    from public.players
    where room_id = p_room_id and is_active
    order by joined_at, id
    limit 1;

    if v_new_host is not null then
      update public.rooms set host_player_id = v_new_host where id = p_room_id;
    end if;
  end if;

  -- Pausing only makes sense while a game is running.
  if v_room.phase not in ('choose', 'vote', 'results') then
    return;
  end if;

  select count(*) into v_active from public.players where room_id = p_room_id and is_active;

  -- 3. Fewer than 3 active: freeze the timer.
  if v_active < min_players then
    if v_room.paused_seconds is null then
      update public.rooms
      set paused_seconds = greatest(0, ceil(extract(epoch from (coalesce(phase_ends_at, now()) - now()))))::int,
          phase_ends_at  = null
      where id = p_room_id;
    end if;
    return;
  end if;

  -- 4. Enough players again: continue where we stopped (at least 5 seconds).
  if v_room.paused_seconds is not null then
    update public.rooms
    set phase_ends_at  = now() + make_interval(secs => greatest(v_room.paused_seconds, 5)),
        paused_seconds = null
    where id = p_room_id;
  end if;

  -- 5. Do not wait for players who left: if every ACTIVE player is done, move on.
  if v_room.phase = 'choose' and not exists (
    select 1 from public.players p
    where p.room_id = p_room_id and p.is_active
      and not exists (
        select 1 from public.submissions s
        where s.room_id = p_room_id and s.round_number = v_room.round_number and s.player_id = p.id
      )
  ) then
    perform private.begin_vote(p_room_id, v_room.round_number);
  elsif v_room.phase = 'vote' and not exists (
    select 1 from public.players p
    where p.room_id = p_room_id and p.is_active
      and not exists (
        select 1 from public.votes v
        where v.room_id = p_room_id and v.round_number = v_room.round_number and v.voter_id = p.id
      )
  ) then
    perform private.begin_results(p_room_id, v_room.round_number);
  end if;
end;
$$;

revoke all on function private.refresh_activity(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- public.heartbeat: "I am still here". Also applies the rules above to the room.
-- ---------------------------------------------------------------------------
create function public.heartbeat()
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

  insert into public.player_presence (player_id, last_seen_at)
  values (v_uid, now())
  on conflict (player_id) do update set last_seen_at = excluded.last_seen_at;

  update public.players set is_active = true where id = v_uid and not is_active;

  perform private.refresh_activity(v_room.id);
end;
$$;

revoke all on function public.heartbeat() from public, anon;
grant execute on function public.heartbeat() to authenticated;

-- ---------------------------------------------------------------------------
-- submit_card (006), cast_vote (007), next_round (008) replaced:
-- identical, plus "no moves while paused". Otherwise the 2 remaining players
-- could push the game forward while it is frozen.
-- ---------------------------------------------------------------------------
create or replace function public.submit_card(p_card_id bigint)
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

  if v_room.phase <> 'choose' then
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

  update public.hands set used = true
  where room_id = v_room.id and player_id = v_uid and card_id = p_card_id and not used;

  if not found then
    raise exception using errcode = 'P0001', message = 'card_not_in_hand';
  end if;

  insert into public.submissions (room_id, round_number, player_id, card_id)
  values (v_room.id, v_room.round_number, v_uid, p_card_id);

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

create or replace function public.cast_vote(p_submission_id uuid)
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

  if v_room.paused_seconds is not null then
    raise exception using errcode = 'P0001', message = 'paused';
  end if;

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

create or replace function public.next_round()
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

  if v_room.paused_seconds is not null then
    raise exception using errcode = 'P0001', message = 'paused';
  end if;

  if v_room.phase <> 'results' then
    raise exception using errcode = 'P0001', message = 'wrong_phase';
  end if;

  perform private.after_results(v_room.id);
end;
$$;

-- ---------------------------------------------------------------------------
-- A paused game must not trap its players. Two ways out:
--   * leave_current_room (001) now also allows leaving a paused game;
--   * the host can end a paused game, so everyone sees the final scores.
-- ---------------------------------------------------------------------------
create or replace function private.leave_current_room(p_uid uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_room     public.rooms%rowtype;
  v_new_host uuid;
begin
  select r.* into v_room
  from public.rooms r
  join public.players p on p.room_id = r.id
  where p.id = p_uid
  for update of r;

  if not found then
    return;
  end if;

  -- Changed: a paused game (fewer than 3 connected) can be left too.
  if v_room.phase not in ('lobby', 'finished') and v_room.paused_seconds is null then
    raise exception using errcode = 'P0001', message = 'already_in_game';
  end if;

  delete from public.players where id = p_uid;

  if v_room.host_player_id = p_uid then
    select id into v_new_host
    from public.players
    where room_id = v_room.id
    order by is_active desc, joined_at, id  -- changed: prefer a connected player
    limit 1;

    if v_new_host is null then
      delete from public.rooms where id = v_room.id;
    else
      update public.rooms set host_player_id = v_new_host where id = v_room.id;
    end if;
  end if;
end;
$$;

create function public.end_paused_game()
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

  if v_room.paused_seconds is null then
    raise exception using errcode = 'P0001', message = 'wrong_phase';
  end if;

  update public.rooms
  set phase          = 'finished',
      phase_ends_at  = null,
      paused_seconds = null
  where id = v_room.id;
end;
$$;

revoke all on function public.end_paused_game() from public, anon;
grant execute on function public.end_paused_game() to authenticated;

-- ---------------------------------------------------------------------------
-- start_game (008) replaced: identical, plus a fresh activity check first,
-- so a game never starts counting a player who left a moment ago.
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
  perform private.refresh_activity(v_room.id);  -- new in 009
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

  v_situation := private.pick_situation(v_room.id, 1);
  perform private.deal_cards(v_room.id, 1);

  update public.rooms
  set phase                = 'choose',
      round_number         = 1,
      total_rounds         = p_total_rounds,
      current_situation_id = v_situation,
      phase_ends_at        = now() + interval '45 seconds'
  where id = v_room.id;
end;
$$;
