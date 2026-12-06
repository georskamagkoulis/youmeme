-- 012_categories.sql
-- Situation categories (decided 2026-12-06):
--   * two categories: Γενικά (general) and Φοιτητές (students),
--   * the developer's situations replace the 30 draft ones from 004 (deleted),
--   * the host picks one or both in the lobby; start_game stores the choice
--     in rooms.categories and pick_situation only picks from those.
-- Meme cards are shared by all categories (unchanged).
--
-- Deleting the old situations: room_situations rows that point to them are
-- deleted too (on delete cascade, 008) and rooms.current_situation_id becomes
-- null (on delete set null, 003). Run this when no game is in progress.

-- ---------------------------------------------------------------------------
-- categories: public to signed-in users (the lobby shows their names).
-- ---------------------------------------------------------------------------
create table public.categories (
  id         text primary key check (id ~ '^[a-z_]{1,30}$'),
  name       text not null check (char_length(btrim(name)) between 1 and 30),
  sort_order int  not null default 0
);

alter table public.categories enable row level security;

create policy categories_select on public.categories
  for select to authenticated
  using (true);

revoke all on public.categories from anon, authenticated;
grant select on public.categories to authenticated;

insert into public.categories (id, name, sort_order) values
  ('general',  'Γενικά',   1),
  ('students', 'Φοιτητές', 2);

-- ---------------------------------------------------------------------------
-- situation_cards: every situation belongs to one category.
-- ---------------------------------------------------------------------------
alter table public.situation_cards
  add column category_id text references public.categories (id);

delete from public.situation_cards;  -- the 30 drafts from 004

