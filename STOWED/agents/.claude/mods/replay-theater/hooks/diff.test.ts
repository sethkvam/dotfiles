import { expect, test } from 'claude-code/testing'

import { unifiedDiff } from './diff'

test('a one-line change shows as one hunk with context', async () => {
  const d = unifiedDiff('a\nb\nc\nd\ne\nf\ng\n', 'a\nb\nc\nX\ne\nf\ng\n')
  expect(d).toMatchObject({ added: 1, removed: 1, hidden: 0 })
  expect(d.diff).toBe('@@ -1,7 +1,7 @@\n a\n b\n c\n-d\n+X\n e\n f\n g')
})

test('a new file is all additions; an unchanged one is empty', async () => {
  expect(unifiedDiff('', 'x\ny')).toMatchObject({ added: 2, removed: 0, diff: '@@ -1,0 +1,2 @@\n+x\n+y' })
  expect(unifiedDiff('same', 'same').diff).toBe('')
})

test('a huge rewrite is cut and says how much is hidden', async () => {
  const big = Array.from({ length: 200 }, (_, i) => `line ${i}`).join('\n')
  const d = unifiedDiff('', big)
  expect(d.added).toBe(200)
  expect(d.hidden).toBe(140)
  expect(d.diff.length).toBeLessThan(10_000)
})
