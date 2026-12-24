// SPDX-License-Identifier: GPL-3.0-or-later
import { expect, test } from 'vitest'
import { seatFor, seats, snapRefresh } from './screen'

test('a measured frame rate snaps to a real refresh rate', () => {
  expect(snapRefresh(59.7)).toBe(60)
  expect(snapRefresh(143.2)).toBe(144)
  expect(snapRefresh(119)).toBe(120)
  expect(snapRefresh(7)).toBe(50)
})

test('the saved distance picks the matching seat', () => {
  for (const seat of seats) expect(seatFor(seat.diagonalInches, seat.distanceInches)).toBe(seat.id)
  expect(seatFor(24, 24)).toBe('desk') // the core's default before anyone chooses
})
