-- 010_deal_per_player.sql
-- New dealing rule (decided 2026-12-06):
--   * a player never gets back a card they already held in this game,
--   * another player MAY get that card later,
--   * a card is never in two hands at the same time.
-- Before: a card was dealt only once per game in the whole room.

-- ---------------------------------------------------------------------------
-- hands: the key now includes the player, so the same card can appear
-- once per player (not once per room).
-- ---------------------------------------------------------------------------
alter table public.hands drop constraint hands_pkey;
alter table public.hands add primary key (room_id, player_id, card_id);

-- At most one UNUSED copy of a card per room = never in two hands at once.
-- (A partial unique index: the rule only applies to rows where "not used".)
create unique index hands_one_holder_idx
  on public.hands (room_id, card_id)
  where not used;

-- Safety net: two submissions in the same round never have the same card
-- (would break voting). The index above already makes this impossible.
create unique index submissions_one_card_per_round_idx
  on public.submissions (room_id, round_number, card_id);

-- ---------------------------------------------------------------------------
-- private.deal_cards: refill every player's hand in a room to 7 unused cards.
-- A card can be dealt to a player if
--   * that player never held it in this game, and
--   * nobody holds it right now (unused in another hand).
-- The caller must already hold a lock on the room row.
-- ---------------------------------------------------------------------------
create or replace function private.deal_cards(p_room_id uuid, p_round int)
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
      select 1 from public.hands h
      where h.room_id = p_room_id
        and h.card_id = m.id
        and (h.player_id = v_player  -- this player had it before
             or not h.used)          -- someone holds it right now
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

revoke all on function private.deal_cards(uuid, int) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- private.begin_vote: same as 006, but the "mark as used" update now also
-- filters by player. With the new key the same card_id can exist in other
-- players' (used) rows, and those must not be touched.
-- ---------------------------------------------------------------------------
create or replace function private.begin_vote(p_room_id uuid, p_round int)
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
    where room_id = p_room_id and player_id = v_player and card_id = v_card;
  end loop;

  update public.rooms
  set phase = 'vote',
      phase_ends_at = now() + interval '30 seconds'
  where id = p_room_id;
end;
$$;

revoke all on function private.begin_vote(uuid, int) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- private.after_results: same as 008, but "are there enough cards?" is no
-- longer a simple count (it depends on who held what). Instead we TRY to
-- deal: if the deck cannot refill every hand, the inner block is undone
-- and the game ends cleanly instead of getting stuck.
-- (pick_situation is inside the block too, so running out of situations
-- now also ends the game instead of raising an error.)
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
  v_situation bigint;
begin
  select * into v_room from public.rooms where id = p_room_id;

  if v_room.round_number < v_room.total_rounds then
    v_next := v_room.round_number + 1;

    -- A block with "exception" works like try/catch: if it fails, every
    -- change made inside it (new hand rows, new situation) is rolled back.
    begin
      perform private.deal_cards(p_room_id, v_next);
      v_situation := private.pick_situation(p_room_id, v_next);

      -- Last, so clients refetching on this change already find their new cards.
      update public.rooms
      set phase                = 'choose',
          round_number         = v_next,
          current_situation_id = v_situation,
          phase_ends_at        = now() + interval '45 seconds'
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
