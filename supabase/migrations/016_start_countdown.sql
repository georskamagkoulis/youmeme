-- 016_start_countdown.sql
-- A "3, 2, 1" countdown on every phone when a game starts.
--
-- start_game (012) is replaced by an identical copy, except that round 1 gets
-- 48 seconds instead of 45. The client shows the countdown while more than 45
-- seconds are left in round 1, so nobody loses choosing time, and every phone
-- (also after a refresh) counts from the same server time: rooms.phase_ends_at.
-- Nothing else changes: later rounds still get 45 seconds (after_results, 008/010).

create or replace function public.start_game(
  p_total_rounds int    default 7,
  p_categories   text[] default array['general']
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid        uuid := auth.uid();
  v_room       public.rooms;
  v_active     int;
  v_situation  bigint;
  v_categories text[];
  v_available  int;
begin
  v_room := private.lock_my_room(v_uid);
  perform private.refresh_activity(v_room.id);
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

  -- Clean the list: no nulls, no duplicates, only categories that exist.
  select array_agg(c.id order by c.sort_order) into v_categories
  from public.categories c
  where c.id = any (p_categories);

  if v_categories is null
     or cardinality(v_categories) > 10  -- same limit as the rooms.categories check
     or cardinality(v_categories) <>(select count(distinct x) from unnest(p_categories) x where x is not null)
     or exists (select 1 from unnest(p_categories) x where x is null) then
    raise exception using errcode = 'P0001', message = 'invalid_categories';
  end if;

  -- Enough situations for every round (situations never repeat in a game).
  select count(*) into v_available
  from public.situation_cards
  where category_id = any (v_categories);

  if v_available < p_total_rounds then
    raise exception using errcode = 'P0001', message = 'not_enough_situations';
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

  -- Before pick_situation, which reads the room's categories.
  update public.rooms set categories = v_categories where id = v_room.id;

  v_situation := private.pick_situation(v_room.id, 1);
  perform private.deal_cards(v_room.id, 1);

  update public.rooms
  set phase                = 'choose',
      round_number         = 1,
      total_rounds         = p_total_rounds,
      current_situation_id = v_situation,
      phase_ends_at        = now() + interval '48 seconds'  -- changed: 45 + 3 for the countdown
  where id = v_room.id;
end;
$$;
