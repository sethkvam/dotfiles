import { expect, test } from 'claude-code/testing'

const band = (bodyColumns: number) => ({
  plugin: 'token-weather',
  surface: 'terminal' as const,
  component: 'AbovePrompt' as const,
  props: { hasSurvey: false, isWorking: false, maxRows: 10, bodyColumns, scroll: { offset: 0, bodyRows: 10 }, view: {} },
})

const turn = { answer: '', durationMs: 1, isAborted: false, turnId: 't', reason: 'answer' as const }
const start = { cwd: '/', surface: 'terminal' as const, isInteractive: true }

test('the band shows at session start and updates after each turn', async ($, on) => {
  let used = 50_000
  on('session.usage', () => ({ value: { startedAt: 0, context: { tokens: used, window: 200_000 }, rateLimits: [] } }))
  on('session.start', ($, e) => ({ cwd: e.cwd }))
  on('turn.complete', () => ({ text: '' }))

  await $.session.start(start)
  let ui = await $.ui.mount(band(120))
  expect(await ui.find({ type: 'Text', text: '☁ Cloudy' })).toBeDefined()
  expect(await ui.find({ type: 'Text', text: '25% of context' })).toBeDefined()
  await ui.unmount()

  // a reload fires session.start again; it must not add a second bar
  await $.session.start(start)
  await $.turn.complete(turn)
  ui = await $.ui.mount(band(120))
  expect(await ui.find({ type: 'Text', text: /^ {2}▃▃$/ })).toBeDefined()
  expect(await ui.find({ type: 'Text', text: 'steady' })).toBeDefined()
  await ui.unmount()

  used = 150_000
  await $.turn.complete(turn)
  ui = await $.ui.mount(band(120))
  expect(await ui.find({ type: 'Text', text: '☇ Storm' })).toBeDefined()
  expect(await ui.find({ type: 'Text', text: '▲ +100k last turn' })).toBeDefined()
  await ui.unmount()

  ui = await $.ui.mount(band(40))
  expect(await ui.find({ type: 'Text', text: /[▁▂▃▄▅▆▇█]/ })).toBeUndefined()
  expect(await ui.find({ type: 'Text', text: 'last turn' })).toBeUndefined()
  expect(await ui.find({ type: 'Text', text: '150k / 200k' })).toBeDefined()
  await ui.unmount()
})
