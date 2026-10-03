import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { Held } from '../types'
import { classify } from './classify'
import type { Risk } from './classify'

const PANE = 'blast-radius'
const MAX_LINES = 12

const held = atom({ plugin: 'blast-radius', key: 'held' } as const, null as Held | null)

type Decision = 'proceed' | 'cancel'
let decide: ((d: Decision) => void) | null = null
let queue: Promise<unknown> = Promise.resolve() // one question at a time when tool calls run in parallel

async function capture($: EngineInterface, argv: string[]): Promise<string[]> {
  const out = await $.process.run(argv, { timeoutMs: 10_000 }).catch(() => null)
  return out && out.exitCode === 0 ? out.stdout.split('\n').filter(Boolean) : []
}

const cap = (lines: string[]) =>
  lines.length > MAX_LINES ? [...lines.slice(0, MAX_LINES), `… and ${lines.length - MAX_LINES} more`] : lines

// Read-only previews only: nothing here changes the working tree.
async function measure($: EngineInterface, risk: Risk): Promise<string[]> {
  const t = risk.targets
  switch (risk.kind) {
    case 'delete': {
      if (t.length === 0) return ['No preview: the matches are decided when the command runs.']
      const [sizes, status] = await Promise.all([capture($, ['du', '-sh', '--', ...t]), capture($, ['git', 'status', '--short', '--', ...t])])
      const untracked = status.filter(l => l.startsWith('??')).length
      const edited = status.length - untracked
      return cap([
        ...sizes,
        ...(untracked ? [`${untracked} untracked path(s): git cannot bring these back`] : []),
        ...(edited ? [`${edited} path(s) with uncommitted changes`] : []),
      ])
    }
    case 'reset': {
      const status = (await capture($, ['git', 'status', '--short'])).filter(l => !l.startsWith('??'))
      return cap(status.length ? status : ['No uncommitted changes to tracked files.'])
    }
    case 'clean': {
      const would = await capture($, ['git', 'clean', '-nd', ...(risk.hasX ? ['-x'] : [])])
      return cap(would.length ? would : ['Nothing to clean.'])
    }
    case 'discard': {
      const stat = await capture($, ['git', 'diff', '--stat', '--', ...t.filter(p => p !== '--')])
      return cap(stat.length ? stat : ['No unstaged changes under those paths.'])
    }
    case 'force-push': {
      const lost = await capture($, ['git', 'log', '--oneline', 'HEAD..@{u}'])
      return cap(lost.length ? ['Remote commits this would overwrite:', ...lost] : ['No upstream commits found that this would overwrite.'])
    }
    case 'branch-delete': {
      const only = (await Promise.all(t.map(b => capture($, ['git', 'log', '--oneline', b, '--not', '--remotes'])))).flat()
      return cap(only.length ? ['Commits that exist only on that branch:', ...only] : ['Every commit on it is also on a remote.'])
    }
    case 'stash-drop':
      return cap(await capture($, ['git', 'stash', 'list']))
    default:
      return ['No preview: this runs against whatever the command is configured for. Check the target first.']
  }
}

export const register: Register = on => {
  on('tool.call', { tool: 'Bash' }, async ($, e, next) => {
    const risk = classify(e.command)
    if (!risk) return next(e)

    const lines = await measure($, risk)
    const entry: Held = { command: e.command, title: risk.title, lines }

    const asked = queue.then(async (): Promise<Decision> => {
      await update($, held, () => entry)
      const opened = await $.ui.open({ id: PANE, title: 'Blast Radius', focus: true, closeOnEscape: true, holdToasts: true })
      if (!opened.isPlaced) {
        // No room for a pane (narrow terminal, headless surface): ask in the engine's own dialog.
        await $.ui.close({ id: PANE }).catch(() => {})
        const answer = await $.ui.ask(`Blast Radius: ${risk.title}\n${e.command}\n${lines.join('\n')}\n\nRun it?`, ['Cancel', 'Proceed']).catch(() => 'Cancel')
        return answer === 'Proceed' ? 'proceed' : 'cancel'
      }
      return new Promise<Decision>(resolve => {
        decide = resolve
      })
    })
    queue = asked.catch(() => {})
    const decision = await asked

    decide = null
    await update($, held, () => null)
    await $.ui.close({ id: PANE }).catch(() => {})

    return decision === 'proceed'
      ? next(e)
      : { deny: `Blast Radius held this command and the user chose not to run it (${risk.title}). Ask what they want instead of retrying it.` }
  })

  // Escape or the close mark counts as Cancel.
  on('ui.close', { id: PANE }, async ($, e, next) => {
    decide?.('cancel')
    return next(e)
  })

  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const { Box, Text, Button } = $.ui.resolve(e)
    const h = await read($, held)
    if (!h) return <Text dimColor>Nothing held.</Text>

    return (
      <Box flexDirection="column" paddingX={1}>
        <Text color="red" bold>{`Held: ${h.title}`}</Text>
        <Text dimColor>{h.command}</Text>
        <Text> </Text>
        {h.lines.map(line => (
          <Text>{line}</Text>
        ))}
        <Text> </Text>
        <Box>
          <Button hotkey="1" variant="secondary" onPress={() => decide?.('proceed')}>Proceed</Button>
          <Text>{'  '}</Text>
          <Button hotkey="2" variant="primary" autoFocus onPress={() => decide?.('cancel')}>Cancel</Button>
        </Box>
      </Box>
    )
  })
}
