-- 017_kick_player.sql
-- The host can remove a player from the room, in the lobby only (e.g. someone
-- who joined by mistake). During a game nobody can be kicked: that would
-- change the cards and votes of a running round.
--
-- The kicked player is removed exactly like a player who leaves
-- (private.leave_current_room, 013). Their phone notices through Realtime
-- (players table) that they are no longer a member and goes back home.
-- They may join again with the code: it is a game among friends.

create function public.kick_player(p_player_id uuid)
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

  if v_room.phase <> 'lobby' then
    raise exception using errcode = 'P0001', message = 'wrong_phase';
  end if;

  if p_player_id is null or p_player_id = v_uid then
    raise exception using errcode = 'P0001', message = 'cannot_kick_self';
  end if;

  -- Only a player of THIS room.
  if not exists (
    select 1 from public.players where id = p_player_id and room_id = v_room.id
  ) then
    raise exception using errcode = 'P0001', message = 'player_not_found';
  end if;

  -- The room row is already locked by us (same transaction), so this is safe.
  perform private.leave_current_room(p_player_id);
end;
$$;

revoke all on function public.kick_player(uuid) from public, anon;
grant execute on function public.kick_player(uuid) to authenticated;
