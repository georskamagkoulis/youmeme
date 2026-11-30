Διάβασε το CLAUDE.md και το skill game-state-machine. Στόχος: οι πρώτοι πίνακες της βάσης και οι λειτουργίες δημιουργίας και εισόδου σε δωμάτιο.

Θέλω ένα SQL αρχείο στο supabase/migrations/001_rooms_and_players.sql που φτιάχνει:
- πίνακες rooms και players, όπως στο data model του CLAUDE.md
- RLS ενεργοποιημένο σε κάθε πίνακα, με policies στο ίδιο αρχείο
- function create_room(nickname) που φτιάχνει δωμάτιο με κωδικό 5 χαρακτήρων και βάζει τον καλούντα ως host
- function join_room(code, nickname) που βάζει τον παίκτη στο δωμάτιο (έλεγχος: υπάρχει ο κωδικός, το δωμάτιο είναι σε lobby, max 8 παίκτες)

Μην ακουμπήσεις ακόμα το frontend. Δώσε πρώτα σχέδιο και περίμενε το OK μου.