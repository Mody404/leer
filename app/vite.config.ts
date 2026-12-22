/// <reference types="vitest/config" />
import react from '@vitejs/plugin-react'
import { defineConfig, type Plugin } from 'vite'
import { VitePWA } from 'vite-plugin-pwa'

// LEER_TARGET=android builds the bundle that Capacitor wraps (Android and iOS alike): relative paths, no service worker.
const android = process.env.LEER_TARGET === 'android'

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
  // The installed apps talk to whichever server their owner types in.
  `connect-src 'self' blob: data:${android ? ' https: http:' : ''}`,
  "object-src 'none'",
  "base-uri 'self'",
  "form-action 'self'",
].join('; ')
const csp: Plugin = {
  name: 'leer-csp',
  apply: 'build',
  transformIndexHtml: html => html.replace('<meta charset="utf-8">', `<meta charset="utf-8">\n  <meta http-equiv="Content-Security-Policy" content="${CSP}">`),
}

export default defineConfig({
  base: android ? './' : '/leer/',
  plugins: [
    react(),
    csp,
    !android && VitePWA({
      registerType: 'autoUpdate',
      includeAssets: ['icon-192.png', 'icon-512.png', 'apple-touch-icon.png'],
      manifest: {
        name: 'Leer',
        short_name: 'Leer',
        description: 'Tu biblioteca, para leer y seguir donde lo dejaste.',
        lang: 'es',
        display: 'standalone',
        start_url: '/leer/',
        scope: '/leer/',
        background_color: '#F2F1EE',
        theme_color: '#F2F1EE',
        icons: [
          { src: 'icon-192.png', sizes: '192x192', type: 'image/png' },
          { src: 'icon-512.png', sizes: '512x512', type: 'image/png' },
          { src: 'icon-512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' },
        ],
      },
      workbox: {
        globPatterns: ['**/*.{js,mjs,css,html,woff2,png,svg}'],
        maximumFileSizeToCacheInBytes: 6_000_000,
        navigateFallback: 'index.html',
        navigateFallbackDenylist: [/^\/leer\/api\//, /\.apk$/],
      },
    }),
  ],
  build: { target: 'es2022', chunkSizeWarningLimit: 1500, outDir: android ? 'dist-android' : 'dist' },
  server: { proxy: { '/leer/api': 'http://localhost:8080' } },
  test: {
    environment: 'jsdom',
    setupFiles: ['./vitest.setup.ts'],
    exclude: ['node_modules', 'dist', 'dist-android', 'src/vendor', 'android', 'ios'],
    restoreMocks: true,
    clearMocks: true,
  },
})
