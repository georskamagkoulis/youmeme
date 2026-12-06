-- 011_meme_images.sql
-- Image meme cards (decided 2026-12-06):
--   * a public Storage bucket "memes" for the images (webp only, max 200 KB;
--     the files are resized to 600px wide before upload, the bucket does not check that),
--   * the developer's meme images as cards (text = short Greek alt text),
--   * only cards WITH an image are dealt (text cards stay for a later text mode),
--   * round_results also returns the card's image.
-- The image files are uploaded by hand in the Supabase Dashboard
-- (Storage -> memes), with the exact file names used below.

-- ---------------------------------------------------------------------------
-- Storage bucket. "public = true" means anyone with the URL can view a file,
-- like any image on a website. Writing is a different matter: storage.objects
-- has RLS, and we add NO insert/update/delete policy, so no client can upload,
-- change or delete images. Only the Dashboard (admin) can.
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('memes', 'memes', true, 204800, array['image/webp'])  -- 200 KB per file, webp only
-- If the bucket was already made in the Dashboard, just apply these settings.
on conflict (id) do update
  set public             = excluded.public,
      file_size_limit    = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- ---------------------------------------------------------------------------
-- Image cards. image_url holds only the file name inside the bucket; the
-- client builds the full URL, so the database never stores the project URL.
-- ---------------------------------------------------------------------------
insert into public.meme_cards (text, image_url) values
  ('Τρία κεφάλια δράκου: δύο άγρια, το τρίτο χαζό με τη γλώσσα έξω', '001-3head-beast-dumbone.webp'),
  ('Ασπρόμαυρος ηλικιωμένος σηκώνει τα χέρια: absolute cinema', '002-absolute-cinema.webp'),
  ('Άντρας με κοστούμι κάνει ικανοποιημένη γκριμάτσα', '003-bateman-meme.webp'),
  ('Δύο μυώδη χέρια σε επική χειραψία', '004-biceps-meme.webp'),
  ('Φαλακρός άντρας με κοστούμι κλαίει', '005-big-shac-meme.webp'),
  ('Χαμογελαστός άντρας με κοστούμι ανοίγει τα χέρια', '006-suit-open-arms.webp'),
  ('Άντρας με κοστούμι κοιτάζει ένα χαρτί καχύποπτα', '007-looking-at-paper.webp'),
  ('Τύπος δείχνει τον κρόταφό του με πονηρό χαμόγελο', '008-think-about-it.webp'),
  ('Τύπος πιάνει το κεφάλι του σοκαρισμένος', '009-shocked.webp'),
  ('Παιδί με ποτήρι στο χέρι κοιτάζει αμήχανα', '010-kid-with-cup.webp'),
  ('Τύπος κοιτάζει μπερδεμένος, ερωτηματικά γύρω του', '011-question-marks.webp'),
  ('Λυπημένος τύπος κοιτάζει ένα άδειο πορτοφόλι', '013-cap-america-nomoney.webp'),
  ('Αυτοκίνητο στρίβει απότομα για την έξοδο την τελευταία στιγμή', '014-car-switching-lane-meme.webp'),
  ('Γάτα γράφει στο λάπτοπ', '015-cat-at-laptop.webp'),
  ('Χαρακτήρας βιντεοπαιχνιδιού πιάνει το κεφάλι του απελπισμένος', '016-cj-crying.webp'),
  ('Άντρας με μπίρα δείχνει την οθόνη: «αυτόν τον ξέρω!»', '017-dicaprio-meme.webp'),
  ('Σκύλος κοιτάζει τον ορίζοντα, έχει αποδεχτεί τη μοίρα του', '018-dog-acceptin-fate.webp'),
  ('Τρομαγμένος σκύλος κρατάει σταυρό και Βίβλο', '019-dog-withbible.webp'),
  ('«Κάν'' το ή τράβα 25» και ο τύπος κρατάει 25 κάρτες', '020-draw25-meme.webp'),
  ('Σώζουν το ένα παιδί, το άλλο έγινε σκελετός στον πάτο της πισίνας', '021-drowning-skeleton-meme.webp'),
  ('Τύπος κρατάει πινακίδα EXIT και δείχνει την πόρτα', '022-exit-meme.webp'),
  ('Άντρας στην αγχόνη ρωτάει: «Πρώτη φορά;»', '023-first-time-meme.webp'),
  ('Χαμογελαστός τύπος, πίσω του ο εαυτός του τρομαγμένος σαν φάντασμα', '024-friends-joey-ghost-behind.webp'),
  ('Σαγονάτος τύπος χαμογελάει με αυτοπεποίθηση', '025-giga-chad.webp'),
  ('Κοριτσάκι χαμογελάει πονηρά μπροστά σε σπίτι που καίγεται', '026-girl-explosion-behind.webp'),
  ('Τύπος κάνει peace χαμογελαστός δίπλα σε φρέσκο τάφο', '027-grave-meme.webp'),
  ('Ο Χάρος χτυπάει την επόμενη πόρτα', '028-grim-reaper.webp'),
  ('Επίσημη χειραψία, ο ένας με μαλλί και τσαντάκι μέσης', '029-guy-at-firm-handshake.webp'),
  ('Τύπος κάνει πίσω και εξαφανίζεται', '030-guy-dissappearing.webp'),
  ('Τύπος κρατάει ομπρέλα σε ζευγάρι που φιλιέται και κοιτάει το κινητό', '031-guy-holding-umbrella-on-couple.webp'),
  ('Τύπος γυρνάει να κοιτάξει άλλη, η κοπέλα του σοκαρισμένη', '032-guy-looking-at-woman-meme.webp'),
  ('Καρτούν τύπος πιάνει πονηρά τον φίλο του από τον ώμο', '033-guy-touching-friends-shoulder.webp'),
  ('Μαθητής σφίγγεται, φλέβα στο μέτωπο', '034-guy-with-vein-on-head.webp'),
  ('Άντρας κοιτάζει το χέρι του γεμάτο σκονάκια', '035-hand-with-blue-pen-notes.webp'),
  ('Χαρακτήρας βιντεοπαιχνιδιού: «here we go again»', '036-here-we-go-again.webp'),
  ('Παιδί με κόκκινη μπλούζα κάνει αμήχανο ψεύτικο χαμόγελο', '037-kid-red-shirt-weird-meme.webp'),
  ('Χιμπατζής τεντώνει το στόμα του σε χαμόγελο', '038-monkey-extending-smile.webp'),
  ('Κούκλα μαϊμού κοιτάζει αμήχανα στο πλάι', '039-monkey-red-hair.webp'),
  ('Μοναχικός άντρας περιμένει σε κούνια, μόνος παντού', '040-narcos-waiting.webp'),
  ('Άντρας βάζει μετάλλιο στον εαυτό του', '041-obama-awards-himself.webp'),
  ('Ανθρωπάκι-τουβλάκι λέει «wow»', '042-plauymobil-wow.webp'),
  ('Τύπος κάθεται μέσα σε φέρετρο σαν να μη συμβαίνει τίποτα', '043-reborn-from-death.webp'),
  ('Γάτα κλαίει και σηκώνει αντίχειρα', '044-sad-cat.webp'),
  ('Σεφ ρίχνει αλάτι με στιλ από ψηλά', '045-saltbae.webp'),
  ('Πράσινος όγκρος χαμογελάει πονηρά', '046-shreck-meme.webp'),
  ('Καρτούν μπαμπάς χάνεται πίσω στους θάμνους', '047-simpson-hiding-in-bush.webp'),
  ('Καρτούν μπαμπάς και γιος χαιρετιούνται πριν τον ύπνο', '048-sleep-dad-son-meme.webp'),
  ('Στρατιώτης τρώει όλα τα πυρά για να κοιμηθεί ήσυχος ο μικρός', '049-soldier-protects-kid-sleeping.webp'),
  ('Στρατιώτης με άδειο βλέμμα, τα έχει δει όλα', '050-solider-meme.webp'),
  ('Άντρας συγκινημένος: «son 😭»', '051-son-meme.webp'),
  ('Τύπος με ακουστικά σφίγγεται με κλειστά μάτια', '052-headphones-squint.webp'),
  ('Τύπος εξηγεί κάτι σε έναν τοίχο', '053-talking-to-wall.webp'),
  ('Φαλακρός άντρας σηκώνει το φρύδι', '054-therock-wink-meme.webp'),
  ('Τρεις Spider-Man δείχνουν ο ένας τον άλλον', '055-three-spidermen-meme.webp'),
  ('Παλαιστής εμφανίζεται απειλητικά πίσω από άλλον', '056-undertaker-from-behind.webp'),
  ('Τύπος ξυπνάει χάλια, μαλλί ανάκατο', '057-wakign-up-pillow-hair-messy.webp'),
  ('Χαστούκι πάνω στη σκηνή μιας απονομής', '058-will-smith-slap.webp'),
  ('Άντρας με κίτρινο κοστούμι κρυφοκοιτάζει πίσω από δέντρο', '060-yellowsuit-behindtree.webp');

