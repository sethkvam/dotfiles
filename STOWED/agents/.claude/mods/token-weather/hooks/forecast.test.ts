import { describe, expect, test } from 'claude-code/testing'

import { delta, reading, sparkline, tokens, weather } from './forecast'

describe('forecast', () => {
  test('weather follows the thresholds', async () => {
    expect(weather(24).word).toBe('Clear')
    expect(weather(25).word).toBe('Cloudy')
    expect(weather(50).word).toBe('Showers')
    expect(weather(75).word).toBe('Storm')
    expect(weather(89).word).toBe('Storm')
    expect(weather(90).word).toBe('Compact soon')
  })

  test('tokens read like 134.4k / 200k', async () => {
    expect(`${tokens(134_400)} / ${tokens(200_000)}`).toBe('134.4k / 200k')
    expect(tokens(1_000_000)).toBe('1M')
  })

  test('sparkline keeps the last 12 turns and delta reads the last one', async () => {
    const h = Array.from({ length: 13 }, (_, i) => ({ tokens: i * 1000, window: 200_000, percent: i * 8 }))
    expect(sparkline(h)).toHaveLength(12)
    expect(sparkline([{ tokens: 0, window: 1, percent: 0 }, { tokens: 1, window: 1, percent: 100 }])).toBe('▁█')
    expect(
      delta([
        { tokens: 36_100, window: 200_000, percent: 18 },
        { tokens: 134_400, window: 200_000, percent: 67 },
      ]),
    ).toBe('▲ +98.3k last turn')
    expect(delta(h.slice(0, 1))).toBe(null)
    expect(delta([h[1]!, h[1]!])).toBe('steady')
  })

  test('reading needs both tokens and a window', async () => {
    expect(reading(undefined)).toBe(null)
    expect(reading({ tokens: 10 })).toBe(null)
    expect(reading({ tokens: 10, window: 0 })).toBe(null)
    expect(reading({ window: 200_000 })).toBe(null)
    expect(reading({ tokens: 50_000, window: 200_000 })).toEqual({ tokens: 50_000, window: 200_000, percent: 25 })
  })
})
