export type Kind =
  | 'delete'
  | 'reset'
  | 'clean'
  | 'discard'
  | 'force-push'
  | 'branch-delete'
  | 'stash-drop'
  | 'migration'
  | 'sql'

export type Risk = { kind: Kind; title: string; targets: string[]; hasX: boolean }

// Directories a build recreates; deleting them is routine, not worth a pause.
const REGENERABLE = /^(?:\.\/)?(?:node_modules|dist|build|out|target|coverage|__pycache__|\.next|\.nuxt|\.turbo|\.cache|\.pytest_cache|\.venv)\/?$/

const MIGRATION =
  /\b(?:prisma\s+(?:migrate\s+(?:reset|deploy)|db\s+push)|drizzle-kit\s+(?:push|drop)|alembic\s+downgrade|knex\s+migrate:(?:rollback|latest)|sequelize(?:-cli)?\s+db:migrate|rails\s+db:(?:migrate|reset|drop)|rake\s+db:(?:migrate|reset|drop)|manage\.py\s+(?:migrate|flush)|(?:flyway|liquibase)\s+(?:migrate|clean|update))\b/
const SQL = /\b(?:drop\s+(?:table|database|schema)|truncate\s+table)\b/i

const risk = (kind: Kind, title: string, targets: string[] = [], hasX = false): Risk => ({ kind, title, targets, hasX })

// Quoting is not modelled: a separator inside quotes only splits a segment early.
function segments(command: string): string[][] {
  return command
    .split(/&&|\|\||[;|\n]/)
    .map(s => s.trim().split(/\s+/).filter(Boolean))
    .filter(t => t.length > 0)
}

const unquote = (t: string) => t.replace(/^['"]|['"]$/g, '')

function classifyGit(t: string[]): Risk | null {
  const at = t[1] === '-C' ? 3 : 1
  const sub = t[at]
  const rest = t.slice(at + 1)
  const has = (re: RegExp) => rest.some(a => re.test(a))
  const paths = rest.filter(a => !a.startsWith('-')).map(unquote)

  if (sub === 'reset' && has(/^--hard$/)) return risk('reset', 'git reset --hard discards every uncommitted change to tracked files')
  if (sub === 'clean' && has(/^-[a-z]*f|^--force$/)) {
    return risk('clean', 'git clean deletes untracked files for good', [], has(/^-[a-z]*x/))
  }
  if (sub === 'checkout' && (rest.includes('--') || (paths.length === 1 && paths[0] === '.'))) {
    return risk('discard', 'git checkout overwrites working-tree files', paths)
  }
  if (sub === 'restore' && !has(/^(?:--staged|-S)$/)) return risk('discard', 'git restore overwrites working-tree files', paths)
  if (sub === 'push' && has(/^(?:-f|--force|--force-with-lease(?:=.*)?|\+.*)$/)) {
    return risk('force-push', 'a force push rewrites history on the remote')
  }
  if (sub === 'branch' && has(/^-D$/)) return risk('branch-delete', 'git branch -D drops a branch even if it is unmerged', paths)
  if (sub === 'stash' && (rest[0] === 'drop' || rest[0] === 'clear')) return risk('stash-drop', 'dropped stashes are hard to recover')
  return null
}

function classifyDelete(t: string[]): Risk | null {
  const isRecursive = t.slice(1).some(f => /^-[a-zA-Z]*[rR]/.test(f) || f === '--recursive')
  if (!isRecursive) return null
  const targets = t.slice(1).filter(a => !a.startsWith('-')).map(unquote)
  if (targets.length > 0 && targets.every(p => REGENERABLE.test(p))) return null
  return risk('delete', 'a recursive delete leaves no trash to recover from', targets)
}

// null when nothing in the command needs holding.
export function classify(command: string): Risk | null {
  for (const t of segments(command)) {
    const cmd = t[0]?.replace(/^.*\//, '')
    const found = cmd === 'rm' ? classifyDelete(t) : cmd === 'git' ? classifyGit(t) : null
    if (found) return found
    if (cmd === 'find' && t.includes('-delete')) return risk('delete', 'find -delete removes every match')
  }
  if (MIGRATION.test(command)) return risk('migration', 'a migration changes the database it is configured for')
  if (SQL.test(command)) return risk('sql', 'this statement destroys data in the database it reaches')
  return null
}
