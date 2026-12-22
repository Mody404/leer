import { lazy, Suspense, useEffect, type ReactElement } from 'react'
import { HashRouter, Navigate, Route, Routes, useLocation } from 'react-router-dom'
import { getSettings } from './api/client'
import { kvSet } from './db/db'
import { startSync } from './progress/sync'
import { clean } from './reader/settings'
import Account from './screens/Account'
import Admin from './screens/Admin'
import Book from './screens/Book'
import Downloads from './screens/Downloads'
import Home from './screens/Home'
import Library from './screens/Library'
import Login from './screens/Login'
import Recap from './screens/Recap'
import { useUser } from './screens/useUser'
import { Toaster } from './ui/Toast'

const Read = lazy(() => import('./screens/Read'))

function Private({ children, adminOnly }: { children: ReactElement; adminOnly?: boolean }) {
  const user = useUser()
  const location = useLocation()
  if (!user) return <Navigate to="/login" replace state={{ from: location.pathname + location.search }} />
  if (adminOnly && user.role !== 'admin') return <Navigate to="/" replace />
  return children
}

export function AppRoutes() {
  const user = useUser()
  useEffect(() => {
    if (!user) return
    // Reader settings follow the account: adopt what the server has, once per sign-in.
    getSettings().then(s => { if (s.reader) void kvSet('reader', clean(s.reader)) }).catch(() => {})
    return startSync()
  }, [user?.id])

  return (
    <>
      <Suspense fallback={null}>
        <Routes>
          <Route path="/login" element={<Login />} />
          <Route path="/" element={<Private><Home /></Private>} />
          <Route path="/library" element={<Private><Library /></Private>} />
          <Route path="/book/:id" element={<Private><Book /></Private>} />
          <Route path="/read/:id" element={<Private><Read /></Private>} />
          <Route path="/downloads" element={<Private><Downloads /></Private>} />
          <Route path="/recap" element={<Private><Recap /></Private>} />
          <Route path="/account" element={<Private><Account /></Private>} />
          <Route path="/admin" element={<Private adminOnly><Admin /></Private>} />
          <Route path="*" element={<Navigate to="/" replace />} />
        </Routes>
      </Suspense>
      <Toaster />
    </>
  )
}

export default function App() {
  return <HashRouter><AppRoutes /></HashRouter>
}
