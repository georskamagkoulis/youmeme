-- 022_server_now.sql
-- The server's current time, so each phone can measure how wrong its own
-- clock is. Before this, a phone 20 seconds behind showed 20 extra seconds
-- on every timer (and "23" instead of "3" in the start countdown).
--
-- No tables are touched and nothing secret is returned. Deadlines are still
-- checked only on the server; this is just for what the timers show.
--
-- clock_timestamp() = the real time right now (now() = when the transaction began).

create function public.server_now()
returns timestamptz
language sql
volatile
set search_path = ''
as $$
  select clock_timestamp();
$$;

revoke all on function public.server_now() from public, anon;
grant execute on function public.server_now() to authenticated;
