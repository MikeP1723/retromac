// SPDX-License-Identifier: GPL-3.0-or-later
import { useCallback, useEffect, useRef, useState } from 'react'
import { type Core, type ImportResult, type Library, type State, type Updates, formatBytes, inTauri, list, plural } from './core'
import { detectScreen, seatFor, seats } from './screen'

const lookNames: Record<string, { label: string; hint: string }> = {
  crisp: { label: 'Crisp', hint: 'Sharp, clean pixels' },
  crt: { label: 'Old TV', hint: 'Scanlines and glow, like a tube TV' },
  smooth: { label: 'Smooth', hint: 'Softened edges' },
}

type Screen = 'loading' | 'setup' | 'installing' | 'home' | 'games'

export function App({ core }: { core: Core }) {
  const [state, setState] = useState<State | null>(null)
  const [screen, setScreen] = useState<Screen>('loading')
  const [log, setLog] = useState<string[]>([])
  const [error, setError] = useState<string | null>(null)
  const [fatal, setFatal] = useState<string | null>(null)

  useEffect(() => {
    const stop = core.onEvent((event) => {
      if (event.event === 'log') setLog((lines) => [...lines, event.text])
      if (event.event === 'fatal') setFatal(event.text)
    })
    core
      .state()
      .then(async (first) => {
        // The screen is measured every launch: people change monitors.
        const next = await core.setProfile({ display: await detectScreen() }).catch(() => first)
        setState(next)
        setScreen(next.setUp ? 'home' : 'setup')
      })
      .catch((problem: Error) => setFatal(problem.message))
    return stop
  }, [core])

  const change = useCallback(
    async (changes: Parameters<Core['setProfile']>[0]) => {
      try {
        setState(await core.setProfile(changes))
      } catch (problem) {
        setError((problem as Error).message)
      }
    },
    [core],
  )

  const install = useCallback(async () => {
    setLog([])
    setError(null)
    setScreen('installing')
    try {
      setState(await core.install())
      setScreen('home')
    } catch (problem) {
      setError((problem as Error).message)
    }
  }, [core])

  if (fatal) return <Shell><Notice tone="bad" title="RetroPC can’t continue">{fatal}</Notice></Shell>
  if (!state || screen === 'loading') return <Shell><p className="muted">Starting…</p></Shell>
  if (state.problem) return <Shell><Notice tone="bad" title="This computer isn’t supported">{state.problem}</Notice></Shell>

  return (
    <Shell version={state.version}>
      {screen === 'setup' && <Setup state={state} change={change} install={install} cancel={state.setUp ? () => setScreen('home') : undefined} />}
      {screen === 'installing' && <Installing log={log} error={error} retry={install} back={() => setScreen('setup')} />}
      {screen === 'home' && <Home core={core} state={state} openSetup={() => setScreen('setup')} openGames={() => setScreen('games')} />}
      {screen === 'games' && <Games core={core} state={state} back={() => setScreen('home')} />}
      {error && screen === 'setup' && <Notice tone="bad" title="That didn’t work">{error}</Notice>}
    </Shell>
  )
}

function Shell({ children, version }: { children: React.ReactNode; version?: string }) {
  return (
    <main>
      <header>
        <h1>RetroPC</h1>
        {version && <span className="muted">version {version}</span>}
      </header>
      {children}
    </main>
  )
}

function Notice({ tone, title, children }: { tone: 'bad' | 'good'; title: string; children: React.ReactNode }) {
  return (
    <div className={`notice ${tone}`} role={tone === 'bad' ? 'alert' : 'status'}>
      <strong>{title}</strong>
      <p>{children}</p>
    </div>
  )
}

