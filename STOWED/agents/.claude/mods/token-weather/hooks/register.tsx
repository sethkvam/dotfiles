import { atom, read, update } from 'claude-code'
import type { EngineInterface, Register } from 'claude-code'

import type { Reading } from '../types'
import { delta, HISTORY, reading, sparkline, tokens, weather } from './forecast'

const history = atom({ plugin: 'token-weather', key: 'history' } as const, [] as Reading[])
const NARROW = 60 // below this many columns, drop the sparkline and the change readout

async function measure($: EngineInterface, isStart: boolean) {
  const r = reading((await $.session.usage())?.context)
  if (!r) return
  await update($, history, h => {
    const last = h[h.length - 1]
    // session.start fires again on every reload; don't add a duplicate bar for it
    if (isStart && last && last.tokens === r.tokens && last.window === r.window) return h
    return [...h, r].slice(-HISTORY)
  })
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    const result = await next(e)
    await measure($, true)
    return result
  })

  on('turn.complete', async ($, e, next) => {
    const result = await next(e)
    if (!e.agentId) await measure($, false)
    return result
  })

  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    const past = await read($, history) // not `h`: JSX compiles against the global h
    const last = past[past.length - 1]
    if (e.props.hasSurvey || !last) return next(e)

    const { Box, Text } = $.ui.resolve(e)
    const w = weather(last.percent)
    const isWide = e.props.bodyColumns >= NARROW
    const change = isWide ? delta(past) : null

    return (
      <Box paddingX={1}>
        <Text color={w.color} bold>
          {w.icon} {w.word}
        </Text>
        <Text>{`  ${last.percent}% of context  `}</Text>
        <Text dimColor>{`${tokens(last.tokens)} / ${tokens(last.window)}`}</Text>
        {isWide ? <Text color={w.color}>{`  ${sparkline(past)}`}</Text> : null}
        {change ? <Text dimColor>{`  ${change}`}</Text> : null}
      </Box>
    )
  })
}
