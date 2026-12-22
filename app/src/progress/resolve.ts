import type { Position } from '../../../shared/api'

/** Which position to open a book at. The newest wins; a tie goes to this device. */
export function resolve(local: Position | null, remote: Position | null): { winner: 'local' | 'remote' | 'none'; jumped: boolean } {
  if (!local && !remote) return { winner: 'none', jumped: false }
  if (!remote) return { winner: 'local', jumped: false }
  if (!local) return { winner: 'remote', jumped: false }
  if (remote.updatedAt > local.updatedAt) return { winner: 'remote', jumped: remote.location !== local.location }
  return { winner: 'local', jumped: false }
}
