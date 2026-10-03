export type Step = {
  tool: string
  file: string
  isNew: boolean
  added: number
  removed: number
  diff: string
  note?: string
}

declare module 'claude-code' {
  interface PluginState {
    'replay-theater': { pending: Step[]; replay: Step[]; index: number }
  }
}
