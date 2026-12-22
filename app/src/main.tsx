import './compat'
import '@fontsource-variable/instrument-sans/index.css'
import '@fontsource-variable/literata/index.css'
import './theme/app.css'
import { createRoot } from 'react-dom/client'
import App from './App'

createRoot(document.getElementById('root')!).render(<App />)
