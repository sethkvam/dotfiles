import { expect, test } from 'claude-code/testing'

import { classify } from './classify'

test('holds destructive commands, including inside compound ones', async () => {
  expect(classify('rm -rf src')?.kind).toBe('delete')
  expect(classify('cd app && rm -fr ./data')?.targets).toEqual(['./data'])
  expect(classify('git reset --hard HEAD~1')?.kind).toBe('reset')
  expect(classify('git clean -fdx')).toMatchObject({ kind: 'clean', hasX: true })
  expect(classify('git push origin main --force-with-lease')?.kind).toBe('force-push')
  expect(classify('git branch -D feature')?.targets).toEqual(['feature'])
  expect(classify('git checkout -- .')?.kind).toBe('discard')
  expect(classify('npx prisma migrate reset')?.kind).toBe('migration')
  expect(classify('psql -c "DROP TABLE users"')?.kind).toBe('sql')
})

test('lets routine commands through', async () => {
  expect(classify('rm file.txt')).toBeNull()
  expect(classify('rm -rf node_modules dist')).toBeNull()
  expect(classify('git reset --soft HEAD~1')).toBeNull()
  expect(classify('git restore --staged .')).toBeNull()
  expect(classify('git push origin main')).toBeNull()
  expect(classify('git branch -d merged')).toBeNull()
  expect(classify('ls -la && echo done')).toBeNull()
})
