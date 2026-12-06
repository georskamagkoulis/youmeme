-- 014_round_progress.sql
-- "Περιμένουμε 2 ακόμα (3/5)": how many connected players have already
-- played a card (choose phase) or voted (vote phase) in the current round.
--
-- Secrecy (CLAUDE.md rule 2): this returns only two NUMBERS. It never says
-- which card anyone played or who voted for what, so it is safe to show
-- during the choose phase. RLS on submissions/votes is unchanged.
--
-- Counts only ACTIVE players, the same rule the server uses to move on
-- (private.refresh_activity, 009): a disconnected player is not waited for.
-- Outside choose/vote (or when not in a room) it returns no row.

create function public.round_progress()
returns table (done int, total int)
language sql
stable
security definer
set search_path = ''
as $$
  select
    count(*) filter (
      where (r.phase = 'choose' and exists (
               select 1 from public.submissions s
               where s.room_id = r.id and s.round_number = r.round_number and s.player_id = p.id))
         or (r.phase = 'vote' and exists (
               select 1 from public.votes v
               where v.room_id = r.id and v.round_number = r.round_number and v.voter_id = p.id))
    )::int as done,
    count(*)::int as total
  from public.players me
  join public.rooms r   on r.id = me.room_id
  join public.players p on p.room_id = r.id and p.is_active
  where me.id = (select auth.uid())
    and r.phase in ('choose', 'vote')
  group by r.id;
$$;

revoke all on function public.round_progress() from public, anon;
grant execute on function public.round_progress() to authenticated;
