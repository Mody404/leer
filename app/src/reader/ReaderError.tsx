import { Link } from 'react-router-dom'

export function ReaderError({ bookId, message }: { bookId: string; message: string }) {
  return (
    <main className="screen">
      <div className="empty" style={{ marginTop: '30vh', padding: 24 }}>
        <p role="alert" style={{ color: 'var(--ink)', fontWeight: 600 }}>{message}</p>
        <Link className="btn small" to={`/book/${bookId}`} replace>Volver</Link>
      </div>
    </main>
  )
}
