// SPDX-License-Identifier: GPL-3.0-or-later
// The window's side of the line protocol in Sources/RetromacCore/PC/PCService.swift.

export type SystemInfo = { id: string; name: string; selected: boolean; installed: boolean }
export type Display = { widthPx: number; heightPx: number; refreshHz: number; diagonalInches: number; distanceInches: number }
export type State = {
  product: string
  platform: 'linux' | 'windows' | 'macos'
  version: string
  setUp: boolean
  problem: string | null
  busy: string | null
  libraryPath: string
  look: string
  looks: string[]
  shader: string | null
  display: Display
  systems: SystemInfo[]
}
export type Library = { games: number; bytes: number; bySystem: Record<string, number> }
export type ImportItem = { source: string; kind: string; system?: string; name?: string; detail?: string }
export type ImportResult = {
  items: ImportItem[]
  summary: { identified: number; unverified: number; unidentified: number; bios: number; duplicates: number; skipped: number; failed: number; bytesToCopy: number; toAdd: number }
}
export type UpdateItem = { id: string; name: string; installed: string; available: string }
export type Updates = { updates: UpdateItem[]; app: { version: string } | null; needsNewerApp: boolean }
export type CoreEvent = { event: 'log'; text: string } | { event: 'scan'; scanned: number; total: number } | { event: 'fatal'; text: string }

export interface Transport {
  start(onLine: (line: string) => void): Promise<void>
  send(line: string): Promise<void>
}

/// Matches replies to requests by id; everything without an id is an event.
export class Core {
  private next = 1
  private waiting = new Map<number, { resolve: (value: any) => void; reject: (error: Error) => void }>()
  private listeners = new Set<(event: CoreEvent) => void>()
  private started: Promise<void>

  constructor(private transport: Transport) {
    this.started = transport.start((line) => this.receive(line))
  }

  receive(line: string) {
    let message: any
    try {
      message = JSON.parse(line)
    } catch {
      return
    }
    if (typeof message?.event === 'string') {
      for (const listener of this.listeners) listener(message)
      return
    }
    const pending = this.waiting.get(message?.id)
    if (!pending) return
    this.waiting.delete(message.id)
    if (typeof message.error === 'string') pending.reject(new Error(message.error))
    else pending.resolve(message.result)
  }

  onEvent(listener: (event: CoreEvent) => void): () => void {
    this.listeners.add(listener)
    return () => this.listeners.delete(listener)
  }

  async call<T>(method: string, params: Record<string, unknown> = {}): Promise<T> {
    await this.started
    const id = this.next++
    const reply = new Promise<T>((resolve, reject) => this.waiting.set(id, { resolve, reject }))
    await this.transport.send(JSON.stringify({ id, method, params }))
    return reply
  }

  state = () => this.call<State>('state')
  setProfile = (changes: { look?: string; systems?: string[]; display?: Partial<Display> }) => this.call<State>('setProfile', changes)
  install = () => this.call<State>('install')
  play = () => this.call<void>('play')
  library = () => this.call<Library>('library')
  analyze = (paths: string[]) => this.call<ImportResult>('analyze', { paths })
  commit = () => this.call<{ added: number; failed: number }>('commit')
  clearImport = () => this.call<void>('clearImport')
  updateDats = () => this.call<{ updated: number; failed: string[] }>('updateDats')
  checkUpdates = (force = false) => this.call<Updates>('checkUpdates', { force })
  applyUpdates = () => this.call<Updates & { updated: number; failed: string[] }>('applyUpdates')
  updateApp = () => this.call<{ restart: boolean }>('updateApp')
}

export const inTauri = () => typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window

/// The packaged app: retropc-core runs beside the window.
class SidecarTransport implements Transport {
  private child?: { write(data: string): Promise<void> }

  async start(onLine: (line: string) => void) {
    const { Command } = await import('@tauri-apps/plugin-shell')
    const command = Command.sidecar('binaries/retropc-core')
    let pending = ''
    command.stdout.on('data', (chunk: string) => {
      // Usually one line per chunk, but nothing promises it.
      pending += chunk
      const lines = pending.split('\n')
      pending = lines.pop() ?? ''
      for (const line of lines) if (line.trim()) onLine(line)
    })
    command.on('close', () => onLine(JSON.stringify({ event: 'fatal', text: 'RetroPC stopped unexpectedly. Close it and open it again.' })))
    this.child = await command.spawn()
  }

  async send(line: string) {
    await this.child?.write(line + '\n')
  }
}

/// `npm run dev` in a browser: see dev-bridge.ts.
class BridgeTransport implements Transport {
  start(onLine: (line: string) => void) {
    return new Promise<void>((resolve) => {
      const events = new EventSource('/__core/events')
      events.onopen = () => resolve()
      events.onmessage = (message) => onLine(message.data)
    })
  }

  async send(line: string) {
    await fetch('/__core/send', { method: 'POST', body: line, headers: { 'X-RetroPC-Bridge': '1' } })
  }
}

export const connect = () => new Core(inTauri() ? new SidecarTransport() : new BridgeTransport())

export function formatBytes(bytes: number): string {
  if (bytes < 1024 * 1024) return `${Math.max(1, Math.round(bytes / 1024))} KB`
  if (bytes < 1024 ** 3) return `${(bytes / 1024 ** 2).toFixed(bytes < 10 * 1024 ** 2 ? 1 : 0)} MB`
  return `${(bytes / 1024 ** 3).toFixed(1)} GB`
}

/// "A", "A and B", "A, B and C".
export function list(names: string[]): string {
  return names.length < 2 ? names.join('') : `${names.slice(0, -1).join(', ')} and ${names[names.length - 1]}`
}

export function plural(count: number, noun: string): string {
  return `${count.toLocaleString('en-US')} ${noun}${count === 1 ? '' : 's'}`
}
