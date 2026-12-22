import { Link } from 'react-router-dom'
import { Icon, type IconName } from './Icon'

export type Tab = 'home' | 'library' | 'downloads' | 'recap'
const TABS: { id: Tab; to: string; label: string; icon: IconName }[] = [
  { id: 'home', to: '/', label: 'Inicio', icon: 'home' },
  { id: 'library', to: '/library', label: 'Biblioteca', icon: 'library' },
  { id: 'downloads', to: '/downloads', label: 'Descargas', icon: 'download' },
  { id: 'recap', to: '/recap', label: 'Recap', icon: 'chart' },
]

export function TabBar({ active }: { active: Tab }) {
  return (
    <nav className="tabs" aria-label="Secciones">
      {TABS.map(t => (
        <Link key={t.id} to={t.to} aria-current={t.id === active ? 'page' : undefined}>
          <span className="pill"><Icon name={t.icon} size={21} /></span>
          {t.label}
        </Link>
      ))}
    </nav>
  )
}
