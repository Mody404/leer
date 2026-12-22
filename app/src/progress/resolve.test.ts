import { expect, test } from 'vitest'
import { resolve } from './resolve'

const pos = (updatedAt: number, location = 'A') => ({ location, progress: 0.1, updatedAt, finished: false })

test('nothing on either side', () => expect(resolve(null, null)).toEqual({ winner: 'none', jumped: false }))
test('local newer wins', () => expect(resolve(pos(200), pos(100, 'B'))).toEqual({ winner: 'local', jumped: false }))
test('remote newer at another place wins and is a jump', () => expect(resolve(pos(100), pos(200, 'B'))).toEqual({ winner: 'remote', jumped: true }))
test('remote newer at the same place is not a jump', () => expect(resolve(pos(100), pos(200))).toEqual({ winner: 'remote', jumped: false }))
test('a tie goes to local', () => expect(resolve(pos(100), pos(100, 'B'))).toEqual({ winner: 'local', jumped: false }))
test('only remote is not a jump', () => expect(resolve(null, pos(200))).toEqual({ winner: 'remote', jumped: false }))
test('only local', () => expect(resolve(pos(200), null)).toEqual({ winner: 'local', jumped: false }))
