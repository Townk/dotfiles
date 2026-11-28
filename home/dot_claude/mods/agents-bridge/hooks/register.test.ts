import { test, expect } from 'claude-code/testing'
import { STATE_DIR, describeTool, type Snapshot } from './register'

test('describes a tool call in one line', async () => {
  expect(describeTool({ tool: 'Bash', command: 'ls -la', description: 'List   files' })).toBe('Bash: List files')
  expect(describeTool({ tool: 'Edit', file_path: '/a/b/init.lua.tmpl' })).toBe('Edit: init.lua.tmpl')
  expect(describeTool({ tool: 'Grep', pattern: 'TODO' })).toBe('Grep: TODO')
  expect(describeTool({ tool: 'ListAgents' })).toBe('ListAgents')
})

type On = Parameters<Parameters<typeof test>[1]>[1]

// What the bridge reads from the engine, answered from memory.
const engine = (on: On, home: string | undefined, log: string[] = []) => {
  on('env.get', ($, e) => ({ value: e.name === 'HOME' ? home : undefined }))
  on('session.id', () => ({ value: 's-1' }))
  on('session.cwd', () => ({ value: '/work' }))
  on('session.model', () => ({ value: 'fable' }))
  on('session.usage', () => ({
    value: { startedAt: 0, context: { tokens: 50_000, window: 200_000, percent: 25 }, rateLimits: [] },
  }))
  on('agent.list', () => ({ value: [] }))
  on('clock.now', () => ({ value: 1000 }))
  on('ui.log', ($, e) => { log.push(String(e.text)); return { value: undefined } })
  on('session.start', ($, e) => ({ cwd: e.cwd }))
}

test('writes a snapshot at session start, under the session id', async ($, on) => {
  const written: Record<string, string> = {}
  const log: string[] = []
  engine(on, '/home/me', log)
  on('fs.write', ($, e) => { written[e.path] = e.text; return { value: undefined } })

  await $.session.start({ cwd: '/tmp', surface: null, isInteractive: false })

  expect(log).toEqual([])
  expect(Object.keys(written)).toEqual([`/home/me/${STATE_DIR}/s-1.json`])
  const snapshot = JSON.parse(written[`/home/me/${STATE_DIR}/s-1.json`]) as Snapshot
  expect(snapshot).toEqual({
    v: 1, sessionId: 's-1', cwd: '/work', model: 'fable', updatedAt: 1000, turn: null, lastTurnMs: null,
    now: '', context: { tokens: 50_000, window: 200_000, percent: 25 }, agents: [], ended: false,
  })
})

test('writes nothing when HOME is unknown', async ($, on) => {
  let writes = 0
  engine(on, undefined)
  on('fs.write', () => { writes++; return { value: undefined } })

  await $.session.start({ cwd: '/tmp', surface: null, isInteractive: false })

  expect(writes).toBe(0)
})
