-- 003_cards_and_hands.sql
-- Card decks (situations + meme cards) and each player's hand.
-- The decks are public to signed-in users; WHO holds which card is secret.

-- ---------------------------------------------------------------------------
-- Card decks
-- ---------------------------------------------------------------------------
create table public.situation_cards (
  id   bigint generated always as identity primary key,
  text text not null check (char_length(btrim(text)) between 1 and 200)
);

create table public.meme_cards (
  id        bigint generated always as identity primary key,
  text      text not null check (char_length(btrim(text)) between 1 and 120),
  image_url text  -- null in the MVP (text-only cards)
);

-- 001 left this column without a foreign key because the table did not exist yet.
alter table public.rooms
  add constraint rooms_current_situation_fk
  foreign key (current_situation_id) references public.situation_cards (id) on delete set null;

-- ---------------------------------------------------------------------------
-- Hands: which meme cards each player holds in a room.
-- Primary key (room_id, card_id) => a card can be dealt only once per game.
-- ("Play again" in the same room must delete that room's hand rows first.)
-- ---------------------------------------------------------------------------

-- Lets hands reference (player, room) together, so a hand row's room
-- is always the room that player is actually in.
alter table public.players
  add constraint players_id_room_key unique (id, room_id);

create table public.hands (
  room_id     uuid   not null references public.rooms (id)      on delete cascade,
  player_id   uuid   not null,
  card_id     bigint not null references public.meme_cards (id) on delete cascade,
  used        boolean not null default false,  -- true once played in a round
  dealt_round int    not null default 1 check (dealt_round >= 1),
  primary key (room_id, card_id),
  foreign key (player_id, room_id) references public.players (id, room_id) on delete cascade
);

create index hands_player_idx on public.hands (room_id, player_id);

-- ---------------------------------------------------------------------------
-- Row Level Security
-- No insert/update/delete policies => clients cannot write.
-- Dealing and playing cards will happen only inside security-definer RPCs.
-- ---------------------------------------------------------------------------
alter table public.situation_cards enable row level security;
alter table public.meme_cards      enable row level security;
alter table public.hands           enable row level security;

create policy situation_cards_select on public.situation_cards
  for select to authenticated
  using (true);

create policy meme_cards_select on public.meme_cards
  for select to authenticated
  using (true);

-- Hidden information: you see ONLY your own hand, never anyone else's.
create policy hands_select_own on public.hands
  for select to authenticated
  using (player_id = (select auth.uid()));

revoke all on public.situation_cards, public.meme_cards, public.hands from anon, authenticated;
grant select on public.situation_cards, public.meme_cards, public.hands to authenticated;
