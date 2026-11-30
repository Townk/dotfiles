#!/usr/bin/env zsh
# input-common.zsh — input::* themed INLINE widgets (confirm/line/text/choose/
# form). SOURCED, never executed. The portable widget layer any script can use;
# mux::* (mux.zsh; zj::* are its aliases) floats these in a pane. Theme + boilerplate live here once.

_input_self="${(%):-%x}"
source "${_input_self:h}/theme-common.zsh"
source "${_input_self:h}/pick-common.zsh"
unset _input_self

# _input::bin — resolve the widget binary (the input shims invoke its
# `input` subcommand). Troupe consolidation: `troupe input` answers the
# exact same CLI as `ai-playbook input` (dialog.MainWithArgs — it IS the
# same code, imported), so troupe resolves FIRST and ai-playbook stays a
# working fallback until every box has the troupe pin installed. A
# zellij-spawned pane's PATH does NOT include ~/.local/share/go/bin (only
# the interactive profile adds it), so a bare `command -v` fails there →
# fall back to the known install paths. AI_PLAYBOOK_INPUT_BIN overrides
# everything (used by tests; the name predates the consolidation and any
# binary answering the `input` CLI is a valid value).
_input::bin() {
  local p name
  [[ -n "${AI_PLAYBOOK_INPUT_BIN:-}" ]] && { print -r -- "$AI_PLAYBOOK_INPUT_BIN"; return 0; }
  # troupe's lookup is common.zsh's (troupe::bin); the ai-playbook fallback
  # behind it is this function's alone and walks the same places.
  troupe::bin && return 0
  name=ai-playbook
  p="$(command -v "$name" 2>/dev/null)"
  [[ -n "$p" ]] && { print -r -- "$p"; return 0; }
  for p in "$HOME/.local/share/go/bin/$name" "$HOME/go/bin/$name"; do
    [[ -x "$p" ]] && { print -r -- "$p"; return 0; }
  done
  print -r -- "troupe"
}

