-- 001_rooms_and_players.sql
-- Rooms, players, RLS, and the create_room / join_room RPCs.
-- Clients can only READ (via RLS). All writes go through security-definer functions.

-- ---------------------------------------------------------------------------
-- Private schema: helpers that must NOT be callable through the API.
-- (Supabase only exposes the "public" schema over REST.)
-- ---------------------------------------------------------------------------
create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to authenticated;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.rooms (
  id                   uuid primary key default gen_random_uuid(),
  -- 5 chars, uppercase letters and digits, without 0 / O / 1 / I
  code                 text not null unique check (code ~ '^[A-HJ-NP-Z2-9]{5}$'),
  host_player_id       uuid not null references auth.users (id) on delete cascade,
  phase                text not null default 'lobby'
                         check (phase in ('lobby', 'choose', 'vote', 'results', 'finished')),
  round_number         int  not null default 0 check (round_number >= 0),
  total_rounds         int  not null default 7 check (total_rounds between 5 and 10),
  current_situation_id bigint,          -- FK added when situation_cards exists
  phase_ends_at        timestamptz,
  created_at           timestamptz not null default now()
);

create table public.players (
  id        uuid primary key references auth.users (id) on delete cascade,  -- = auth.uid()
  room_id   uuid not null references public.rooms (id) on delete cascade,
  nickname  text not null
              check (char_length(nickname) between 1 and 20 and nickname = btrim(nickname)),
  score     int  not null default 0,
  is_active boolean not null default true,
  joined_at timestamptz not null default now()
);

create index players_room_id_idx on public.players (room_id);
create unique index players_room_nickname_key on public.players (room_id, lower(nickname));

-- ---------------------------------------------------------------------------
-- Row Level Security: members can read their own room and its players.
-- No insert/update/delete policies => direct writes from clients are denied.
-- ---------------------------------------------------------------------------
alter table public.rooms   enable row level security;
alter table public.players enable row level security;

-- security definer so it can read players without triggering the players
-- policy again (which would recurse forever).
create function private.is_room_member(p_room_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.players
    where room_id = p_room_id and id = (select auth.uid())
  );
$$;

create policy rooms_select_members on public.rooms
  for select to authenticated
  using (private.is_room_member(id));

create policy players_select_same_room on public.players
  for select to authenticated
  using (private.is_room_member(room_id));

revoke all on public.rooms, public.players from anon, authenticated;
grant select on public.rooms, public.players to authenticated;

-- ---------------------------------------------------------------------------
-- Private helpers
-- ---------------------------------------------------------------------------
create function private.clean_nickname(p_nickname text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v text := regexp_replace(btrim(coalesce(p_nickname, '')), '\s+', ' ', 'g');
begin
  if char_length(v) < 1 or char_length(v) > 20 then
    raise exception using errcode = 'P0001', message = 'invalid_nickname';
  end if;
  return v;
end;
$$;

create function private.random_room_code()
returns text
language plpgsql
volatile
set search_path = ''
as $$
declare
  alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  result text := '';
begin
  for i in 1..5 loop
    result := result || substr(alphabet, 1 + floor(random() * length(alphabet))::int, 1);
  end loop;
  return result;
end;
$$;

-- Removes the user from their current room (if any).
-- Allowed only while that room is in lobby or finished.
-- If the user was host: the earliest-joined remaining player becomes host,
-- or the room is deleted when nobody is left.
create function private.leave_current_room(p_uid uuid)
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

  if v_room.phase not in ('lobby', 'finished') then
    raise exception using errcode = 'P0001', message = 'already_in_game';
  end if;

  delete from public.players where id = p_uid;

  if v_room.host_player_id = p_uid then
    select id into v_new_host
    from public.players
    where room_id = v_room.id
    order by joined_at, id
    limit 1;

    if v_new_host is null then
      delete from public.rooms where id = v_room.id;
    else
      update public.rooms set host_player_id = v_new_host where id = v_room.id;
    end if;
  end if;
end;
$$;

revoke all on all functions in schema private from public, anon, authenticated;
grant execute on function private.is_room_member(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Public RPCs
-- ---------------------------------------------------------------------------
create function public.create_room(p_nickname text)
returns table (room_id uuid, code text)
language plpgsql
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_uid      uuid := auth.uid();
  v_nickname text;
  v_room_id  uuid;
  v_code     text;
begin
  if v_uid is null then
    raise exception using errcode = 'P0001', message = 'not_authenticated';
  end if;

  v_nickname := private.clean_nickname(p_nickname);
  perform private.leave_current_room(v_uid);

  for attempt in 1..10 loop
    v_code := private.random_room_code();
    begin
      insert into public.rooms (code, host_player_id)
      values (v_code, v_uid)
      returning id into v_room_id;
      exit;
    exception when unique_violation then
      v_room_id := null;  -- code already used, try another
    end;
  end loop;

  if v_room_id is null then
    raise exception using errcode = 'P0001', message = 'code_generation_failed';
  end if;

  insert into public.players (id, room_id, nickname)
  values (v_uid, v_room_id, v_nickname);

  return query select v_room_id, v_code;
end;
$$;

create function public.join_room(p_code text, p_nickname text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid      uuid := auth.uid();
  v_nickname text;
  v_room     public.rooms%rowtype;
  v_count    int;
begin
  if v_uid is null then
    raise exception using errcode = 'P0001', message = 'not_authenticated';
  end if;

  v_nickname := private.clean_nickname(p_nickname);

  -- Lock the room row so two players joining at once cannot exceed 8.
  select * into v_room
  from public.rooms
  where code = upper(btrim(coalesce(p_code, '')))
  for update;

  if not found then
    raise exception using errcode = 'P0001', message = 'room_not_found';
  end if;

  -- Rejoin: already a member of this room (works in any phase).
  if exists (select 1 from public.players where id = v_uid and room_id = v_room.id) then
    if exists (
      select 1 from public.players
      where room_id = v_room.id and id <> v_uid and lower(nickname) = lower(v_nickname)
    ) then
      raise exception using errcode = 'P0001', message = 'nickname_taken';
    end if;

    update public.players
    set nickname = v_nickname, is_active = true
    where id = v_uid;

    return v_room.id;
  end if;

  if v_room.phase <> 'lobby' then
    raise exception using errcode = 'P0001', message = 'room_not_in_lobby';
  end if;

  perform private.leave_current_room(v_uid);

  select count(*) into v_count from public.players where room_id = v_room.id;
  if v_count >= 8 then
    raise exception using errcode = 'P0001', message = 'room_full';
  end if;

  begin
    insert into public.players (id, room_id, nickname)
    values (v_uid, v_room.id, v_nickname);
  exception when unique_violation then
    raise exception using errcode = 'P0001', message = 'nickname_taken';
  end;

  return v_room.id;
end;
$$;

revoke all on function public.create_room(text)     from public, anon;
revoke all on function public.join_room(text, text) from public, anon;
grant execute on function public.create_room(text)     to authenticated;
grant execute on function public.join_room(text, text) to authenticated;
