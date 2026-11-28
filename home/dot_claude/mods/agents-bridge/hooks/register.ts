import type { EngineInterface, Register } from 'claude-code'

// Where the snapshots go, under $HOME: one <session id>.json per session.
// The Rex agents panel (~/.local/libexec/claude-agents-panel) reads them.
export const STATE_DIR = '.claude/agents-panel'

// What one snapshot holds. The panel treats every field as optional.
export type Snapshot = {
  v: 1
  sessionId: string
  cwd: string
  model: string
  updatedAt: number
  // The turn under way: when it began and how many tool calls it has made.
  turn: { startedAt: number; steps: number } | null
  // How long the last finished turn took.
  lastTurnMs: number | null
  // The tool call under way, as one line; '' between calls.
  now: string
  context: { tokens: number | null; window: number; percent: number | null } | null
  agents: { id: string; type: string; description: string; status: string }[]
  ended: boolean
}

const oneLine = (text: string, limit: number) => text.replace(/\s+/g, ' ').trim().slice(0, limit)

// One line saying what a tool call does: its own description when it has one,
// else the file, command or query it was given.
export const describeTool = (call: Record<string, unknown>): string => {
  const field = (name: string) => (typeof call[name] === 'string' ? (call[name] as string) : '')
  const file = field('file_path') || field('notebook_path')
  const detail =
    field('description') ||
    (file && file.slice(file.lastIndexOf('/') + 1)) ||
    field('command') || field('pattern') || field('url') || field('query') || field('skill')
  const tool = String(call.tool)
  return oneLine(detail ? `${tool}: ${detail}` : tool, 160)
}

// The session's state between hooks. A module serves one session, and a reload
// starts these over, which only costs the turn under way its timer.
let turn: Snapshot['turn'] = null
let lastTurnMs: number | null = null
let now = ''
let ended = false

// Reads what the engine knows and writes the snapshot. It must never fail a
// hook: the bridge only observes, so every error ends up in the debug log.
const flush = async ($: EngineInterface) => {
  try {
    const home = await $.env.get('HOME')
    if (!home) return
    const [sessionId, cwd, model, usage, agents, updatedAt] = await Promise.all([
      $.session.id(), $.session.cwd(), $.session.model(), $.session.usage(), $.agent.list(), $.clock.now(),
    ])
    const snapshot: Snapshot = {
      v: 1, sessionId, cwd, model, updatedAt, turn, lastTurnMs, now,
      context: {
        tokens: usage.context.tokens ?? null,
        window: usage.context.window,
        percent: usage.context.percent ?? null,
      },
      agents: agents
        .filter(a => a.status === 'running' || a.status === 'pending' || a.status === 'waiting')
        .map(a => ({ id: a.id, type: a.type, description: oneLine(a.description, 120), status: a.status })),
      ended,
    }
    await $.fs.write(`${home}/${STATE_DIR}/${sessionId}.json`, JSON.stringify(snapshot))
  } catch (err) {
    $.ui.log(`agents-bridge: ${String(err).slice(0, 200)}`, { to: 'debug' })
  }
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    const started = await next(e)
    await flush($)
    return started
  })

  on('turn.start', async ($, e, next) => {
    const result = await next(e)
    if (e.agentId === undefined) {
      turn = { startedAt: await $.clock.now(), steps: 0 }
      now = ''
      await flush($)
    }
    return result
  })

  on('tool.call', async ($, e, next) => {
    const isMain = e.agentId === undefined
    if (isMain) {
      if (turn) turn = { ...turn, steps: turn.steps + 1 }
      now = describeTool(e as unknown as Record<string, unknown>)
      await flush($)
    }
    try {
      return await next(e)
    } finally {
      if (isMain) now = ''
      // A subagent's call changes the agent list, the main loop's the context.
      await flush($)
    }
  })

  on('turn.complete', async ($, e, next) => {
    const result = await next(e)
    if (e.agentId === undefined) {
      turn = null
      now = ''
      lastTurnMs = e.durationMs
      await flush($)
    }
    return result
  })

  on('session.end', async ($, e, next) => {
    ended = true
    turn = null
    now = ''
    await flush($)
    return next(e)
  })
}