function Setup({ state, change, install, cancel }: { state: State; change: (c: Parameters<Core['setProfile']>[0]) => void; install: () => void; cancel?: () => void }) {
  const chosen = state.systems.filter((system) => system.selected).map((system) => system.id)
  const toggle = (id: string) => change({ systems: chosen.includes(id) ? chosen.filter((other) => other !== id) : [...chosen, id] })
  const seat = seatFor(state.display.diagonalInches, state.display.distanceInches)

  return (
    <>
      <section>
        <h2>Which consoles do you want?</h2>
        <p className="muted">RetroPC downloads an emulator for each one. You can change this later.</p>
        <div className="grid">
          {state.systems.map((system) => (
            <label key={system.id} className={`card choice ${system.selected ? 'on' : ''}`}>
              <input type="checkbox" checked={system.selected} onChange={() => toggle(system.id)} />
              <span>{system.name}</span>
              {system.installed && <small className="muted">Installed</small>}
            </label>
          ))}
        </div>
      </section>

      <section>
        <h2>Where will you play?</h2>
        <p className="muted">
          RetroPC tunes the picture for your screen ({state.display.widthPx} × {state.display.heightPx}, {Math.round(state.display.refreshHz)} Hz).
        </p>
        <div className="grid three">
          {seats.map((option) => (
            <label key={option.id} className={`card choice ${seat === option.id ? 'on' : ''}`}>
              <input type="radio" name="seat" checked={seat === option.id}
                onChange={() => change({ display: { diagonalInches: option.diagonalInches, distanceInches: option.distanceInches } })} />
              <span>{option.label}</span>
              <small className="muted">{option.hint}</small>
            </label>
          ))}
        </div>
      </section>

      <section>
        <h2>How should games look?</h2>
        <div className="grid three">
          {state.looks.map((look) => (
            <label key={look} className={`card choice ${state.look === look ? 'on' : ''}`}>
              <input type="radio" name="look" checked={state.look === look} onChange={() => change({ look })} />
              <span>{lookNames[look]?.label ?? look}</span>
              <small className="muted">{lookNames[look]?.hint}</small>
            </label>
          ))}
        </div>
      </section>

      <footer>
        {cancel && <button className="quiet" onClick={cancel}>Back</button>}
        <button className="primary" disabled={chosen.length === 0} onClick={install}>
          {state.setUp ? 'Save and update' : 'Install'}
        </button>
      </footer>
    </>
  )
}

function Installing({ log, error, retry, back }: { log: string[]; error: string | null; retry: () => void; back: () => void }) {
  const end = useRef<HTMLLIElement>(null)
  useEffect(() => {
    // In braces: newer browsers return a promise from scrollIntoView, which React would take for a cleanup.
    end.current?.scrollIntoView({ block: 'end' })
  }, [log.length])
  return (
    <section>
      <h2>{error ? 'Setup stopped' : 'Setting up…'}</h2>
      {!error && <p className="muted">Keep this window open. The emulators are about 600 MB.</p>}
      {!error && <div className="bar" aria-label="Working"><div /></div>}
      <ul className="log">
        {log.map((line, index) => <li key={index}>{line}</li>)}
        <li ref={end} />
      </ul>
      {error && (
        <>
          <Notice tone="bad" title="Something went wrong">{error}</Notice>
          <footer>
            <button className="quiet" onClick={back}>Back</button>
            <button className="primary" onClick={retry}>Try again</button>
          </footer>
        </>
      )}
    </section>
  )
}

/// Newer emulators, and a newer RetroPC, when there are any. Says nothing when there aren't.
function UpdatesCard({ core, product }: { core: Core; product: string }) {
  const [found, setFound] = useState<Updates | null>(null)
  const [working, setWorking] = useState<string | null>(null)
  const [message, setMessage] = useState<{ tone: 'good' | 'bad'; text: string } | null>(null)
  useEffect(() => {
    core.checkUpdates().then(setFound).catch(() => setFound(null))
  }, [core])
  useEffect(() => core.onEvent((event) => {
    if (event.event === 'log') setWorking((current) => (current === null ? null : event.text))
  }), [core])

  const updateEmulators = async () => {
    setMessage(null)
    setWorking('Downloading updates…')
    try {
      const done = await core.applyUpdates()
      setFound(done)
      setMessage(done.failed.length
        ? { tone: 'bad', text: `${plural(done.failed.length, 'update')} couldn’t be installed. What you had before still works.` }
        : { tone: 'good', text: 'Your emulators are up to date.' })
    } catch (problem) {
      setMessage({ tone: 'bad', text: (problem as Error).message })
    } finally {
      setWorking(null)
    }
  }

  const updateApp = async () => {
    setMessage(null)
    setWorking(`Downloading ${product}…`)
    try {
      const done = await core.updateApp()
      if (done.restart && inTauri()) {
        const { getCurrentWindow } = await import('@tauri-apps/api/window')
        await getCurrentWindow().destroy()
      }
    } catch (problem) {
      setMessage({ tone: 'bad', text: (problem as Error).message })
    } finally {
      setWorking(null)
    }
  }

  if (working) {
    return (
      <div className="card update">
        <strong>Updating</strong>
        <small className="muted">{working}</small>
        <div className="bar"><div /></div>
      </div>
    )
  }
  return (
    <>
      {message && <Notice tone={message.tone} title={message.tone === 'good' ? 'Done' : 'That didn’t work'}>{message.text}</Notice>}
      {found?.app && (
        <div className="card update">
          <span>
            <strong>{product} {found.app.version} is available</strong>
            <small className="muted">{product} closes, updates, and opens again.</small>
          </span>
          <button className="primary" onClick={updateApp}>Update {product}</button>
        </div>
      )}
      {found && found.updates.length > 0 && (
        <div className="card update">
          <span>
            <strong>{found.updates.length === 1 ? 'An emulator update is ready' : `${found.updates.length} emulator updates are ready`}</strong>
            <small className="muted">{list(found.updates.map((update) => update.name))}. Your games and saves aren’t touched.</small>
          </span>
          <button onClick={updateEmulators}>Update</button>
        </div>
      )}
    </>
  )
}

