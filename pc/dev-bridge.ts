// SPDX-License-Identifier: GPL-3.0-or-later
// Only for `npm run dev` in a browser: starts retropc-core and relays its lines, standing in for the Tauri
// shell. RETROPC_CORE is the binary (default: the SwiftPM debug build), RETROPC_CORE_ARGS its arguments.
import { spawn } from 'node:child_process'
import { createInterface } from 'node:readline'
import type { ServerResponse } from 'node:http'
import type { Plugin } from 'vite'

export function devBridge(): Plugin {
  return {
    name: 'retropc-dev-bridge',
    apply: 'serve',
    configureServer(server) {
      const binary = process.env.RETROPC_CORE ?? '../.build/debug/retropc-core'
      const args = (process.env.RETROPC_CORE_ARGS ?? '').split(' ').filter(Boolean)
      const core = spawn(binary, args, { stdio: ['pipe', 'pipe', 'inherit'] })
      const listeners = new Set<ServerResponse>()
      createInterface({ input: core.stdout }).on('line', (line) => {
        for (const res of listeners) res.write(`data: ${line}\n\n`)
      })
      server.httpServer?.on('close', () => core.kill())

      server.middlewares.use('/__core/events', (req, res) => {
        res.writeHead(200, { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-cache' })
        res.write(': connected\n\n')
        listeners.add(res)
        req.on('close', () => listeners.delete(res))
      })
      server.middlewares.use('/__core/send', (req, res) => {
        let body = ''
        req.on('data', (chunk) => (body += chunk))
        req.on('end', () => {
          core.stdin.write(body.replace(/\n/g, ' ') + '\n')
          res.writeHead(204).end()
        })
      })
    },
  }
}
