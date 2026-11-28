#!/usr/bin/env zsh
# mux.zsh — mux-agnostic terminal-multiplexer shim (migration spec §2/§3).
#
# Off-PATH internal library, SOURCED (not executed):
#     source "$HOME/.local/lib/mux.zsh"
#
# Public mux::* API + runtime backend dispatch; zj::* kept as permanent
# aliases (spec §2 — cheap, honors "no loss"). This file replaced
# lib/zellij.zsh as the widget/picker entry point in migration Phase 1; the
# zellij backend and that compat shim were removed on 2026-11-27.
#
# TWO FLAVORS. This one is the full shim: the widget/picker API on top of
# everything in mux-bootstrap.zsh, which holds backend detection and the
# session/screen/pane/tab/info verbs. Sourcing this file therefore gets you
# the whole mux::* surface, exactly as before the split — but it also drags
# in fzf and gum, so a SHELL STARTUP path must source mux-bootstrap.zsh
# instead (pick-common `die`s at source time when fzf is missing, and the
# three *-common libraries cost ~50ms against the bootstrap's ~1.5ms).
# Backend resolution and the mux::backend contract are documented there.
#
# We source pick-common.zsh because the inline pick path IS pick::start;
# input-common gives the input::* inline widgets.

_mux_self="${(%):-%x}"
source "${_mux_self:h}/mux-bootstrap.zsh"
unset _mux_self

_mux_self="${(%):-%x}"
source "${_mux_self:h}/pick-common.zsh"
unset _mux_self

_mux_self="${(%):-%x}"
source "${_mux_self:h}/input-common.zsh"
unset _mux_self

# _mux::widgets_float — true when the current backend renders widgets as
# floating modals ("none" renders inline). Only the backends with a float
# implementation below.
_mux::widgets_float() {
  case "$(mux::backend)" in
    tmux | rex) mux::available ;;
    *) return 1 ;;
  esac
}

# Backend-dispatching float primitives (same argv contract on every backend).
_mux::float() {
  case "$(mux::backend)" in
    tmux) _mux_tx_float "$@" ;;
    rex) _mux_rx_float "$@" ;;
    *) return 1 ;;
  esac
}
_mux::pick_float() {
  case "$(mux::backend)" in
    tmux) _mux_tx_pick_float "$@" ;;
    rex) _mux_rx_pick_float "$@" ;;
    *) return 1 ;;
  esac
}

# mux::pick [pane opts] [pick::start opts...] — read picker rows on stdin,
# print the selection on stdout. Identical contract to pick::start, plus
# optional caller-defined pane geometry:
#
#   --pane-width SPEC / --pane-height SPEC   the floating pane size, a percent
#       ("70%") or an integer cell/row count. Defaults: 70% / 60% (the glyph
#       picker size).
#
#   * Inline (no float backend) -> exactly `pick::start "$@"`; pane opts are
#     ignored.
#   * tmux / Rex -> the fzf UI runs in a BORDERLESS float via the backend's
#     modal scaffolding and the chosen value is captured back through a FIFO
#     (see _mux_tx_pick_float / _mux_rx_pick_float).
#
# Caveat: the capture channel returns the *selection*, so --copy-only and the
# insert-without-dismiss background sink are not meaningful through the float
# (their clipboard/cache side effects would land in the pane process, not
# here). Use plain return-value pickers with the floating path.
mux::pick() {
  local pane_w="70%" pane_h="60%"
  local header=""
  local -a pick_args=()
  while (($#)); do
    case "$1" in
      --pane-width)
        pane_w="${2:-}"
        shift 2
        ;;
      --pane-width=*)
        pane_w="${1#*=}"
        shift
        ;;
      --pane-height)
        pane_h="${2:-}"
        shift 2
        ;;
      --pane-height=*)
        pane_h="${1#*=}"
        shift
        ;;
      --header)
        header="${2:-}"
        pick_args+=("$1" "${2:-}")
        shift 2
        ;;
      --header=*)
        header="${1#--header=}"
        pick_args+=("$1")
        shift
        ;;
      *)
        pick_args+=("$1")
        shift
        ;;
    esac
  done

  if ! _mux::widgets_float; then
    pick::start "${pick_args[@]}"
    return
  fi

  _mux::pick_float "$pane_w" "$pane_h" "$header" "${pick_args[@]}"
}

# Each public widget: split off --pane-* (consumed by the float backend), keep
# the rest as widget args. Inline backends → the input:: widget. Default
# per-type geometry is supplied here and overridden by any caller --pane-*.
# Title vs content: `--title TEXT` sets the ▓▓▓ header (the dialog title); the
# positional arg is the content (the widget prompt / form title / textarea
# header). When --title is omitted PANE_TITLE is "" — the widget receives no
# header, only the prompt, so the question renders exactly once.
_mux::split_pane_opts() {  # → reply (geom), PANE_TITLE (header), PANE_REST (widget args)
  reply=(); PANE_REST=(); PANE_TITLE=""
  local _ht=0
  while (($#)); do
    case "$1" in
      --pane-width|--pane-height|--pane-x|--pane-y) reply+=("$1" "${2-}"); shift 2 ;;
      --title) PANE_TITLE="${2-}"; _ht=1; shift 2 ;;
      *) PANE_REST+=("$1"); shift ;;
    esac
  done
  # PANE_TITLE is only set when --title was explicitly passed; we no longer default
  # to the first positional so that a no-title call forwards --prompt only (no
  # --title), preventing the question from rendering twice (header AND prompt).
}