# _input::troupe BIN <`input` argv…> — run one dialog: `BIN input …`, or,
# with $INPUT_NO_FRAME set and BIN troupe, the same dialog through troupe's
# own verb with --no-frame (only the verbs take it, troupe ≥ 0.2.7): a host
# pane that is already the modal (a Rex layer) wants no second border, and
# a borderless dialog redraws at once while its float resizes. --type T
# becomes the verb, --prompt P the first positional, anything after `--`
# the rest. The US/RS form stays on `input` (`troupe form` reads JSON).
# The verbs keep `input`'s contract: same stdout, 0/1/130.
#
# _INPUT_NO_FRAME_ARGS: the gaps of a borderless dialog in a Rex layer:
# one blank row above the title and two blank columns at each side (a cell
# here is about 2.5 times as tall as wide, so two columns is the nearest
# whole match for a row). None under the hint: the layer's own bottom inset
# plus the half row rex-modal leaves there (snap_band) make up that gap.
# Last on the line: it wins over a caller's own --padding.
typeset -ga _INPUT_NO_FRAME_ARGS=(--no-frame --padding 1 --hpad 2)
_input::troupe() {
  local bin="$1"; shift
  local verb="" prompt=""
  local -i t=${@[(i)--type]} d=${@[(i)--]}
  (( t < d )) && verb="${@[t+1]}"
  if [[ -z "${INPUT_NO_FRAME:-}" || "${bin:t}" != troupe || "$verb" == form || -z "$verb" ]]; then
    "$bin" input "$@"
    return
  fi
  local -a flags pos
  while (($#)); do
    case "$1" in
      --type)   shift; (($#)) && shift ;;
      --prompt) prompt="${2-}"; shift; (($#)) && shift ;;
      --danger|--warning|--multi|--measure) flags+=("$1"); shift ;;
      --) shift; pos+=("$@"); break ;;
      *) flags+=("$1" "${2-}"); shift; (($#)) && shift ;;
    esac
  done
  "$bin" "$verb" "${flags[@]}" "${_INPUT_NO_FRAME_ARGS[@]}" -- "$prompt" "${pos[@]}"
}

# input::confirm "Q" [--default yes|no] [--affirmative T] [--negative T]
#                    [--danger|--warning] [--title T] [--padding R] [--inset R]
# Shim over `ai-playbook input --type confirm`. Prints "yes"/"no"; exit 0/1/130.
# --danger/--warning recolor border+title+button (the binary forces default=no
# on danger). The themed chrome, keys, and hint all live in the binary now.
input::confirm() {
  local prompt="" default="yes" affirmative="Yes" negative="No"
  local danger=0 warning=0 title="" padding="" inset="" measure=0 width=""
  while (($#)); do
    case "$1" in
      --default)     default="${2:-yes}"; shift; (($#)) && shift ;;
      --affirmative) affirmative="${2:-Yes}"; shift; (($#)) && shift ;;
      --negative)    negative="${2:-No}"; shift; (($#)) && shift ;;
      --danger)      danger=1; shift ;;
      --warning)     warning=1; shift ;;
      --title)       title="${2-}"; shift; (($#)) && shift ;;
      --padding)     padding="${2-}"; shift; (($#)) && shift ;;
      --inset)       inset="${2-}"; shift; (($#)) && shift ;;
      --measure)     measure=1; shift ;;
      --width)       width="${2-}"; shift; (($#)) && shift ;;
      --icon|--margin|--header) shift; (($#)) && shift ;;
      --) shift; break ;;
      -*) shift ;;
      *)  [[ -z "$prompt" ]] && prompt="$1"; shift ;;
    esac
  done

  local bin; bin="$(_input::bin)"

  local -a flags=(--type confirm --affirmative "$affirmative" --negative "$negative")
  [[ -n "$title" ]]   && flags+=(--title "$title")
  [[ -n "$prompt" ]]  && flags+=(--prompt "$prompt")
  ((danger))          && flags+=(--danger)
  ((warning))         && flags+=(--warning)
  [[ "$default" == no ]] && flags+=(--default negative)
  [[ -n "$padding" ]] && flags+=(--padding "$padding")
  [[ -n "$inset" ]]   && flags+=(--inset "$inset")
  theme::args; flags+=("${AI_THEME_ARGS[@]}")

  if ((measure)); then
    flags+=(--measure)
    [[ -n "$width" ]] && flags+=(--width "$width")
    _input::troupe "$bin" "${flags[@]}"
    return
  fi

  # The binary exits 0 (confirmed) / 1 (declined) / 130 (cancel); map to yes/no.
  local rc=0
  _input::troupe "$bin" "${flags[@]}" >/dev/null || rc=$?
  case "$rc" in
    0) print -rn -- "yes"; return 0 ;;
    1) print -rn -- "no";  return 1 ;;
    *) return 130 ;;
  esac
}

# input::line "Q" [--placeholder P] [--value V] [--width N] [--title T]
# Shim over `ai-playbook input --type line`. Prints the typed line; 130 on
# empty/cancel.
input::line() {
  local prompt="" placeholder="" value="" width="" title="" padding="" inset="" measure=0
  while (($#)); do
    case "$1" in
      --placeholder) placeholder="${2-}"; shift; (($#)) && shift ;;
      --value)       value="${2-}"; shift; (($#)) && shift ;;
      --width)       width="${2-}"; shift; (($#)) && shift ;;
      --title)       title="${2-}"; shift; (($#)) && shift ;;
      --padding)     padding="${2-}"; shift; (($#)) && shift ;;
      --inset)       inset="${2-}"; shift; (($#)) && shift ;;
      --header)      prompt="${2-}"; shift; (($#)) && shift ;;
      --measure)     measure=1; shift ;;
      --icon|--margin) shift; (($#)) && shift ;;
      --) shift; break ;;
      -*) shift ;;
      *)  [[ -z "$prompt" ]] && prompt="$1"; shift ;;
    esac
  done

  local bin; bin="$(_input::bin)"

  local -a flags=(--type line)
  [[ -n "$title" ]]       && flags+=(--title "$title")
  [[ -n "$prompt" ]]      && flags+=(--prompt "$prompt")
  [[ -n "$value" ]]       && flags+=(--value "$value")
  [[ -n "$placeholder" ]] && flags+=(--placeholder "$placeholder")
  [[ -n "$padding" ]]     && flags+=(--padding "$padding")
  [[ -n "$inset" ]]       && flags+=(--inset "$inset")
  theme::args; flags+=("${AI_THEME_ARGS[@]}")

  if ((measure)); then
    flags+=(--measure)
    [[ -n "$width" ]] && flags+=(--width "$width")
    _input::troupe "$bin" "${flags[@]}"
    return
  fi

  local answer rc=0
  answer="$(_input::troupe "$bin" "${flags[@]}")" || rc=$?
  ((rc != 0)) && return 130
  [[ -n "$answer" ]] || return 130
  print -rn -- "$answer"
}

# input::text "Q" [--value V] [--height N] — multi-line via `ai-playbook input`,
# which self-renders matching chrome (title + rule + box).
input::text() {
  local prompt="" value="" height="" title="" width="" icon="" measure=0
  while (($#)); do
    case "$1" in
      --value)   value="${2-}"; shift; (($#)) && shift ;;
      --height)  height="${2-}"; shift; (($#)) && shift ;;
      --title)   title="${2-}"; shift; (($#)) && shift ;;
      --header)  prompt="${2-}"; shift; (($#)) && shift ;;
      --width)   width="${2-}"; shift; (($#)) && shift ;;
      --icon)    icon="${2-}"; shift; (($#)) && shift ;;
      --measure) measure=1; shift ;;
      --margin|--padding) shift; (($#)) && shift ;;
      --) shift; break ;;
      -*) shift ;;
      *)  [[ -z "$prompt" ]] && prompt="$1"; shift ;;
    esac
  done

  local bin; bin="$(_input::bin)"

  local -a args=(--type text)
  [[ -n "$title" ]]  && args+=(--title "$title")
  [[ -n "$prompt" ]] && args+=(--prompt "$prompt")
  [[ -n "$value" ]]  && args+=(--value "$value")
  [[ -n "$height" ]] && args+=(--height "$height")
  [[ -n "$icon" ]]   && args+=(--icon "$icon")
  theme::args; args+=("${AI_THEME_ARGS[@]}")

  if ((measure)); then
    args+=(--measure)
    [[ -n "$width" ]] && args+=(--width "$width")
    _input::troupe "$bin" "${args[@]}"
    return
  fi

  local answer rc=0
  answer="$(_input::troupe "$bin" "${args[@]}")" || rc=$?
  ((rc != 0)) && return 130
  [[ -n "$answer" ]] || return 130
  print -rn -- "$answer"
}

# input::choose "Q" [--multi] [--other LABEL] [--title T] [CHOICE...] — shim
# over `ai-playbook input --type choose`. Choices via argv (after first positional
# or after --). --multi: selections joined by newline. 130 on cancel/empty.
input::choose() {
  local question="" multi=0 other="" title="" measure=0 width=""
  local -a choices
  local _got_prompt=0
  while (($#)); do
    case "$1" in
      --multi)        multi=1; shift ;;
      --multi=*)      multi=1; shift ;;
      --other)        other="${2-}"; shift; (($#)) && shift ;;
      --title)        title="${2-}"; shift; (($#)) && shift ;;
      --header)       [[ -z "$question" ]] && question="${2-}"; shift; (($#)) && shift ;;
      --measure)      measure=1; shift ;;
      --width)        width="${2-}"; shift; (($#)) && shift ;;
      --icon|--margin|--padding) shift; (($#)) && shift ;;
      --) shift; choices+=("$@"); break ;;
      -*) shift ;;
      *)  if (( ! _got_prompt )); then question="$1"; _got_prompt=1; else choices+=("$1"); fi; shift ;;
    esac
  done

  local bin; bin="$(_input::bin)"

  local -a flags=(--type choose)
  [[ -n "$title" ]]    && flags+=(--title "$title")
  [[ -n "$question" ]] && flags+=(--prompt "$question")
  ((multi))            && flags+=(--multi)
  [[ -n "$other" ]]    && flags+=(--other "$other")
  theme::args; flags+=("${AI_THEME_ARGS[@]}")

  if ((measure)); then
    flags+=(--measure)
    [[ -n "$width" ]] && flags+=(--width "$width")
    flags+=(-- "${choices[@]}")
    _input::troupe "$bin" "${flags[@]}"
    return
  fi

  flags+=(-- "${choices[@]}")

  local answer rc=0
  answer="$(_input::troupe "$bin" "${flags[@]}")" || rc=$?
  ((rc != 0)) && return 130
  [[ -n "$answer" ]] || return 130
  print -rn -- "$answer"
}

# input::form [--title T] [--spec FILE] — shim over `ai-playbook input --type form`.
# Spec read from FILE (--spec) or stdin (written to a temp file); the binary owns
# the tab flow + field rendering. Answers printed as name<US>value joined by RS;
# exit 0 on submit, 130 on cancel.
#
# --json: the spec is a JSON array of {type,key,prompt,value,placeholder,
# height,options,…} and the answer is one JSON object — `troupe form --spec
# FILE --json`. The US/RS protocol above cannot pre-fill a line field; this
# one can. troupe alone speaks it: with any other widget binary this prints
# an error and returns 2. A non-cancel failure keeps its own status here
# (troupe's 2 for a bad spec or no terminal), so a caller can tell it apart
# from a cancel.
#
# IMPORTANT: the --measure path must NEVER read stdin. Parse args first, then
# branch on --measure before touching stdin. This prevents _zj::float's sizing
# probe from hanging when wargs has no --spec (cat on a live TTY blocks forever).
input::form() {
  local title="" spec_file="" _tmp_spec="" measure=0 width="" json=0 draft=""
  while (($#)); do
    case "$1" in
      --title)   title="${2-}"; shift; (($#)) && shift ;;
      --json)    json=1; shift ;;
      --draft)   draft="${2-}"; shift; (($#)) && shift ;;
      --spec)    spec_file="${2-}"; shift; (($#)) && shift ;;
      --measure) measure=1; shift ;;
      --width)   width="${2-}"; shift; (($#)) && shift ;;
      --) shift; break ;;
      -*) shift ;;
      *) shift ;;
    esac
  done

  local bin; bin="$(_input::bin)"

  if ((json)); then
    [[ "${bin:t}" == troupe ]] || {
      print -ru2 -- "input::form: --json needs troupe, not ${bin:t}"
      return 2
    }
    _input::form_json "$bin" "$title" "$spec_file" "$measure" "$width" "$draft"
    return
  fi

  # --measure path: run the binary in sizing mode WITHOUT reading stdin.
  # If no --spec was given, we omit --spec entirely (binary will measure against
  # an empty form and return nothing — _zj::float falls back to its per-type
  # constant). This is intentional: measure must never block.
  if ((measure)); then
    local -a flags=(--type form)
    [[ -n "$spec_file" ]] && flags+=(--spec "$spec_file")
    [[ -n "$title" ]] && flags+=(--title "$title")
    theme::args; flags+=("${AI_THEME_ARGS[@]}")
    flags+=(--measure)
    [[ -n "$width" ]] && flags+=(--width "$width")
    _input::troupe "$bin" "${flags[@]}"
    return
  fi

  # Normal (non-measure) path: read spec from --spec FILE or from stdin.
  # If no --spec, read stdin into a temp file (the binary requires a seekable
  # file; it also cannot read from the pane's stdin reliably).
  if [[ -z "$spec_file" ]]; then
    _tmp_spec="$(mktemp "${TMPDIR:-/tmp}/iform.XXXXXX")" || return 1
    cat > "$_tmp_spec"
    spec_file="$_tmp_spec"
  fi

  local -a flags=(--type form --spec "$spec_file")
  [[ -n "$title" ]] && flags+=(--title "$title")
  theme::args; flags+=("${AI_THEME_ARGS[@]}")

  local answer rc=0
  answer="$(_input::troupe "$bin" "${flags[@]}")" || rc=$?

  [[ -n "$_tmp_spec" ]] && rm -f -- "$_tmp_spec"

  ((rc != 0)) && return 130
  print -rn -- "$answer"
}

# _input::form_json BIN TITLE SPEC MEASURE WIDTH [DRAFT] — input::form --json's
# body: `troupe form`, which takes the common flags and the theme, and --json
# for a JSON answer. DRAFT (input::form --draft FILE) keeps the values in FILE
# as they are typed, until a submit removes it (troupe form --draft). The measure path, like input::form's, never reads stdin: no
# spec there means no height (the float falls back to its constant).
_input::form_json() {
  local bin="$1" title="$2" spec_file="$3" measure="$4" width="$5" draft="${6-}" _tmp_spec=""
  local -a flags
  if ((measure)); then
    [[ -n "$spec_file" ]] || return 1
    flags=(form --spec "$spec_file")
    [[ -n "$title" ]] && flags+=(--title "$title")
    [[ -n "${INPUT_NO_FRAME:-}" ]] && flags+=("${_INPUT_NO_FRAME_ARGS[@]}")
    theme::args; flags+=("${AI_THEME_ARGS[@]}" --measure)
    [[ -n "$width" ]] && flags+=(--width "$width")
    "$bin" "${flags[@]}"
    return
  fi
  if [[ -z "$spec_file" ]]; then
    _tmp_spec="$(mktemp "${TMPDIR:-/tmp}/iform.XXXXXX")" || return 1
    cat > "$_tmp_spec"
    spec_file="$_tmp_spec"
  fi
  flags=(form --spec "$spec_file" --json)
  [[ -n "$draft" ]] && flags+=(--draft "$draft")
  [[ -n "$title" ]] && flags+=(--title "$title")
  [[ -n "${INPUT_NO_FRAME:-}" ]] && flags+=("${_INPUT_NO_FRAME_ARGS[@]}")
  theme::args; flags+=("${AI_THEME_ARGS[@]}")
  local answer rc=0
  answer="$("$bin" "${flags[@]}")" || rc=$?
  [[ -n "$_tmp_spec" ]] && rm -f -- "$_tmp_spec"
  ((rc != 0)) && return $rc
  print -rn -- "$answer"
}
