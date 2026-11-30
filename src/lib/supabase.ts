import { createClient } from '@supabase/supabase-js'

const url = import.meta.env.VITE_SUPABASE_URL
const anonKey = import.meta.env.VITE_SUPABASE_ANON_KEY

if (!url || !anonKey) {
  throw new Error(
    'Λείπουν οι VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY. Έλεγξε το αρχείο .env.local και κάνε restart το dev server.',
  )
}

export const supabase = createClient(url, anonKey)
