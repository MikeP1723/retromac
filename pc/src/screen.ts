// SPDX-License-Identifier: GPL-3.0-or-later
// What the window can tell about the screen. Its size in inches and how far away the player sits, only
// the player knows: they pick one of these.

export type Seat = { id: string; label: string; hint: string; diagonalInches: number; distanceInches: number }

export const seats: Seat[] = [
  { id: 'laptop', label: 'Laptop', hint: 'On the laptop’s own screen', diagonalInches: 15, distanceInches: 20 },
  { id: 'desk', label: 'Desk monitor', hint: 'At a desk, an arm’s length away', diagonalInches: 27, distanceInches: 26 },
  { id: 'tv', label: 'TV', hint: 'On the couch, across the room', diagonalInches: 55, distanceInches: 96 },
]

export function seatFor(diagonalInches: number, distanceInches: number): string {
  let best = seats[1]
  for (const seat of seats) {
    if (Math.abs(seat.distanceInches - distanceInches) < Math.abs(best.distanceInches - distanceInches)) best = seat
  }
  return diagonalInches > 0 ? best.id : 'desk'
}

/// Snaps a measured frame rate to the refresh rates screens actually have.
export function snapRefresh(measured: number): number {
  const common = [50, 60, 75, 90, 100, 120, 144, 165, 240]
  return common.reduce((best, rate) => (Math.abs(rate - measured) < Math.abs(best - measured) ? rate : best), 60)
}

export function measureRefresh(frames = 40): Promise<number> {
  return new Promise((resolve) => {
    let first = 0
    let count = 0
    const tick = (now: number) => {
      if (count === 0) first = now
      if (count === frames) return resolve(snapRefresh((frames * 1000) / (now - first)))
      count += 1
      requestAnimationFrame(tick)
    }
    requestAnimationFrame(tick)
    // A hidden window gets no frames; don't wait on it.
    setTimeout(() => resolve(60), 3000)
  })
}

export async function detectScreen() {
  const ratio = window.devicePixelRatio || 1
  return {
    widthPx: Math.round(window.screen.width * ratio),
    heightPx: Math.round(window.screen.height * ratio),
    refreshHz: await measureRefresh(),
  }
}
