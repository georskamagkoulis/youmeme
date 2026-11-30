-- 002_realtime_and_leave.sql
-- Realtime notifications for rooms/players, and an explicit leave_room RPC.

-- Realtime: send row changes of these tables to subscribed clients.
-- Clients still receive only rows that RLS allows them to read.
alter publication supabase_realtime add table public.rooms, public.players;

-- Leave the current room (lobby or finished only).
-- Host passes to the earliest remaining player, or the empty room is deleted.
create function public.leave_room()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception using errcode = 'P0001', message = 'not_authenticated';
  end if;
  perform private.leave_current_room(v_uid);
end;
$$;

revoke all on function public.leave_room() from public, anon;
grant execute on function public.leave_room() to authenticated;
