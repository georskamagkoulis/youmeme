-- 019_new_situations_next_game.sql
-- "Play again" no longer repeats the situations of the game just played.
--   * room_last_situations: the situations of the room's previous game,
--   * play_again copies them there before it clears the finished game,
--   * pick_situation picks situations NOT in that list first, then (only if
--     the chosen categories run out) the old ones, so a game never gets stuck.
-- Meme cards are unchanged.

-- ---------------------------------------------------------------------------
-- The previous game's situations, per room. Clients never need it:
-- RLS on, no policies (same as room_situations in 008).
-- ---------------------------------------------------------------------------
create table public.room_last_situations (
  room_id      uuid   not null references public.rooms (id) on delete cascade,
  situation_id bigint not null references public.situation_cards (id) on delete cascade,
  primary key (room_id, situation_id)
);

alter table public.room_last_situations enable row level security;
revoke all on public.room_last_situations from anon, authenticated;

-- ---------------------------------------------------------------------------
-- private.pick_situation: same as 012, but situations from the previous game
-- come last ("false" sorts before "true", then random within each group).
-- ---------------------------------------------------------------------------
create or replace function private.pick_situation(p_room_id uuid, p_round int)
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
  join public.rooms r on r.id = p_room_id
  where sc.category_id = any (r.categories)
    and not exists (
      select 1 from public.room_situations rs
      where rs.room_id = p_room_id and rs.situation_id = sc.id
    )
  order by
    exists (                                   -- new in 019
      select 1 from public.room_last_situations ls
      where ls.room_id = p_room_id and ls.situation_id = sc.id
    ),
    random()
  limit 1;

  if v_situation is null then
    raise exception using errcode = 'P0001', message = 'deck_empty';
  end if;

  insert into public.room_situations (room_id, round_number, situation_id)
  values (p_room_id, p_round, v_situation);

  return v_situation;
end;
$$;

revoke all on function private.pick_situation(uuid, int) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- public.play_again: same as 008, but first remembers this game's situations.
-- ---------------------------------------------------------------------------
create or replace function public.play_again()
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

  -- New in 019: the game just played replaces the remembered one.
  delete from public.room_last_situations where room_id = v_room.id;
  insert into public.room_last_situations (room_id, situation_id)
  select room_id, situation_id from public.room_situations where room_id = v_room.id;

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

revoke all on function public.play_again() from public, anon;
grant execute on function public.play_again() to authenticated;