-- The developer's lists. Φοιτητές: #16 was empty, #27 (LinkedIn) is already
-- Γενικά #6, #1 has a small grammar fix.
insert into public.situation_cards (category_id, text) values
  ('general', 'Όταν έχεις 1 ευρώ στο λογαριασμό και βλέπεις ομαδική Ibiza 2027'),  -- Γ1
  ('general', 'Όταν στέλνεις μήνυμα και δεν το διαβάζει ποτέ'),  -- Γ2
  ('general', 'Όταν στέλνεις μήνυμα και σε αφήνει like'),  -- Γ3
  ('general', 'Όταν η μουσική είναι τόσο χάλια που απλά χορεύεις για τα λεφτά σου'),  -- Γ4
  ('general', 'Όταν ο μπρο λέει "έρχομαι σε 5 λεπτά" και περνάνε 45'),  -- Γ5
  ('general', 'Όταν ο άνεργος μπρο μιλάει για LinkedIn και σοβαρά πράγματα'),  -- Γ6
  ('general', 'Όταν κανονίζετε έξοδο και όλοι στο γκρουπ διαβάζουν και κανείς δεν απαντά'),  -- Γ7
  ('general', 'Όταν ο μπρο σου χρωστάει 20 ευρώ και σου λέει "τα έχουμε"'),  -- Γ8
  ('general', 'Όταν ο μπρο σου λέει "έχω μια ιδέα για business" και είναι 3 το πρωί'),  -- Γ9
  ('general', 'Όταν η κάρτα απορρίπτεται μπροστά στο ταμείο'),  -- Γ10
  ('general', 'Όταν είσαι άφραγκος και ο μπρο λέει "πάμε για ένα ποτό"'),  -- Γ11
  ('general', 'Όταν το crush σου ανεβάζει story με άλλον'),  -- Γ12
  ('general', 'Όταν γράφεις μήνυμα, το σβήνεις, το ξαναγράφεις και τελικά στέλνεις "τι κάνεις;"'),  -- Γ13
  ('general', 'Όταν σου απαντάει με "χαχα" και τίποτα άλλο'),  -- Γ14
  ('general', 'Όταν σε βάζουν στο friendzone και λένε "είσαι σαν αδερφός μου"'),  -- Γ15
  ('general', 'Όταν βλέπεις ότι η πρώην σου έκανε glow up'),  -- Γ16
  ('general', 'Όταν ο φίλος σου λέει "θα κάνω lock in από Δευτέρα" και είναι Κυριακή βράδυ'),  -- Γ17
  ('general', 'Όταν ο μπρο σου κάνει crash out επειδή του άργησε το delivery'),  -- Γ18
  ('general', 'Όταν ο μπρο σου φλεξάρει aura που δεν έχει'),  -- Γ19
  ('general', 'Όταν σου στέλνουν reel που σε περιγράφει απόλυτα και νιώθεις προδομένος'),  -- Γ20
  ('general', 'Όταν ο μπρο σου στέλνει 40 reels στις 3 το πρωί και γελάς μόνος σου'),  -- Γ21
  ('general', 'Όταν ανοίγεις το TikTok για 5 λεπτά και βγαίνεις στις 4 το πρωί'),  -- Γ22
  ('general', 'Όταν το TikTok σου βγάζει ακριβώς αυτό που σκεφτόσουν πριν 2 λεπτά'),  -- Γ23
  ('general', 'Όταν ανεβάζεις story και το είδαν όλοι εκτός από αυτόν που ήθελες'),  -- Γ24
  ('general', 'Όταν δεν έχεις κανένα like και διαγράφεις το post σε 2 λεπτά'),  -- Γ25
  ('general', 'Όταν σε κάνουν tag σε φωτογραφία που δεν ήθελες να δει κανείς'),  -- Γ26
  ('general', 'Όταν ο μπρο σου αφήνει σε "διαβάστηκε" τον πιο σοβαρό σου μονόλογο'),  -- Γ27
  ('general', 'Όταν βλέπεις μπρο να κάνει glazing σε κάποιον που ξέρει ότι δεν αξίζει'),  -- Γ28
  ('general', 'Όταν η παρέα σου μιλάει για κάτι που έγινε στο group και δεν ήσουν μέσα'),  -- Γ29
  ('general', 'Όταν λες "είμαι μια χαρά" και είσαι χάλια'),  -- Γ30
  ('general', 'Όταν ξεκινάς να βλέπεις μία σειρά "μόνο ένα επεισόδιο" και βλέπεις ήδη το έβδομο'),  -- Γ31
  ('general', 'Όταν ο μπρο λέει "μια βόλτα μόνο" και γυρνάς 6 το πρωί'),  -- Γ32
  ('general', 'Όταν το ποτό στο μαγαζί κοστίζει όσο το φαγητό σου όλη μέρα'),  -- Γ33
  ('general', 'Όταν ο DJ βάζει το κομμάτι που ήθελες και όλοι σε κοιτάνε'),  -- Γ34
  ('general', 'Όταν ξυπνάς με hangover και θυμάσαι τι είπες στο group chat'),  -- Γ35
  ('general', 'Όταν είσαι στο πάρτι και ο μόνος που ξέρεις έχει φύγει'),  -- Γ36
  ('general', 'Όταν ο φίλος σου φέρνει καινούργια γκόμενα και ήδη λέει "σοβαρό είναι"'),  -- Γ37
  ('general', 'Όταν η μάνα σου ρωτάει "έφαγες;" ενώ μόλις τελείωσες φαγητό'),  -- Γ38
  ('general', 'Όταν η μάνα σου λέει "έχω βάλει κάτι στην άκρη για σένα" και είσαι 25'),  -- Γ39
  ('general', 'Όταν ο πατέρας σου εξηγεί πώς ήταν στην εποχή του'),  -- Γ40
  ('general', 'Όταν το wifi πέφτει και η οικογένεια ξαφνικά θυμάται ότι υπάρχεις'),  -- Γ41
  ('general', 'Όταν το κινητό σου έχει 1% και πρέπει να καλέσεις ταξί'),  -- Γ42
  ('general', 'Όταν ξεχνάς τον ήχο τέρμα και χτυπάει το κινητό μέσα στην ησυχία'),  -- Γ43
  ('general', 'Όταν το αφεντικό σου λέει "είμαστε σαν οικογένεια" και δεν πληρώνει υπερωρίες'),  -- Γ44
  ('general', 'Όταν σε ρωτάνε στη συνέντευξη "πού βλέπεις τον εαυτό σου σε 5 χρόνια"'),  -- Γ45
  ('general', 'Όταν ξυπνάς Δευτέρα και θυμάσαι ότι είναι μόλις Δευτέρα'),  -- Γ46
  ('general', 'Όταν λες "από αύριο ξεκινάω γυμναστήριο" και είναι ήδη 12 το βράδυ'),  -- Γ47
  ('general', 'Όταν ψάχνεις παρκινγκ 40 λεπτά για να φας 10'),  -- Γ48
  ('general', 'Όταν βλέπεις τον μπρο σου να κάνει side quest στη μέση της εξόδου'),  -- Γ49
  ('general', 'Όταν όλη η παρέα φωνάζει "6-7" και εσύ δεν έχεις ιδέα τι γίνεται'),  -- Γ50
  ('general', 'Όταν χαλάς το καλό σου outfit σε μια κακή μέρα'),  -- Γ51
  ('general', 'Όταν φοράς άσπρα και ρίχνεις πάνω σου τον καφέ'),  -- Γ52
  ('general', 'Όταν ζητάς τον αριθμό της και απλά τρέχει'),  -- Γ53
  ('general', 'Όταν βλέπεις στο 5ο ποτό τον μπρο που θα σε γυρίσει σπίτι'),  -- Γ54
  ('general', 'Όταν στην υποδοχή σας λένε "είμαστε γεμάτοι" και η επόμενη παρέα μπαίνει'),  -- Γ55
  ('general', 'Όταν σου λέει "είσαι το καλύτερο παιδί, αλλά..."'),  -- Γ56
  ('general', 'Όταν έχεις ήδη μια κακή μέρα και σου λέει "Θέλω να μιλήσουμε"'),  -- Γ57
  ('general', 'Όταν τρέχεις να προλάβεις το λεωφορείο και τρως πόρτα'),  -- Γ58
  ('general', 'Όταν λες "ας κοιμηθώ άλλα 5 λεπτά" και περνάνε 3 ώρες'),  -- Γ59
  ('general', 'Όταν σε έχουν στήσει ήδη μισή ώρα και σου λένε "τελικά δεν θα έρθουμε"'),  -- Γ60
  ('general', 'Όταν σου ρίχνουν πακέτο μισή ώρα πριν βγείτε'),  -- Γ61
  ('students', 'Όταν ο καθηγητής αναφέρει τη λέξη "προθεσμία"'),  -- Φ1
  ('students', 'Όταν σε κόψει με 4.5'),  -- Φ2
  ('students', 'Όταν πας να δώσεις το ίδιο μάθημα για 3η φορά'),  -- Φ3
  ('students', 'Όταν σου λένε πάμε για καφέ αντί για σχολή'),  -- Φ4
  ('students', 'Όταν ο καθηγητής απλά διαβάζει διαφάνειες'),  -- Φ5
  ('students', 'Όταν έχεις διάλεξη 9 το πρωί'),  -- Φ6
  ('students', 'Όταν στέλνει φαγητό η μάνα'),  -- Φ7
  ('students', 'Όταν το crush σου μιλάει με άλλον στη σχολή'),  -- Φ8
  ('students', 'Όταν βλέπεις προπολεμικό φαγητό στη λέσχη'),  -- Φ9
  ('students', 'Όταν σου ζητάνε αν έκανες σημειώσεις'),  -- Φ10
  ('students', 'Αντιγράφεις και σε κοιτάζει ο επιτηρητής'),  -- Φ11
  ('students', 'Όταν γυρνάς σπίτι μετά από 4ωρο σχολής'),  -- Φ12
  ('students', 'Όταν σε πλησιάζουν οι παρατάξεις'),  -- Φ13
  ('students', 'Όταν το λεωφορείο για σχολή είναι γεμάτο'),  -- Φ14
  ('students', 'Βλέπεις "επόμενο μετρό σε 15''"'),  -- Φ15
  ('students', 'Κοιτάς σημειώσεις του μπρο και είναι άδειες'),  -- Φ17
  ('students', 'Όταν σε κράζει ο καθηγητής μπροστά σε όλους'),  -- Φ18
  ('students', 'Όταν μένεις με 0,17 cents αρχή του μήνα'),  -- Φ19
  ('students', 'Όταν αυτή η παρέα φωνάζει 9 το πρωί'),  -- Φ20
  ('students', 'Όταν σε ρωτάνε τι σπουδάζεις'),  -- Φ21
  ('students', 'Όταν μαθαίνει η μάνα σου ότι χρωστάς 6 μαθήματα'),  -- Φ22
  ('students', 'Κόβεσαι στο μάθημα που νόμιζες ότι πήγες καλά'),  -- Φ23
  ('students', 'Όταν η γραμματεία όντως απαντά'),  -- Φ24
  ('students', 'Όταν πας στη γραμματεία και σου λένε έλα αύριο'),  -- Φ25
  ('students', 'Όταν βλέπεις δεκάρι σε μάθημα που αντέγραψες'),  -- Φ26
  ('students', 'Όταν στην ομαδική εργασία είναι όλοι τουρίστες'),  -- Φ28
  ('students', 'Όταν ξεχνάς τον ήχο τέρμα εν ώρα διάλεξης'),  -- Φ29
  ('students', 'Όταν βλέπεις τον μπρο να σου στέλνει reels εν ώρα διάλεξης'),  -- Φ30
  ('students', 'Όταν ανοίγεις το eclass και βλέπεις 47 νέες ανακοινώσεις'),  -- Φ31
  ('students', 'Όταν ο καθηγητής λέει "αυτό δεν θα μπει στις εξετάσεις" και μπαίνει'),  -- Φ32
  ('students', 'Όταν διαβάζεις όλη νύχτα και το θέμα είναι από το μόνο κεφάλαιο που δεν άνοιξες'),  -- Φ33
  ('students', 'Όταν ο μπρο σου λέει "δεν διάβασα τίποτα" και παίρνει 9'),  -- Φ34
  ('students', 'Όταν βγαίνουν τα αποτελέσματα και δεν τολμάς να ανοίξεις το site'),  -- Φ35
  ('students', 'Όταν σε πιάνει ο καθηγητής να κοιμάσαι στο αμφιθέατρο'),  -- Φ36
  ('students', 'Όταν ο καθηγητής λέει "ας κάνουμε ένα μικρό διάλειμμα" και κρατάει 40 λεπτά'),  -- Φ37
  ('students', 'Όταν στην ομαδική εργασία ένας κάνει τα πάντα και οι άλλοι βάζουν το όνομά τους'),  -- Φ38
  ('students', 'Όταν ο μπρο της ομάδας γράφει "θα το κάνω αύριο" την παραμονή της παράδοσης'),  -- Φ39
  ('students', 'Όταν γράφεις στο κοπάνα group "κανείς σήμερα;" και όλοι απαντάνε "όχι"'),  -- Φ40
  ('students', 'Όταν η παρουσία είναι υποχρεωτική και ξυπνάς 7 το πρωί για να πας'),  -- Φ41
  ('students', 'Όταν φτάνεις στην αίθουσα και είναι κλειδωμένη'),  -- Φ42
  ('students', 'Όταν πας για κάρτα σίτισης και η ουρά φτάνει μέχρι έξω'),  -- Φ43
  ('students', 'Όταν στη βιβλιοθήκη κάποιος τρώει πατατάκια μέσα στην ησυχία'),  -- Φ44
  ('students', 'Όταν κάνεις αντιγραφή και ο διπλανός σου γράφει ακριβώς τα ίδια λάθη'),  -- Φ45
  ('students', 'Όταν ο μπρο σου ζητάει τις σημειώσεις 2 ώρες πριν τις εξετάσεις'),  -- Φ46
  ('students', 'Όταν σου λένε "είναι εύκολο μάθημα" και το χρωστάνε 6 φορές'),  -- Φ47
  ('students', 'Όταν η ώρα είναι 3 το πρωί και ξαφνικά τακτοποιείς όλο το δωμάτιο αντί να διαβάσεις'),  -- Φ48
  ('students', 'Όταν λες "θα διαβάσω μόνο μισή ώρα" και ανοίγεις το TikTok'),  -- Φ49
  ('students', 'Όταν ο καθηγητής ρωτάει "απορίες;" και η αίθουσα βουλιάζει στη σιωπή'),  -- Φ50
  ('students', 'Όταν φεύγεις πρώτος από τις εξετάσεις και όλοι νομίζουν ότι είσαι ιδιοφυΐα'),  -- Φ51
  ('students', 'Όταν ο καθηγητής διαβάζει δυνατά το όνομά σου και δεν ξέρεις αν είναι καλό'),  -- Φ52
  ('students', 'Όταν βλέπεις τον μπρο σου να γράφει διπλωματική και εσύ δεν έχεις καν θέμα'),  -- Φ53
  ('students', 'Όταν σε ρωτάνε οι γονείς "πώς πάνε τα μαθήματα;"'),  -- Φ54
  ('students', 'Όταν παραδίδεις εργασία στις 23:59 και το site κρασάρει'),  -- Φ55
  ('students', 'Όταν ο καθηγητής λέει "θα τα πούμε και την άλλη εβδομάδα" και είναι η τελευταία διάλεξη'),  -- Φ56
  ('students', 'Όταν ο συμφοιτητής σου κάνει ερώτηση 10 λεπτά πριν το τέλος'),  -- Φ57
  ('students', 'Όταν ακούς ότι "η εξεταστική είναι σε δύο εβδομάδες"'),  -- Φ58
  ('students', 'Όταν ψάχνεις μάθημα να περάσεις εύκολα και όλοι λένε το ίδιο μάθημα'),  -- Φ59
  ('students', 'Όταν βλέπεις τον άνεργο μπρο και λες "δεν θα καταλήξω έτσι" και το σκέφτεσαι ξανά');  -- Φ60