-- ---------------------------------------------------------------------------
-- private.deal_cards: same rule as 010, but only cards that have an image.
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
    where m.image_url is not null    -- image cards only (new in 011)
      and not exists (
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

-- ---------------------------------------------------------------------------
-- public.round_results: same as 007, plus card_image. Adding a column changes
-- the return type, which "create or replace" cannot do: drop and create again.
-- ---------------------------------------------------------------------------
drop function public.round_results();

create function public.round_results()
returns table (
  submission_id uuid,
  card_text     text,
  card_image    text,
  nickname      text,
  votes         int,
  is_winner     boolean,
  is_mine       boolean
)
language plpgsql
stable
security definer
set search_path = ''
as $$
#variable_conflict use_column
declare
  v_uid  uuid := auth.uid();
  v_room public.rooms%rowtype;
begin
  select r.* into v_room
  from public.rooms r
  join public.players p on p.room_id = r.id
  where p.id = v_uid;

  if not found then
    raise exception using errcode = 'P0001', message = 'room_not_found';
  end if;

  -- Owners stay secret until voting has ended.
  if v_room.phase not in ('results', 'finished') then
    raise exception using errcode = 'P0001', message = 'wrong_phase';
  end if;

  return query
  with counted as (
    select s.id, m.text, m.image_url, pl.nickname, s.player_id, count(v.voter_id)::int as n
    from public.submissions s
    join public.meme_cards m on m.id = s.card_id
    join public.players pl   on pl.id = s.player_id
    left join public.votes v on v.submission_id = s.id
    where s.room_id = v_room.id and s.round_number = v_room.round_number
    group by s.id, m.text, m.image_url, pl.nickname, s.player_id
  )
  select c.id, c.text, c.image_url, c.nickname, c.n,
         c.n > 0 and c.n = (select max(n) from counted),
         c.player_id = v_uid
  from counted c
  order by c.n desc, c.nickname;
end;
$$;

-- A new function: grants must be given again.
revoke all on function public.round_results() from public, anon;
grant execute on function public.round_results() to authenticated;
