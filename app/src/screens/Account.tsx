import { useState, type FormEvent } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { ApiError, changePassword } from '../api/client'
import { getServer } from '../api/server'
import { logout } from '../api/session'
import { Icon } from '../ui/Icon'
import { useUser } from './useUser'

export default function Account() {
  const user = useUser()
  const server = getServer()
  const navigate = useNavigate()
  const [current, setCurrent] = useState('')
  const [next, setNext] = useState('')
  const [error, setError] = useState('')
  const [done, setDone] = useState(false)
  const [busy, setBusy] = useState(false)

  async function submit(e: FormEvent) {
    e.preventDefault()
    setBusy(true)
    setError('')
    setDone(false)
    try {
      await changePassword(current, next)
      setDone(true)
    } catch (err) {
      setError(err instanceof ApiError ? err.message : 'Sin conexión. Inténtalo de nuevo')
    } finally {
      setBusy(false)
    }
  }

  return (
    <main className="screen">
      <div className="page narrow">
        <div className="head">
          <button type="button" className="round" aria-label="Volver" onClick={() => navigate('/')}><Icon name="back" /></button>
          <h1>Tu cuenta</h1>
        </div>
        <div className="card" style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
          <Icon name="user" />
          <span style={{ fontWeight: 600, flex: 1 }}>{user?.username}</span>
          {user?.role === 'admin' && <Link className="btn secondary small" style={{ background: 'var(--soft)' }} to="/admin">Administración</Link>}
        </div>
        <form className="card" onSubmit={submit}>
          <h2 style={{ fontSize: 16, fontWeight: 600 }}>Contraseña</h2>
          <label className="field">Contraseña actual
            <input type="password" value={current} onChange={e => setCurrent(e.target.value)} autoComplete="current-password" required />
          </label>
          <label className="field">Contraseña nueva
            <input type="password" value={next} onChange={e => setNext(e.target.value)} autoComplete="new-password" minLength={8} required />
          </label>
          {error && <p className="error" role="alert">{error}</p>}
          {done && <p className="ok" role="status">Contraseña cambiada</p>}
          <button className="btn small" style={{ marginTop: 14 }} disabled={busy}>Cambiar contraseña</button>
        </form>
        <div className="card">
          {server && <p className="small muted" style={{ marginBottom: 8, overflowWrap: 'anywhere' }}>Servidor: {server.replace('https://', '')}. Para usar otro, cierra sesión y escribe su dirección al entrar.</p>}
          <p className="small muted">Al cerrar sesión, tus descargas y tu progreso se quedan guardados en este dispositivo.</p>
          <button type="button" className="btn secondary small" style={{ marginTop: 12, background: 'var(--soft)' }} onClick={() => logout()}>Cerrar sesión</button>
        </div>
      </div>
    </main>
  )
}
