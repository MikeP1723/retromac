// SPDX-License-Identifier: GPL-3.0-or-later
import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'
import { devBridge } from './dev-bridge'

export default defineConfig({
  // The bridge starts retropc-core, which the unit tests neither need nor stop.
  plugins: [react(), ...(process.env.VITEST ? [] : [devBridge()])],
  clearScreen: false,
  server: { port: 1420, strictPort: true, host: '127.0.0.1' },
})
