export type Held = { command: string; title: string; lines: string[] }

declare module 'claude-code' {
  interface PluginState {
    'blast-radius': { held: Held | null }
  }
}
