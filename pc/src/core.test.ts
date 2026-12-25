// SPDX-License-Identifier: GPL-3.0-or-later
import { expect, test } from 'vitest'
import { Core, formatBytes, list, plural, type CoreEvent, type Transport } from './core'

class FakeTransport implements Transport {
  sent: any[] = []
  deliver: (line: string) => void = () => {}
  async start(onLine: (line: string) => void) {
    this.deliver = onLine
  }
  async send(line: string) {
    this.sent.push(JSON.parse(line))
  }
}

const settle = () => new Promise((resolve) => setTimeout(resolve, 0))

test('replies reach the call with the same id, in any order', async () => {
  const transport = new FakeTransport()
  const core = new Core(transport)
  const first = core.call<{ n: number }>('state')
  const second = core.call<{ n: number }>('library')
  await settle()
  expect(transport.sent.map((m) => [m.id, m.method])).toEqual([[1, 'state'], [2, 'library']])
  transport.deliver('{"id":2,"result":{"n":2}}')
  transport.deliver('{"id":1,"result":{"n":1}}')
  expect(await first).toEqual({ n: 1 })
  expect(await second).toEqual({ n: 2 })
})

test('an error reply rejects with the message meant for the user', async () => {
  const transport = new FakeTransport()
  const core = new Core(transport)
  const play = core.play()
  await settle()
  transport.deliver('{"id":1,"error":"Finish setup first."}')
  await expect(play).rejects.toThrow('Finish setup first.')
})

test('events go to listeners; junk and unknown ids are ignored', async () => {
  const transport = new FakeTransport()
  const core = new Core(transport)
  const seen: CoreEvent[] = []
  const stop = core.onEvent((event) => seen.push(event))
  await settle()
  transport.deliver('not json')
  transport.deliver('{"id":99,"result":{}}')
  transport.deliver('{"event":"log","text":"Installed mesen"}')
  stop()
  transport.deliver('{"event":"log","text":"after"}')
  expect(seen).toEqual([{ event: 'log', text: 'Installed mesen' }])
})

test('sizes and counts read naturally', () => {
  expect(formatBytes(900)).toBe('1 KB')
  expect(formatBytes(5 * 1024 ** 2)).toBe('5.0 MB')
  expect(formatBytes(300 * 1024 ** 2)).toBe('300 MB')
  expect(formatBytes(38.2 * 1024 ** 3)).toBe('38.2 GB')
  expect(plural(1, 'game')).toBe('1 game')
  expect(plural(1190, 'game')).toBe('1,190 games')
})

test('names are joined the way a sentence would', () => {
  expect(list([])).toBe('')
  expect(list(['RetroArch'])).toBe('RetroArch')
  expect(list(['RetroArch', 'ES-DE'])).toBe('RetroArch and ES-DE')
  expect(list(['RetroArch', 'ES-DE', 'xemu'])).toBe('RetroArch, ES-DE and xemu')
})