# confirm/line/choose: the modal renders the ▓▓▓ header (PANE_TITLE); the
# content (PANE_REST) is the widget/pick prompt. --title is only forwarded when
# non-empty; an omitted --title means no header chrome, only the prompt.
mux::confirm() {
  local -a reply PANE_REST; local PANE_TITLE
  _mux::split_pane_opts "$@"
  local -a _topt=(); [[ -n "$PANE_TITLE" ]] && _topt=(--title "$PANE_TITLE")
  if ! _mux::widgets_float; then input::confirm "${_topt[@]}" "${PANE_REST[@]}"; return; fi
  local rc=0 ans
  ans=$(_mux::float --type confirm --borderless true --pane-width 54 \
        "${reply[@]}" -- "${_topt[@]}" "${PANE_REST[@]}") || rc=$?
  # Fail CLOSED: ANY non-zero rc means "not confirmed" — including _mux::float
  # returning 1 when it cannot even render (mkfifo failure). A confirm that
  # answers "yes" when it never asked is the wrong default for its destructive
  # callers. Preserve the explicit user-cancel(130) path.
  ((rc == 0)) || { print -rn -- "no"; return $(( rc == 130 ? 130 : 1 )); }
  [[ "$ans" == yes ]] || { print -rn -- "no"; return 1; }
  print -rn -- "yes"; return 0
}

# mux::line [--title T] [--value V] [--placeholder P] PROMPT — one line of
# text, pre-filled with V. Prints the value; 130 on cancel or an empty answer
# (input::line's contract). Same float/inline shape as mux::confirm.
mux::line() {
  local -a reply PANE_REST; local PANE_TITLE
  _mux::split_pane_opts "$@"
  local -a _topt=(); [[ -n "$PANE_TITLE" ]] && _topt=(--title "$PANE_TITLE")
  if ! _mux::widgets_float; then input::line "${_topt[@]}" "${PANE_REST[@]}"; return; fi
  _mux::float --type line --borderless true --pane-width 54 \
    "${reply[@]}" -- "${_topt[@]}" "${PANE_REST[@]}"
}

mux::choose() {
  # Pre-parse --multi and --other before _mux::split_pane_opts so they don't
  # corrupt PANE_TITLE (split_pane_opts puts unknown args into PANE_REST).
  local _multi=0 _other="" _skip=0
  local -a _pre_args=()
  local -a _args=("$@")
  local _j
  for (( _j = 1; _j <= ${#_args}; _j++ )); do
    local _a="${_args[$_j]}"
    case "$_a" in
      --multi) _multi=1 ;;
      --other) (( _j++ )); _other="${_args[$_j]:-}" ;;
      *) _pre_args+=("$_a") ;;
    esac
  done

  local -a reply PANE_REST; local PANE_TITLE
  _mux::split_pane_opts "${_pre_args[@]}"
  local -a _topt=(); [[ -n "$PANE_TITLE" ]] && _topt=(--title "$PANE_TITLE")

  local -a _extra=()
  (( _multi ))      && _extra+=(--multi)
  [[ -n "$_other" ]] && _extra+=(--other "$_other")

  if ! _mux::widgets_float; then
    input::choose "${_topt[@]}" "${_extra[@]}" "${PANE_REST[@]}"
    return
  fi

  _mux::float --type choose --borderless true "${_topt[@]}" \
    --pane-width 56 \
    "${reply[@]}" -- "${_topt[@]}" "${_extra[@]}" "${PANE_REST[@]}"
}

# form: the widget owns its chrome, so the title goes to the widget (not the
# modal) via --title. ai-playbook input / input::form treat an explicit
# --title as authoritative over a positional. Every other argument reaches
# input::form as given — `--json` included (a JSON-array spec, troupe's form
# command, the one that can pre-fill a line field), on the measure path too.
mux::form() {
  local -a reply PANE_REST; local PANE_TITLE
  _mux::split_pane_opts "$@"
  local -a _topt=(); [[ -n "$PANE_TITLE" ]] && _topt=(--title "$PANE_TITLE")
  if ! _mux::widgets_float; then input::form "${_topt[@]}" "${PANE_REST[@]}"; return; fi
  _mux::float --type form --borderless true --pane-width 64 \
    "${reply[@]}" -- "${_topt[@]}" "${PANE_REST[@]}"
}

# --- zj::* permanent aliases (spec §2) -------------------------------------
# zj::available meant "inside zellij"; with that backend gone it is always false.
zj::available() { return 1; }
zj::pick() { mux::pick "$@"; }
zj::confirm() { mux::confirm "$@"; }
zj::choose() { mux::choose "$@"; }
zj::form() { mux::form "$@"; }
