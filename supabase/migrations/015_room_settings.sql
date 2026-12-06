-- 015_room_settings.sql
-- Game settings live on the server, so every player sees them in the lobby:
--   * rooms.max_players (3-8, default 8): how many may join this room;
--   * public.update_settings: the host saves rounds, categories and max
--     players while in the lobby. Realtime (rooms) shows the change to all.
--   * public.join_room (001) now uses rooms.max_players instead of 8.
-- start_game (012) is unchanged: the client passes the room's saved values,
-- and start_game checks them again.

alter table public.rooms
  add column max_players int not null default 8
  check (max_players between 3 and 8);

-- ---------------------------------------------------------------------------
-- update_settings: host only, lobby only. Same checks as start_game (012).
-- ---------------------------------------------------------------------------
create function public.update_settings(
  p_total_rounds int,
  p_categories   text[],
  p_max_players  int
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
      max_players  = p_max_players
  where id = v_room.id;
end;
$$;

revoke all on function public.update_settings(int, text[], int) from public, anon;
grant execute on function public.update_settings(int, text[], int) to authenticated;

-- ---------------------------------------------------------------------------
-- join_room (001) replaced: identical, except the limit is rooms.max_players.
-- ---------------------------------------------------------------------------
create or replace function public.join_room(p_code text, p_nickname text)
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

  -- Lock the room row so two players joining at once cannot exceed the limit.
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
  if v_count >= v_room.max_players then  -- changed: was 8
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

revoke all on function public.join_room(text, text) from public, anon;
grant execute on function public.join_room(text, text) to authenticated;
