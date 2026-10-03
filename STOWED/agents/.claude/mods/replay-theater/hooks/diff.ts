const CONTEXT = 3
const MAX_CHANGED = 60 // lines per side; the Code element takes at most 10000 characters
const MAX_WIDTH = 200

const lines = (s: string) => (s === '' ? [] : s.split('\n'))
const clip = (l: string) => (l.length > MAX_WIDTH ? `${l.slice(0, MAX_WIDTH)}…` : l)

export type Diff = { diff: string; added: number; removed: number; hidden: number }

// One hunk: the common head and tail are trimmed and the changed middle shown with context.
// A single Edit is exactly that shape; a rewritten file shows as one wide hunk.
export function unifiedDiff(before: string, after: string): Diff {
  const a = lines(before)
  const b = lines(after)
  let head = 0
  while (head < a.length && head < b.length && a[head] === b[head]) head++
  let tail = 0
  while (tail < a.length - head && tail < b.length - head && a[a.length - 1 - tail] === b[b.length - 1 - tail]) tail++

  const gone = a.slice(head, a.length - tail)
  const came = b.slice(head, b.length - tail)
  if (gone.length === 0 && came.length === 0) return { diff: '', added: 0, removed: 0, hidden: 0 }
  const shownGone = gone.slice(0, MAX_CHANGED)
  const shownCame = came.slice(0, MAX_CHANGED)
  const hidden = gone.length - shownGone.length + (came.length - shownCame.length)

  const start = Math.max(0, head - CONTEXT)
  const lead = a.slice(start, head)
  const trail = hidden ? [] : a.slice(a.length - tail, a.length - tail + CONTEXT)
  const body = [
    ...lead.map(l => ` ${clip(l)}`),
    ...shownGone.map(l => `-${clip(l)}`),
    ...shownCame.map(l => `+${clip(l)}`),
    ...trail.map(l => ` ${clip(l)}`),
  ]
  if (body.length === 0) return { diff: '', added: 0, removed: 0, hidden: 0 }

  const oldLen = lead.length + shownGone.length + trail.length
  const newLen = lead.length + shownCame.length + trail.length
  return {
    diff: [`@@ -${start + 1},${oldLen} +${start + 1},${newLen} @@`, ...body].join('\n'),
    added: came.length,
    removed: gone.length,
    hidden,
  }
}
