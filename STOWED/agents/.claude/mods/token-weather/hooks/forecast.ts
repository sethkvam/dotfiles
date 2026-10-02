import type { Reading } from '../types'

export const HISTORY = 13 // 12 bars plus one earlier reading for the delta
const BARS = '▁▂▃▄▅▆▇█'

export type Weather = { icon: string; word: string; color: string }

export function weather(percent: number): Weather {
  if (percent < 25) return { icon: '☀', word: 'Clear', color: 'yellow' }
  if (percent < 50) return { icon: '☁', word: 'Cloudy', color: 'cyan' }
  if (percent < 75) return { icon: '☂', word: 'Showers', color: 'blue' }
  if (percent < 90) return { icon: '☇', word: 'Storm', color: 'magenta' }
  return { icon: '↯', word: 'Compact soon', color: 'red' }
}

// null until the engine has a usable reading (no tokens yet, or no window)
export function reading(context: { tokens?: number; window?: number; percent?: number } | undefined): Reading | null {
  if (!context?.window || context.tokens === undefined) return null
  return {
    tokens: context.tokens,
    window: context.window,
    percent: context.percent ?? Math.round((context.tokens / context.window) * 100),
  }
}

export function tokens(n: number): string {
  if (n >= 1_000_000) return `${trim(n / 1_000_000)}M`
  if (n >= 1_000) return `${trim(n / 1_000)}k`
  return String(n)
}

function trim(n: number): string {
  return n.toFixed(1).replace(/\.0$/, '')
}

export function sparkline(history: Reading[]): string {
  return history
    .slice(-12)
    .map(r => BARS[Math.min(7, Math.max(0, Math.floor((r.percent / 100) * 8)))])
    .join('')
}

export function delta(history: Reading[]): string | null {
  const [before, now] = history.slice(-2)
  if (!before || !now) return null
  const d = now.tokens - before.tokens
  if (d === 0) return 'steady'
  return d > 0 ? `▲ +${tokens(d)} last turn` : `▼ −${tokens(-d)} last turn`
}