alter table public.situation_cards alter column category_id set not null;
create index situation_cards_category_idx on public.situation_cards (category_id);

-- ---------------------------------------------------------------------------
-- rooms.categories: what the host picked for the current/next game.
-- An array because the host may pick more than one (mixed).
-- ---------------------------------------------------------------------------
alter table public.rooms
  add column categories text[] not null default array['general']
  check (cardinality(categories) between 1 and 10);

-- ---------------------------------------------------------------------------
-- private.pick_situation: same as 008, but only from the room's categories.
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
  where sc.category_id = any (r.categories)  -- new in 012
    and not exists (
      select 1 from public.room_situations rs
      where rs.room_id = p_room_id and rs.situation_id = sc.id
    )
  order by random()
  limit 1;

  if v_situation is null then
    raise exception using errcode = 'P0001', message = 'deck_empty';
  end if;

  insert into public.room_situations (room_id, round_number, situation_id)
  values (p_room_id, p_round, v_situation);

  return v_situation;
end;
$$;

-- ---------------------------------------------------------------------------
-- public.start_game: same as 009, plus p_categories. A new parameter means a
-- new function signature, so the old start_game(int) is dropped first
-- (otherwise both would exist side by side).
-- ---------------------------------------------------------------------------
drop function public.start_game(int);

create function public.start_game(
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
      phase_ends_at        = now() + interval '45 seconds'
  where id = v_room.id;
end;
$$;

revoke all on function public.start_game(int, text[]) from public, anon;
grant execute on function public.start_game(int, text[]) to authenticated;
