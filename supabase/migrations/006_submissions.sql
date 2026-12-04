-- 006_submissions.sql
-- Choose phase: players submit one card each; choose -> vote when everyone
-- submitted or the timer ran out (missing players get a random card).

-- ---------------------------------------------------------------------------
-- Table
-- ---------------------------------------------------------------------------
create table public.submissions (
  -- Random uuid, NOT a counter: a counter would reveal the order cards were
  -- sent in, and friends who watched who tapped first could guess the owners.
  id           uuid   primary key default gen_random_uuid(),
  room_id      uuid   not null references public.rooms (id) on delete cascade,
  round_number int    not null check (round_number >= 1),
  player_id    uuid   not null,
  card_id      bigint not null references public.meme_cards (id) on delete cascade,
  created_at   timestamptz not null default now(),
  unique (room_id, round_number, player_id),  -- one card per player per round
  foreign key (player_id, room_id) references public.players (id, room_id) on delete cascade
);

-- ---------------------------------------------------------------------------
-- Row Level Security + column privileges
--
-- Rows: a round's submissions become readable for the room only once that
--       round has reached the vote phase (or is in the past).
-- Columns: player_id is NEVER readable by clients, so cards stay anonymous
--       while voting. Your own submission comes from public.my_submission().
-- ---------------------------------------------------------------------------
alter table public.submissions enable row level security;

create function private.is_round_revealed(p_room_id uuid, p_round int)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.rooms r
    where r.id = p_room_id
      and (p_round < r.round_number
           or (p_round = r.round_number and r.phase in ('vote', 'results', 'finished')))
  );
$$;

revoke all on function private.is_round_revealed(uuid, int) from public, anon, authenticated;
grant execute on function private.is_round_revealed(uuid, int) to authenticated;

create policy submissions_select_revealed on public.submissions
  for select to authenticated
  using (private.is_room_member(room_id) and private.is_round_revealed(room_id, round_number));

revoke all on public.submissions from anon, authenticated;
grant select (id, room_id, round_number, card_id) on public.submissions to authenticated;

-- ---------------------------------------------------------------------------
-- private.begin_vote: give a random card to active players who did not submit,
-- then move choose -> vote with a 30 second timer.
-- The caller must hold the room lock and have checked the phase.
-- ---------------------------------------------------------------------------
create function private.begin_vote(p_room_id uuid, p_round int)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_player uuid;
  v_card   bigint;
begin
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
    where room_id = p_room_id and card_id = v_card;
  end loop;

  update public.rooms
  set phase = 'vote',
      phase_ends_at = now() + interval '30 seconds'
  where id = p_room_id;
end;
$$;

revoke all on function private.begin_vote(uuid, int) from public, anon, authenticated;

-- Locks and returns the caller's room. Raises if not signed in / not in a room.
create function private.lock_my_room(p_uid uuid)
returns public.rooms
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_room public.rooms%rowtype;
begin
  if p_uid is null then
    raise exception using errcode = 'P0001', message = 'not_authenticated';
  end if;

  select r.* into v_room
  from public.rooms r
  join public.players p on p.room_id = r.id
  where p.id = p_uid
  for update of r;

  if not found then
    raise exception using errcode = 'P0001', message = 'room_not_found';
  end if;

  return v_room;
end;
$$;

revoke all on function private.lock_my_room(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- public.submit_card: play one card from your hand in the current round.
-- ---------------------------------------------------------------------------
create function public.submit_card(p_card_id bigint)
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

  -- Everyone active has submitted: no need to wait for the timer.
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

-- ---------------------------------------------------------------------------
-- public.advance_if_expired: any player may call this when their timer hits 0.
-- The server decides with its own clock. Returns true if the phase moved.
-- Calling it early, or many times, does nothing and returns false.
-- ---------------------------------------------------------------------------
create function public.advance_if_expired()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_room public.rooms;
begin
  v_room := private.lock_my_room(auth.uid());

  if v_room.phase = 'choose' and v_room.phase_ends_at is not null and now() >= v_room.phase_ends_at then
    perform private.begin_vote(v_room.id, v_room.round_number);
    return true;
  end if;

  return false;
end;
$$;

-- ---------------------------------------------------------------------------
-- public.my_submission: the card I played this round (or no row).
-- ---------------------------------------------------------------------------
create function public.my_submission()
returns table (id bigint, text text, image_url text)
language sql
stable
security definer
set search_path = ''
as $$
  select m.id, m.text, m.image_url
  from public.submissions s
  join public.rooms r      on r.id = s.room_id and r.round_number = s.round_number
  join public.meme_cards m on m.id = s.card_id
  where s.player_id = (select auth.uid());
$$;

revoke all on function public.submit_card(bigint)    from public, anon;
revoke all on function public.advance_if_expired()   from public, anon;
revoke all on function public.my_submission()        from public, anon;
grant execute on function public.submit_card(bigint)  to authenticated;
grant execute on function public.advance_if_expired() to authenticated;
grant execute on function public.my_submission()      to authenticated;
