import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { Step } from '../types'
import { unifiedDiff } from './diff'

const PANE = 'replay'
const MAX_STEPS = 200

const pending = atom({ plugin: 'replay-theater', key: 'pending' } as const, [] as Step[])
const replay = atom({ plugin: 'replay-theater', key: 'replay' } as const, [] as Step[])
const index = atom({ plugin: 'replay-theater', key: 'index' } as const, 0)

async function readText($: EngineInterface, path: string): Promise<string | null> {
  const text = await $.fs.read(path).catch(() => null)
  return typeof text === 'string' ? text : null
}

function open($: EngineInterface) {
  return $.ui.open({ id: PANE, title: 'Replay Theater', focus: true, closeOnEscape: true })
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.command.register({ name: 'replay', description: 'Step through the file edits of the last turn' })
    return next(e)
  })

  on('turn.start', async ($, e, next) => {
    await update($, pending, () => [])
    return next(e)
  })

  on('tool.call', async ($, e, next) => {
    if (e.tool === 'NotebookEdit') {
      const ran = await next(e)
      if (ran.deny === undefined && !ran.isError) {
        const note = `${e.edit_mode ?? 'replace'} ${e.cell_type ?? ''} cell ${e.cell_id ?? '(first)'}`.replace(/\s+/g, ' ')
        const { diff, added } = e.edit_mode === 'delete' ? { diff: '', added: 0 } : unifiedDiff('', e.new_source)
        await update($, pending, p => [...p, { tool: e.tool, file: e.notebook_path, isNew: false, added, removed: 0, diff, note }].slice(-MAX_STEPS))
      }
      return ran
    }
    if (e.tool !== 'Edit' && e.tool !== 'Write') return next(e)

    const before = await readText($, e.file_path)
    const ran = await next(e) // the edit runs untouched; this hook only watches
    if (ran.deny !== undefined || ran.isError) return ran

    const after = await readText($, e.file_path)
    const step: Step =
      after === null
        ? { tool: e.tool, file: e.file_path, isNew: before === null, added: 0, removed: 0, diff: '', note: 'file too large to diff' }
        : (() => {
            const d = unifiedDiff(before ?? '', after)
            return {
              tool: e.tool,
              file: e.file_path,
              isNew: before === null,
              added: d.added,
              removed: d.removed,
              diff: d.diff,
              note: d.hidden ? `${d.hidden} more changed lines not shown` : undefined,
            }
          })()
    if (step.diff || step.note) await update($, pending, p => [...p, step].slice(-MAX_STEPS))
    return ran
  })

  on('turn.complete', async ($, e, next) => {
    const result = await next(e)
    if (e.agentId) return result
    const steps = await read($, pending)
    if (steps.length > 0) {
      await update($, replay, () => steps)
      await update($, index, () => 0)
      await update($, pending, () => [])
      $.ui.toast(`${steps.length} edit${steps.length === 1 ? '' : 's'} recorded: /replay to step through`)
    }
    return result
  })

  on('command.run', { command: 'replay' }, async $ => {
    const steps = await read($, replay)
    if (steps.length === 0) return { text: 'Nothing to replay yet: no file was edited in the last turn.' }
    await update($, index, () => 0)
    await open($)
    return { text: `Replaying ${steps.length} edit${steps.length === 1 ? '' : 's'}.` }
  })

  on('ui.render', { component: 'Pane', requestId: PANE }, async ($, e) => {
    const { Box, Text, Button, Code } = $.ui.resolve(e)
    const steps = await read($, replay)
    const at = Math.min(await read($, index), steps.length - 1)
    const step = steps[at]
    if (!step) return <Text dimColor>Nothing to replay.</Text>

    const go = (by: number) => update($, index, i => Math.max(0, Math.min(steps.length - 1, i + by)))
    return (
      <Box flexDirection="column" paddingX={1}>
        <Text bold>{`Step ${at + 1}/${steps.length}  ${step.isNew ? 'created' : step.tool === 'Write' ? 'rewrote' : 'edited'} ${step.file}`}</Text>
        <Text>
          <Text color="green">{`+${step.added}`}</Text>
          <Text>{' '}</Text>
          <Text color="red">{`−${step.removed}`}</Text>
        </Text>
        {step.diff ? <Code source={step.diff} format="diff" path={step.file} wrap="truncate-end" /> : null}
        {step.note ? <Text dimColor>{step.note}</Text> : null}
        <Text> </Text>
        <Box>
          <Button hotkey="p" onPress={() => go(-1)}>Previous</Button>
          <Text>{'  '}</Text>
          <Button hotkey="n" variant="primary" autoFocus onPress={() => go(1)}>Next</Button>
          <Text>{'  '}</Text>
          <Button hotkey="q" role="dismiss" onPress={() => $.ui.close({ id: PANE })}>Close</Button>
        </Box>
      </Box>
    )
  })
}
