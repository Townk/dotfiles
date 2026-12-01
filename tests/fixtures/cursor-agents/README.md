# Cursor agent `persist` fixtures

Captured 2026-11-30 from `cursor-agent 2026.11.30-6facbbb` (`agent persist`),
cwd `/tmp/cursor-persist-probe` (macOS resolves it to `/private/tmp/...`),
model `gemini-3.8-flash-low`, prompt `Reply with the single word OK and nothing else.`

- `persist-start.txt` — first stdout line of `agent persist [prompt]`; the
  command then attaches the TUI in the foreground (it does not return).
- `persist-list-empty.txt` — `agent persist list` with no sessions (exit 0).
- `persist-list-trust-blocked.txt` — session waiting on the Workspace Trust
  prompt (started without `--trust`): `Chat ID: -`, and `Task:` is the tmux
  pane title before any task, i.e. the machine's hostname (here the placeholder
  `my-mac.local`).
- `persist-list-ready.txt` — session after a finished turn. `Task:` is the tmux
  pane title (`Cursor Agent - ✅ Ready`; `Cursor Agent - ⏳ Working .··` while busy).
- `persist-list-working.txt` — not captured: `persist-list-ready.txt` with only
  the `Task:` line changed to the busy title above.
- `persist-stop.txt` / `persist-stop-missing.txt` — `agent persist stop <session>`
  (exit 0) and for an unknown session (exit 1).
- `binding.json` — `/tmp/cursor-agent-persist-$UID/bindings/<chatId>.json`
  while the session runs (removed on stop).
- `completion-stopped.status` — `/tmp/cursor-agent-persist-$UID/completions/cursor-agent/<session>.status`
  after `persist stop` (`version\nexit-status\nsignal\nreason\n`).
- `chat-meta.json` — `~/.config/cursor/chats/<md5 of /private/tmp/cursor-persist-probe>/<chatId>/meta.json`
  (no `title` key for this chat; has `cwd`).
- `transcript-success.jsonl` — `~/.cursor/projects/private-tmp-cursor-persist-probe/agent-transcripts/<chatId>/<chatId>.jsonl`
  after one completed turn.
- `transcript-aborted.jsonl` — same file after the first turn was interrupted
  (stdin EOF delivered Ctrl+D to the attached TUI); later overwritten by the success turn.

Sessions live on a private tmux server, `tmux -L cursor-agent`, named
`cursor-<cwd basename>-<workspace hash>-<version>-<suffix>`, with session options
`@cursor_managed 1`, `@cursor_workspace_hash`, `@cursor_session_version 1`,
`@cursor_chat_id <chatId>` (empty until the chat exists).
