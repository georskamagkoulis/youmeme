import { supabase } from './supabase'

/** Returns the current user id, signing in anonymously only if there is no session yet. */
export async function connect(): Promise<string> {
  const { data: sessionData, error: sessionError } = await supabase.auth.getSession()
  if (sessionError) throw sessionError
  if (sessionData.session) return sessionData.session.user.id

  const { data, error } = await supabase.auth.signInAnonymously()
  if (error) throw error
  if (!data.user) throw new Error('no_user_returned')
  return data.user.id
}
