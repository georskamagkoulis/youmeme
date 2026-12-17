-- 020_meme_decks.sql
-- Meme decks (decided 2026-12-17): meme cards are grouped by where they come from.
--   * three decks: eft_mazi (Εφτά μαζί), greek_media (Ελληνικά media), ksena (Ξένα memes),
--   * the 58 image cards from 011 all come from the ksena folder -> deck 'ksena',
--   * 30 new image cards: 15 eft_mazi, 6 greek_media, 9 ksena (only the ksena
--     files that were not already in 011).
-- Nothing else changes: deal_cards (011) still deals every card that has an
-- image, in random order, with the same rules. The deck is only a label for now.
-- The image files (061-090) are uploaded by hand in the Dashboard
-- (Storage -> memes), with the exact file names used below.

-- ---------------------------------------------------------------------------
-- meme_decks: public to signed-in users, read only (like categories in 012).
-- ---------------------------------------------------------------------------
create table public.meme_decks (
  id         text primary key check (id ~ '^[a-z_]{1,30}$'),
  name       text not null check (char_length(btrim(name)) between 1 and 30),
  sort_order int  not null default 0
);

alter table public.meme_decks enable row level security;

create policy meme_decks_select on public.meme_decks
  for select to authenticated
  using (true);

revoke all on public.meme_decks from anon, authenticated;
grant select on public.meme_decks to authenticated;

insert into public.meme_decks (id, name, sort_order) values
  ('eft_mazi',    'Εφτά μαζί',      1),
  ('greek_media', 'Ελληνικά media', 2),
  ('ksena',       'Ξένα memes',     3);

-- ---------------------------------------------------------------------------
-- meme_cards.deck_id: which deck a card belongs to. Text cards (004) stay null.
-- ---------------------------------------------------------------------------
alter table public.meme_cards
  add column deck_id text references public.meme_decks (id);

-- The old image cards (011) are all from the ksena folder. Runs BEFORE the
-- new inserts, so it only touches the old cards.
update public.meme_cards
set deck_id = 'ksena'
where image_url is not null;

