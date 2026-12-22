import { useCallback, useEffect, useState, type FormEvent } from 'react'
import { useNavigate } from 'react-router-dom'
import type { AdminUser } from '../../../shared/api'
import { admin, ApiError } from '../api/client'
import { plural } from '../ui/format'
import { Icon } from '../ui/Icon'

type Panel = { kind: 'create' } | { kind: 'reset'; user: AdminUser } | { kind: 'delete'; user: AdminUser } | null
const message = (e: unknown) => (e instanceof ApiError ? e.message : 'Sin conexión. Inténtalo de nuevo')
const lastSeen = (ms: number | null) => (ms ? `Último acceso: ${new Date(ms).toLocaleDateString('es', { day: 'numeric', month: 'short', year: 'numeric' })}` : 'Nunca ha entrado')

export default function Admin() {
  const navigate = useNavigate()
  const [users, setUsers] = useState<AdminUser[]>([])
  const [panel, setPanel] = useState<Panel>(null)
  const [error, setError] = useState('')
  const [notice, setNotice] = useState('')
  const [name, setName] = useState('')
  const [password, setPassword] = useState('')
  const [isAdmin, setIsAdmin] = useState(false)
  const [typed, setTyped] = useState('')
  const [scanning, setScanning] = useState(false)

  const refresh = useCallback(() => admin.listUsers().then(setUsers).catch(e => setError(message(e))), [])
  useEffect(() => { void refresh() }, [refresh])

  const open = (p: Panel) => { setPanel(p); setError(''); setNotice(''); setPassword(''); setTyped('') }
  async function attempt(fn: () => Promise<void>) {
    setError('')
    setNotice('')
    try { await fn() } catch (e) { setError(message(e)) }
  }
  const replace = (u: AdminUser) => setUsers(list => list.map(x => (x.id === u.id ? u : x)))

  const create = (e: FormEvent) => {
    e.preventDefault()
    void attempt(async () => {
      await admin.createUser({ username: name.trim(), password, role: isAdmin ? 'admin' : 'user' })
      setPanel(null)
      setName('')
      setIsAdmin(false)
      await refresh()
    })
  }
  const reset = (e: FormEvent, u: AdminUser) => {
    e.preventDefault()
    void attempt(async () => {
      replace(await admin.updateUser(u.id, { password }))
      setPanel(null)
      setNotice('Contraseña cambiada')
    })
  }
  const remove = (u: AdminUser) => attempt(async () => {
    await admin.deleteUser(u.id)
    setPanel(null)
    await refresh()
  })
  const toggle = (u: AdminUser) => attempt(async () => replace(await admin.updateUser(u.id, { active: !u.active })))
  const rescan = () => attempt(async () => {
    setScanning(true)
    try {
      const r = await admin.rescan()
      setNotice(`${r.added} nuevos, ${r.updated} actualizados, ${r.missing} que ya no están`)
    } finally {
      setScanning(false)
    }
  })

  return (
    <main className="screen">
      <div className="page narrow">
        <div className="head">
          <button type="button" className="round" aria-label="Volver" onClick={() => navigate('/account')}><Icon name="back" /></button>
          <h1>Administración</h1>
        </div>

        {error && <p className="error" role="alert">{error}</p>}
        {notice && <p className="ok" role="status">{notice}</p>}

        <div className="section"><h2>Usuarios</h2>
          <button type="button" className="btn small" onClick={() => open(panel?.kind === 'create' ? null : { kind: 'create' })}><Icon name="plus" size={18} />Nuevo usuario</button>
        </div>

        {panel?.kind === 'create' && (
          <form className="card" onSubmit={create}>
            <label className="field" style={{ marginTop: 0 }}>Nombre
              <input value={name} onChange={e => setName(e.target.value)} autoCapitalize="none" autoCorrect="off" spellCheck={false} autoComplete="off" required />
            </label>
            <label className="field">Contraseña
              <input type="text" value={password} onChange={e => setPassword(e.target.value)} autoComplete="off" minLength={8} required />
            </label>
            <label className="check"><input type="checkbox" checked={isAdmin} onChange={e => setIsAdmin(e.target.checked)} />Puede administrar</label>
            <button className="btn small" style={{ marginTop: 8 }}>Crear usuario</button>
          </form>
        )}

        <ul className="list">
          {users.map(u => (
            <li key={u.id} className="item" style={{ flexDirection: 'column', alignItems: 'stretch', opacity: u.active ? 1 : 0.6 }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                <span style={{ fontWeight: 600 }}>{u.username}</span>
                {u.role === 'admin' && <span className="badge">Administrador</span>}
                {!u.active && <span className="badge">Desactivado</span>}
              </div>
              <p className="small muted">{plural(u.finishedCount, 'libro terminado', 'libros terminados')} · {lastSeen(u.lastSeenAt)}</p>
              <div className="row-actions">
                <button type="button" className="link-btn" onClick={() => toggle(u)}>{u.active ? 'Desactivar' : 'Activar'}</button>
                <button type="button" className="link-btn" onClick={() => open({ kind: 'reset', user: u })}>Restablecer contraseña</button>
                <button type="button" className="link-btn" style={{ color: 'var(--danger)' }} onClick={() => open({ kind: 'delete', user: u })}>Borrar</button>
              </div>
              {panel?.kind === 'reset' && panel.user.id === u.id && (
                <form onSubmit={e => reset(e, u)}>
                  <label className="field" style={{ marginTop: 4 }}>{`Contraseña nueva para ${u.username}`}
                    <input type="text" value={password} onChange={e => setPassword(e.target.value)} autoComplete="off" minLength={8} required />
                  </label>
                  <button className="btn small" style={{ marginTop: 10 }}>Guardar contraseña</button>
                </form>
              )}
              {panel?.kind === 'delete' && panel.user.id === u.id && (
                <div>
                  <p className="small" style={{ marginTop: 4 }}>Se borrarán también su progreso, marcadores y recap. No se puede deshacer.</p>
                  <label className="field">{`Escribe ${u.username} para confirmar`}
                    <input value={typed} onChange={e => setTyped(e.target.value)} autoCapitalize="none" autoCorrect="off" autoComplete="off" />
                  </label>
                  <button type="button" className="btn small danger" style={{ marginTop: 10 }} disabled={typed !== u.username} onClick={() => remove(u)}>Borrar definitivamente</button>
                </div>
              )}
            </li>
          ))}
        </ul>

        <div className="section"><h2>Catálogo</h2></div>
        <div className="card">
          <p className="small muted">Si has añadido o quitado libros en el servidor, búscalos para que aparezcan en la biblioteca.</p>
          <button type="button" className="btn secondary small" style={{ marginTop: 12, background: 'var(--soft)' }} disabled={scanning} onClick={rescan}>
            {scanning ? 'Buscando…' : 'Buscar libros nuevos'}
          </button>
        </div>
      </div>
    </main>
  )
}
