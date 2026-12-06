-- 013_leave_running_game.sql
-- A player may now leave a game that is running (before: only lobby, finished
-- or paused). The client calls leave_room when the app was closed and opened
-- again, so nobody is pulled back into an old game.
--
-- What happens when a player leaves mid-game:
--   * their players row is deleted; hands, submissions, votes and presence go
--     with it (all foreign keys are "on delete cascade"). So their card of this
--     round disappears, and votes for that card disappear too.
--   * the host role moves to another player (connected ones first);
--   * the last player out deletes the room;
--   * then the usual disconnect rules run (private.refresh_activity, 009):
--     fewer than 3 connected -> pause; everyone left has played/voted -> move on.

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

  -- Changed: no more 'already_in_game'. Leaving is allowed in every phase.

  delete from public.players where id = p_uid;

  if v_room.host_player_id = p_uid then
    select id into v_new_host
    from public.players
    where room_id = v_room.id
    order by is_active desc, joined_at, id
    limit 1;

    if v_new_host is null then
      delete from public.rooms where id = v_room.id;
      return;
    end if;

    update public.rooms set host_player_id = v_new_host where id = v_room.id;
  end if;

  -- New: a running game reacts at once (pause, or stop waiting for this player).
  if v_room.phase in ('choose', 'vote', 'results') then
    perform private.refresh_activity(v_room.id);
  end if;
end;
$$;

revoke all on function private.leave_current_room(uuid) from public, anon, authenticated;
