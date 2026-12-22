import { useState, type FormEvent } from 'react'
import { Navigate, useLocation } from 'react-router-dom'
import { AuthError, isNative, login } from '../api/session'
import { getServer, ServerError } from '../api/server'
import { useUser } from './useUser'

const SERVER_PROBLEM = {
  invalid: 'Esa dirección no es válida. Escríbela así: libros.ejemplo.com',
  'needs-https': 'En Android la dirección tiene que empezar por https://',
  'no-server': 'No se encuentra un servidor de Leer en esa dirección. Compruébala, y que tengas conexión',
} as const

export default function Login() {
  const user = useUser()
  const location = useLocation()
  const native = isNative()
  const [server, setServer] = useState(getServer)
  const [username, setUsername] = useState('')
  const [password, setPassword] = useState('')
  const [error, setError] = useState('')
  const [shown, setShown] = useState(false)
  const [busy, setBusy] = useState(false)

  if (user) {
    const from = (location.state as { from?: string } | null)?.from
    return <Navigate to={from && from !== '/login' ? from : '/'} replace />
  }

  async function submit(e: FormEvent) {
    e.preventDefault()
    setBusy(true)
    setError('')
    try {
      await (native ? login(username.trim(), password, server) : login(username.trim(), password))
    } catch (err) {
      setError(
        err instanceof ServerError ? SERVER_PROBLEM[err.code]
        : err instanceof AuthError
          ? err.code === 'too-many' ? 'Demasiados intentos. Prueba dentro de 15 minutos' : 'Usuario o contraseña incorrectos'
          : 'Sin conexión. Comprueba la red e inténtalo de nuevo',
      )
    } finally {
      setBusy(false)
    }
  }

  return (
    <main className="login">
      <form onSubmit={submit}>
        <h1>Leer</h1>
        <p className="lede">Tu biblioteca, para seguir donde lo dejaste.</p>
        {native && (
          <label className="field">Servidor
            <input value={server} onChange={e => setServer(e.target.value)} placeholder="libros.ejemplo.com" inputMode="url" autoComplete="url" autoCapitalize="none" autoCorrect="off" spellCheck={false} required />
          </label>
        )}
        <label className="field">Usuario
          <input value={username} onChange={e => setUsername(e.target.value)} autoComplete="username" autoCapitalize="none" autoCorrect="off" spellCheck={false} required />
        </label>
        <label className="field">Contraseña
          <input type={shown ? 'text' : 'password'} value={password} onChange={e => setPassword(e.target.value)} autoComplete="current-password" autoCapitalize="none" autoCorrect="off" spellCheck={false} required />
        </label>
        <button type="button" className="reveal" onClick={() => setShown(v => !v)}>{shown ? 'Ocultar la contraseña' : 'Ver la contraseña'}</button>
        {error && <p className="error" role="alert">{error}</p>}
        <button className="btn block" disabled={busy}>Entrar</button>
      </form>
    </main>
  )
}