-- ---------------------------------------------------------------------------
-- New image cards. "where not exists" skips a file that is already a card,
-- so no card is ever added twice (also if this file is run again by mistake).
-- ---------------------------------------------------------------------------
insert into public.meme_cards (deck_id, text, image_url)
select v.deck_id, v.text, v.image_url
from (values
  -- Εφτά μαζί
  ('eft_mazi', 'Ο Φώτης αράζει στην καρέκλα με κλειστά μάτια, άνετος', '061-fotis-biraria-kleista-matia.webp'),
  ('eft_mazi', 'Ο Μάρκος κρατάει ένα πεντάευρο: «δεν έχω ρέστα»', '062-markos-den-exo-resta.webp'),
  ('eft_mazi', 'Ο Ρούλης σκέφτεται φαΐ, ένα ταψί ψητό στο συννεφάκι', '063-roulis-fai-taksi.webp'),
  ('eft_mazi', 'Ο Φώτης κοιτάζει ένα άδειο ποτήρι σαν επιστήμονας', '064-fotis-potiri-iq.webp'),
  ('eft_mazi', 'Ο Φώτης ξεπροβάλλει γυμνός από την πόρτα του μπάνιου, σοκαρισμένος', '065-fotis-me-exeteftasei.webp'),
  ('eft_mazi', 'Ο Φώτης με καπέλο σκύβει πάνω από το σκαμπό στο μπαρ', '066-fotis-mykonos.webp'),
  ('eft_mazi', 'Ο Φώτης με γυαλιά ηλίου και ασημί σακάκι, ξάπλα στο μπαρ', '067-fotis-rouvas-biraria.webp'),
  ('eft_mazi', 'Ο Φώτης με ριγέ μπλούζα και ακουστικά, στόμα ανοιχτό', '068-fotis-stoma-anoixto.webp'),
  ('eft_mazi', 'Ο Μάκης εξηγεί έξαλλος: «εγώ δεν έχω πληρωθεί»', '069-makis-den-exo-plirosi.webp'),
  ('eft_mazi', 'Ο Μάκης ξεβράκωτος σε σχολική τάξη, κάνει σαν γατόπαρδος', '070-makis-gatopardos.webp'),
  ('eft_mazi', 'Ο Μάκης ξάπλα στον καναπέ στα σκοτάδια, με το κινητό στο αυτί', '071-makis-ksapla-skotadi.webp'),
  ('eft_mazi', 'Ο Μάκης με μπουρνούζι και μποξεράκι κοιτάζει καχύποπτα', '072-makis-mpournouzi.webp'),
  ('eft_mazi', 'Ο Μάκης κάνει όπλο με τα χέρια δίπλα στο αμάξι', '073-makis-oplo.webp'),
  ('eft_mazi', 'Ο Μάκης με φόρμα χαμογελάει τρελά και κάνει peace', '074-makis-proponitis-peace.webp'),
  ('eft_mazi', 'Ο Θανάσης κοιτάζει σκεπτικός ένα μοντέλο του ηλιακού συστήματος', '075-thanasis-iliako-systima.webp'),
  -- Ελληνικά media
  ('greek_media', 'Τύπος με μικρόφωνο podcast: «Nootropia, read a book»', '076-nootropia-read-a-book.webp'),
  ('greek_media', 'Ασπρόμαυρος τύπος χωρίς μπλούζα ανοίγει τα χέρια: absolute νοοτροπία', '077-absolute-nootropia.webp'),
  ('greek_media', 'Ο Μπαρτζώκας ως Μόνα Λίζα σε χρυσή κορνίζα', '078-bartzokas-mona-lisa.webp'),
  ('greek_media', 'Τύπος με κόκκινη μπαντάνα κρατάει Biscoff: «No risko no biscof»', '079-no-risk-no-bisk.webp'),
  ('greek_media', 'Τύπος με πετσέτα στον ώμο χαιρετάει στρατιωτικά: «Respect brow»', '080-respect-brow.webp'),
  ('greek_media', 'Ο Ροντινέι σηκώνει ποτήρι κρασί μέσα στο αεροπλάνο', '081-rodinei-aeroplano.webp'),
  -- Ξένα memes (only the files that were not already cards in 011)
  ('ksena', 'Ο Άντονι κοιτάζει σοβαρός και απειλητικά', '082-antony-meme.webp'),
  ('ksena', 'Ο Μπαλοτέλι δείχνει τη μπλούζα του: «Why always me?»', '083-balotelli-why-always-me.webp'),
  ('ksena', 'Ο Κιελίνι τραβάει τον Σάκα από τη φανέλα', '084-chiellini-saka.webp'),
  ('ksena', 'Ο Κριστιάνο κάνει νόημα με το χέρι: «calma, calma»', '085-cristiano-calma.webp'),
  ('ksena', 'Ο Μαγκουάιρ πανηγυρίζει γονατιστός, κλείνει τα αυτιά του', '086-maguire-celebration.webp'),
  ('ksena', 'Ο Κλοπ χαιρετάει: «I cried, to be honest»', '087-klopp-i-cried.webp'),
  ('ksena', 'Ο Μουρίνιο στον πάγκο κάνει «έλα μωρέ» σε παίκτη', '088-mourinho-solbakken.webp'),
  ('ksena', 'Πορτρέτο του Σαίξπηρ με κόκκινο βέλος: «Is Shakespeare really dead?»', '089-shakespeare-meme.webp'),
  ('ksena', 'Τύπος με τεράστιο σγουρό μαλλί και φανέλα της Γιουνάιτεντ μιλάει στην κάμερα', '090-united-stand.webp')
) as v (deck_id, text, image_url)
where not exists (
  select 1 from public.meme_cards m where m.image_url = v.image_url
);