function Home({ core, state, openSetup, openGames }: { core: Core; state: State; openSetup: () => void; openGames: () => void }) {
  const [library, setLibrary] = useState<Library | null>(null)
  const [error, setError] = useState<string | null>(null)
  useEffect(() => {
    core.library().then(setLibrary).catch(() => setLibrary(null))
  }, [core])

  const play = async () => {
    setError(null)
    try {
      await core.play()
    } catch (problem) {
      setError((problem as Error).message)
    }
  }

  return (
    <>
      <section className="hero">
        <button className="primary play" onClick={play}>Play</button>
        <p className="muted">
          {library === null ? 'Counting your games…' : library.games === 0 ? 'No games yet. Add some to get started.' : `${plural(library.games, 'game')} · ${formatBytes(library.bytes)}`}
        </p>
        {error && <Notice tone="bad" title="Couldn’t start">{error}</Notice>}
      </section>
      <UpdatesCard core={core} product={state.product} />
      <div className="grid two">
        <button className="card action" onClick={openGames}>
          <strong>Add games</strong>
          <small className="muted">Drop in game files and RetroPC files them by console.</small>
        </button>
        <button className="card action" onClick={openSetup}>
          <strong>Settings</strong>
          <small className="muted">Consoles, screen and how games look.</small>
        </button>
      </div>
      <p className="muted small">In a game, hold Start and Select together for two seconds to go back to the menu.</p>
      <p className="muted small">Games are kept in {state.libraryPath}</p>
    </>
  )
}

const kindLabels: Record<string, string> = {
  identified: 'Ready to add',
  unverified: 'Ready to add (not in the game lists)',
  bios: 'System file',
  duplicate: 'Already in your library',
  unidentified: 'Not recognised',
  notAGame: 'Not a game',
  unsupported: 'Console not supported',
  failed: 'Couldn’t be read',
}

