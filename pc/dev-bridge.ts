// SPDX-License-Identifier: GPL-3.0-or-later
// Only for `npm run dev` in a browser: starts retropc-core and relays its lines, standing in for the Tauri
// shell. RETROPC_CORE is the binary (default: the SwiftPM debug build), RETROPC_CORE_ARGS its arguments.
import { spawn } from 'node:child_process'
import { createInterface } from 'node:readline'
import type { IncomingMessage, ServerResponse } from 'node:http'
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

      // Another site open in the same browser must not be able to drive the core through this server:
      // only this page's own origin is served, and sending needs a header a cross-site form can't set.
      const origins = ['http://127.0.0.1:1420', 'http://localhost:1420']
      const ours = (req: IncomingMessage) =>
        origins.some((origin) => origin === `http://${req.headers.host}`) &&
        (req.headers.origin === undefined || origins.includes(req.headers.origin)) &&
        (req.headers['sec-fetch-site'] === undefined || req.headers['sec-fetch-site'] === 'same-origin')

      server.middlewares.use('/__core/events', (req, res) => {
        if (!ours(req)) return void res.writeHead(403).end()
        res.writeHead(200, { 'Content-Type': 'text/event-stream', 'Cache-Control': 'no-cache' })
        res.write(': connected\n\n')
        listeners.add(res)
        req.on('close', () => listeners.delete(res))
      })
      server.middlewares.use('/__core/send', (req, res) => {
        const allowed = ours(req) && req.method === 'POST' && origins.includes(req.headers.origin ?? '') && req.headers['x-retropc-bridge'] === '1'
        if (!allowed) return void res.writeHead(403).end()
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
