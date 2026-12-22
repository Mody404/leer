/// <reference types="vitest/config" />
import react from '@vitejs/plugin-react'
import { defineConfig, type Plugin } from 'vite'

// Books are untrusted files. This policy lets only the app's own code run, so a script hidden inside
// an epub cannot execute (the book's pages are shown in frames that inherit it). It is added to the
// built page only: the development server needs inline scripts.
const CSP = [
  "default-src 'self'",
  "script-src 'self'",
  "worker-src 'self' blob:",
  "frame-src blob:",
  "style-src 'self' 'unsafe-inline' blob:",
  "img-src 'self' blob: data:",
  "font-src 'self' blob: data:",
  "media-src 'self' blob: data:",
  // The app talks to whichever server its owner types in.
  "connect-src 'self' blob: data: https: http:",
  "object-src 'none'",
  "base-uri 'self'",
  "form-action 'self'",
].join('; ')
const csp: Plugin = {
  name: 'leer-csp',
  apply: 'build',
  transformIndexHtml: html => html.replace('<meta charset="utf-8">', `<meta charset="utf-8">\n  <meta http-equiv="Content-Security-Policy" content="${CSP}">`),
}

// The result goes inside the iOS and Android apps, which open it from a folder: every path is relative.
export default defineConfig({
  base: './',
  plugins: [react(), csp],
  build: { target: 'es2022', chunkSizeWarningLimit: 1500 },
  // `npm run dev` opens the app in a browser to work on it, against a server on this machine.
  server: { proxy: { '/leer/api': 'http://localhost:8080' } },
  test: {
    environment: 'jsdom',
    setupFiles: ['./vitest.setup.ts'],
    exclude: ['node_modules', 'dist', 'src/vendor', 'android', 'ios'],
    restoreMocks: true,
    clearMocks: true,
  },
})