function Games({ core, state, back }: { core: Core; state: State; back: () => void }) {
  const [found, setFound] = useState<ImportResult | null>(null)
  const [working, setWorking] = useState<string | null>(null)
  const [progress, setProgress] = useState<{ scanned: number; total: number } | null>(null)
  const [message, setMessage] = useState<{ tone: 'good' | 'bad'; text: string } | null>(null)
  const [over, setOver] = useState(false)

  const analyze = useCallback(
    async (paths: string[]) => {
      if (paths.length === 0) return
      setMessage(null)
      setWorking('Looking at your files…')
      try {
        setFound(await core.analyze(paths))
      } catch (problem) {
        setMessage({ tone: 'bad', text: (problem as Error).message })
      } finally {
        setWorking(null)
        setProgress(null)
      }
    },
    [core],
  )

  useEffect(() => core.onEvent((event) => {
    if (event.event === 'scan') setProgress(event)
  }), [core])

  // Dropped files arrive from the Tauri window, which knows their full paths; a browser doesn't.
  useEffect(() => {
    if (!inTauri()) return
    let stop: (() => void) | undefined
    let cancelled = false
    import('@tauri-apps/api/webview').then(({ getCurrentWebview }) =>
      getCurrentWebview()
        .onDragDropEvent((event) => {
          if (event.payload.type === 'over' || event.payload.type === 'enter') setOver(true)
          else setOver(false)
          if (event.payload.type === 'drop') analyze(event.payload.paths)
        })
        .then((unlisten) => (cancelled ? unlisten() : (stop = unlisten))),
    )
    return () => {
      cancelled = true
      stop?.()
    }
  }, [analyze])

  const choose = async (directory: boolean) => {
    if (!inTauri()) {
      const typed = window.prompt('Path to a game file or folder')
      return analyze(typed ? [typed] : [])
    }
    const { open } = await import('@tauri-apps/plugin-dialog')
    const picked = await open({ multiple: true, directory, title: directory ? 'Choose a folder of games' : 'Choose game files' })
    analyze(picked === null ? [] : Array.isArray(picked) ? picked : [picked])
  }

  const add = async () => {
    setWorking('Adding games…')
    try {
      const done = await core.commit()
      setFound(null)
      setMessage({ tone: 'good', text: `${plural(done.added, 'game')} added.${done.failed ? ` ${plural(done.failed, 'file')} couldn’t be copied.` : ''}` })
    } catch (problem) {
      setMessage({ tone: 'bad', text: (problem as Error).message })
    } finally {
      setWorking(null)
    }
  }

  const clear = async () => {
    await core.clearImport().catch(() => {})
    setFound(null)
  }

  const updateLists = async () => {
    setWorking('Downloading game lists…')
    try {
      const done = await core.updateDats()
      setMessage(done.failed.length
        ? { tone: 'bad', text: `Couldn’t download the lists for ${done.failed.join(', ')}. Check your internet connection and try again.` }
        : { tone: 'good', text: 'Game lists are up to date.' })
    } catch (problem) {
      setMessage({ tone: 'bad', text: (problem as Error).message })
    } finally {
      setWorking(null)
    }
  }

  const showFolder = async () => {
    if (!inTauri()) return
    const { openPath } = await import('@tauri-apps/plugin-opener')
    await openPath(state.libraryPath).catch(() => setMessage({ tone: 'bad', text: 'The games folder couldn’t be opened.' }))
  }

  return (
    <section>
      <h2>Add games</h2>
      <p className="muted">RetroPC works out which console each game is for, names it, and files it. Your originals stay where they are.</p>

      {message && <Notice tone={message.tone} title={message.tone === 'good' ? 'Done' : 'That didn’t work'}>{message.text}</Notice>}

      {working ? (
        <div className="drop busy">
          <p>{working}</p>
          {progress && progress.total > 0 && <p className="muted">{progress.scanned.toLocaleString('en-US')} of {progress.total.toLocaleString('en-US')} files</p>}
          <div className="bar"><div /></div>
        </div>
      ) : found ? (
        <>
          <p><strong>{found.summary.toAdd === 0 ? 'Nothing new to add.' : `${plural(found.summary.toAdd, 'game')} to add`}</strong>
            {found.summary.bytesToCopy > 0 && <span className="muted"> · {formatBytes(found.summary.bytesToCopy)}</span>}
            {found.summary.duplicates > 0 && <span className="muted"> · {found.summary.duplicates} already in your library</span>}
          </p>
          <ul className="items">
            {found.items.filter((item) => item.kind !== 'notAGame').slice(0, 500).map((item, index) => (
              <li key={index} className={item.kind}>
                <span>{item.name ?? item.source}</span>
                <small className="muted">{item.system ? `${item.system} · ` : ''}{kindLabels[item.kind] ?? item.kind}{item.detail ? `: ${item.detail}` : ''}</small>
              </li>
            ))}
          </ul>
          <footer>
            <button className="quiet" onClick={clear}>Cancel</button>
            <button className="primary" disabled={found.summary.toAdd === 0} onClick={add}>Add to library</button>
          </footer>
        </>
      ) : (
        <div className={`drop ${over ? 'over' : ''}`}>
          <p>Drop game files or folders here</p>
          <div className="row">
            <button onClick={() => choose(false)}>Choose files…</button>
            <button onClick={() => choose(true)}>Choose a folder…</button>
          </div>
        </div>
      )}

      {!working && !found && (
        <footer className="spread">
          <button className="quiet" onClick={back}>Back</button>
          <span className="row">
            <button className="quiet" onClick={updateLists}>Update game lists</button>
            {inTauri() && <button className="quiet" onClick={showFolder}>Open games folder</button>}
          </span>
        </footer>
      )}
    </section>
  )
}
