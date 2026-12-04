-- 005_start_game.sql
-- Dealing cards and the lobby -> choose transition.

-- ---------------------------------------------------------------------------
-- private.deal_cards: refill every player's hand in a room to 7 unused cards.
-- Cards already dealt in this room (used or not) are never dealt again.
-- The caller must already hold a lock on the room row.
-- ---------------------------------------------------------------------------
create function private.deal_cards(p_room_id uuid, p_round int)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  hand_size constant int := 7;
  v_player   uuid;
  v_need     int;
  v_inserted int;
begin
  -- All players, also inactive ones, so a player who rejoins has a full hand.
  for v_player in
    select id from public.players where room_id = p_room_id order by joined_at, id
  loop
    select hand_size - count(*) into v_need
    from public.hands
    where room_id = p_room_id and player_id = v_player and not used;

    continue when v_need <= 0;

    insert into public.hands (room_id, player_id, card_id, dealt_round)
    select p_room_id, v_player, m.id, p_round
    from public.meme_cards m
    where not exists (
      select 1 from public.hands h where h.room_id = p_room_id and h.card_id = m.id
    )
    order by random()
    limit v_need;

    get diagnostics v_inserted = row_count;
    if v_inserted < v_need then
      raise exception using errcode = 'P0001', message = 'deck_empty';
    end if;
  end loop;
end;
$$;

-- New functions are executable by PUBLIC by default: close that.
revoke all on function private.deal_cards(uuid, int) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- public.start_game: host moves the room from lobby to the first choose phase.
-- Everything happens in one transaction: if any step fails, nothing changes.
-- ---------------------------------------------------------------------------
create function public.start_game(p_total_rounds int default 7)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid       uuid := auth.uid();
  v_room      public.rooms%rowtype;
  v_active    int;
  v_situation bigint;
begin
  if v_uid is null then
    raise exception using errcode = 'P0001', message = 'not_authenticated';
  end if;

  -- The caller's room, locked so two "start" taps cannot both run.
  select r.* into v_room
  from public.rooms r
  join public.players p on p.room_id = r.id
  where p.id = v_uid
  for update of r;

  if not found then
    raise exception using errcode = 'P0001', message = 'room_not_found';
  end if;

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

  select id into v_situation
  from public.situation_cards
  order by random()
  limit 1;

  if v_situation is null then
    raise exception using errcode = 'P0001', message = 'deck_empty';
  end if;

  -- Fresh game: clear old hands and scores.
  delete from public.hands where room_id = v_room.id;
  update public.players set score = 0 where room_id = v_room.id;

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

revoke all on function public.start_game(int) from public, anon;
grant execute on function public.start_game(int) to authenticated;
