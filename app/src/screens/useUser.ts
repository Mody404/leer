import { useSyncExternalStore } from 'react'
import type { User } from '../../../shared/api'
import { currentUser, onSessionChange } from '../api/session'

let snapshot: User | null = currentUser()
const same = (a: User | null, b: User | null) => a?.id === b?.id && a?.role === b?.role && a?.username === b?.username

/** The signed-in user, kept up to date when the session starts, ends or expires. */
export function useUser(): User | null {
  return useSyncExternalStore(onSessionChange, () => {
    const now = currentUser()
    if (!same(snapshot, now)) snapshot = now
    return snapshot
  })
}
