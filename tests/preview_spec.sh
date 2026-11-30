# Tests for the unified preview script (spec:
# docs/superpowers/specs/2026-07-18-unified-preview-design.md).
#
# The script normally ends by running main "$@"; PREVIEW_NO_RUN=1 is the
# test-only escape hatch (same convention as PICK_CLIPBOARD_NO_RUN in
# executable_pick-clipboard) that lets a test source the functions and call
# them directly. XDG_CACHE_HOME is sandboxed so raster-cache tests never
# touch the real ~/.cache/preview.
Describe 'preview: geometry + CLI'
  SCRIPT="$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview"

  setup() {
    export XDG_CACHE_HOME="$SHELLSPEC_TMPBASE/cache"
  }
  BeforeEach 'setup'

  It 'uses FZF vars, minus the scrollbar column'
    When run zsh -f -c "FZF_PREVIEW_COLUMNS=100 FZF_PREVIEW_LINES=50 PREVIEW_NO_RUN=1 PREVIEW_LIB='$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib'; source '$SCRIPT'; geometry; print \$w \$h"
    The output should equal "99 50"
  End

  It 'falls back to piper w/h env, no scrollbar adjustment'
    When run zsh -f -c "w=90 h=30 PREVIEW_NO_RUN=1 PREVIEW_LIB='$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib'; source '$SCRIPT'; geometry; print \$w \$h"
    The output should equal "90 30"
  End

  It 'prefers explicit -W/-H flags over FZF vars'
    When run zsh -f -c "FZF_PREVIEW_COLUMNS=100 FZF_PREVIEW_LINES=50 PREVIEW_NO_RUN=1 PREVIEW_LIB='$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib'; source '$SCRIPT'; OPT_W=70 OPT_H=20; geometry; print \$w \$h"
    The output should equal "70 20"
  End

  It 'defaults to 80x40'
    When run zsh -f -c "PREVIEW_NO_RUN=1 PREVIEW_LIB='$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib'; source '$SCRIPT'; geometry; print \$w \$h"
    The output should equal "80 40"
  End

  It 'parses -W/-H flags before the target path'
    # A directory listing (eza) proves main ran with the flag-parsed path.
    When run zsh -f "$SCRIPT" -W 60 -H 20 "$SHELLSPEC_PROJECT_ROOT/tests"
    The status should be success
    The output should include "preview_spec.sh"
  End

  It 'no longer hardcodes the Catppuccin Mocha bat theme'
    When run grep -c 'Catppuccin Mocha' "$SCRIPT"
    The status should be failure
    The output should equal "0"
  End

  It 'does not loop on a trailing valueless flag'
    When run zsh -f "$SCRIPT" -W
    The status should be success
    # The banner is figlet art, so no literal text to match — the flag
    # consuming cleanly and the banner rendering at all is the assertion.
    The output should not equal ""
  End
End

Describe 'preview: raster cache'
  SCRIPT="$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview"

  setup() {
    export XDG_CACHE_HOME="$SHELLSPEC_TMPBASE/rcache"
    rm -rf "$XDG_CACHE_HOME"
    SRC="$SHELLSPEC_TMPBASE/rcache-src.txt"
    print hello >"$SRC"
  }
  BeforeEach 'setup'

  It 'produces a stable key for same src+tag+skip'
    When run zsh -f -c "PREVIEW_NO_RUN=1 PREVIEW_LIB='$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib'; source '$SCRIPT'
      a=\$(raster::cache_path '$SRC' video 5)
      b=\$(raster::cache_path '$SRC' video 5)
      [[ \$a == \$b && \$a == *.png ]] && print same"
    The output should equal "same"
  End

  It 'varies the key with tag and skip'
    When run zsh -f -c "PREVIEW_NO_RUN=1 PREVIEW_LIB='$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib'; source '$SCRIPT'
      a=\$(raster::cache_path '$SRC' video 0)
      b=\$(raster::cache_path '$SRC' video 5)
      c=\$(raster::cache_path '$SRC' pdf 0)
      [[ \$a != \$b && \$a != \$c && \$b != \$c ]] && print distinct"
    The output should equal "distinct"
  End

  It 'renders once, then serves the cache'
    When run zsh -f -c "PREVIEW_NO_RUN=1 PREVIEW_LIB='$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib'; source '$SCRIPT'
      count=0
      fake-render() { count=\$((count+1)); print -n x >\"\$RASTER_OUT\"; }
      cache=\$(raster::cache_path '$SRC' t)
      raster::cached \"\$cache\" fake-render
      raster::cached \"\$cache\" fake-render
      print \$count; [[ -s \$cache ]] && print cached"
    The line 1 of output should equal "1"
    The line 2 of output should equal "cached"
  End

  It 'leaves no cache file when the render fails'
    When run zsh -f -c "PREVIEW_NO_RUN=1 PREVIEW_LIB='$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib'; source '$SCRIPT'
      bad-render() { return 1; }
      cache=\$(raster::cache_path '$SRC' t)
      raster::cached \"\$cache\" bad-render && print unexpected
      [[ ! -e \$cache ]] && print clean"
    The output should equal "clean"
  End
End

# LOW-6: two silent-failure holes in the raster library's contracts.
#   * raster::cache_path builds its key from `… | shasum | cut`. When shasum is
#     absent (headless Linux) the key is empty and EVERY source collapses to
#     $RASTER_CACHE_DIR/.png — one cache entry serving stale renders for
#     unrelated docs. It must fail instead.
#   * raster::by_mime / raster::for_file end with an unconditional `return 0`,
#     so an unrasterizable type (plain text) reports success with empty output,
#     contradicting the header's rc-1 contract.
Describe 'preview: raster failure contracts (LOW-6)'
  SCRIPT="$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview"
  LIB="$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib"

  setup() {
    export XDG_CACHE_HOME="$SHELLSPEC_TMPBASE/lcache"
    rm -rf "$XDG_CACHE_HOME"
    SRC="$SHELLSPEC_TMPBASE/low6-src.txt"
    print hello >"$SRC"
    # A plain-text file: nothing in the library can rasterise it.
    TXT="$SHELLSPEC_TMPBASE/low6-plain.txt"
    print "plain body" >"$TXT"
    # A stub PATH whose shasum fails, mimicking a box without shasum.
    STUB="$SHELLSPEC_TMPBASE/low6-bin"
    mkdir -p "$STUB"
    printf '#!/bin/sh\nexit 127\n' >"$STUB/shasum"
    chmod +x "$STUB/shasum"
  }
  BeforeEach 'setup'

  It 'raster::cache_path fails rather than collapsing to one key when shasum is unavailable'
    When run zsh -f -c "PATH='$STUB':\$PATH PREVIEW_NO_RUN=1 PREVIEW_LIB='$LIB'
      source '$SCRIPT'
      if raster::cache_path '$SRC' t >/dev/null; then print bad; else print rc\$?; fi"
    The output should equal "rc1"
  End

  It 'raster::by_mime returns rc 1 for an unrasterizable mime'
    When run zsh -f -c "PREVIEW_NO_RUN=1 PREVIEW_LIB='$LIB'
      source '$SCRIPT'
      if raster::by_mime '$TXT' text/plain >/dev/null; then print bad; else print rc\$?; fi"
    The output should equal "rc1"
  End

  It 'raster::for_file returns rc 1 for an unrasterizable file'
    When run zsh -f -c "PREVIEW_NO_RUN=1 PREVIEW_LIB='$LIB'
      source '$SCRIPT'
      if raster::for_file '$TXT' >/dev/null; then print bad; else print rc\$?; fi"
    The output should equal "rc1"
  End
End

Describe 'preview: fonts'
  Skip if 'complete-only: rasterizes a real system font into a glyph sheet (~1.1 s each)' spec_complete_only
  SCRIPT="$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview"

  setup() {
    export XDG_CACHE_HOME="$SHELLSPEC_TMPBASE/fcache"
    rm -rf "$XDG_CACHE_HOME"
    FONT=$(zsh -f -c 'print -l /System/Library/Fonts/Supplemental/*.ttf(N) ~/Library/Fonts/*.ttf(N) 2>/dev/null | head -1')
  }
  BeforeEach 'setup'

  It 'renders a glyph sheet instead of a hex dump'
    [ -n "$FONT" ] || skip "no .ttf font found on this machine"
    When run zsh -f "$SCRIPT" -W 80 -H 24 "$FONT"
    The status should be success
    The output should not equal ""
    The output should not include "┌────────┬"
  End

  It 'caches the rendered sheet'
    [ -n "$FONT" ] || skip "no .ttf font found on this machine"
    When run zsh -f -c "zsh -f '$SCRIPT' -W 80 -H 24 '$FONT' >/dev/null; files=(\$XDG_CACHE_HOME/preview/*.png(N)); print \${#files}"
    The output should equal "1"
  End
End

Describe 'preview: video'
  Skip if 'complete-only: real ffmpeg frame extraction and mediainfo (150-230 ms)' spec_complete_only
  SCRIPT="$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview"

  setup() {
    export XDG_CACHE_HOME="$SHELLSPEC_TMPBASE/vcache"
    rm -rf "$XDG_CACHE_HOME"
    # The XDG sandbox hides bat's compiled-theme cache, making the
    # chezmoi-system theme "unknown" (stderr warning → shellspec WARNED).
    # Point bat at the real cache read-only; renders stay sandboxed.
    export BAT_CACHE_PATH="$HOME/.cache/bat"
    VID="$SHELLSPEC_TMPBASE/clip.mp4"
    [ -f "$VID" ] || ffmpeg -v error -f lavfi -i testsrc=duration=1:size=128x96:rate=10 \
      -pix_fmt yuv420p "$VID"
  }
  BeforeEach 'setup'

  It 'shows a frame thumbnail plus mediainfo metadata'
    When run zsh -f "$SCRIPT" -W 80 -H 24 "$VID"
    The status should be success
    The output should include "Video"
  End

  It 'caches the extracted frame, distinct per seek position'
    When run zsh -f -c "zsh -f '$SCRIPT' -W 80 -H 24 '$VID' >/dev/null
      zsh -f '$SCRIPT' -W 80 -H 24 --skip 4 '$VID' >/dev/null
      files=(\$XDG_CACHE_HOME/preview/*.png(N)); print \${#files}"
    The output should equal "2"
  End
End

Describe 'preview: audio'
  SCRIPT="$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview"

  setup() {
    export XDG_CACHE_HOME="$SHELLSPEC_TMPBASE/acache"
    rm -rf "$XDG_CACHE_HOME"
    export BAT_CACHE_PATH="$HOME/.cache/bat"
  }
  # The two clips are the same for every example: built once, before the
  # group (magick and two ffmpeg runs), not inside the first example.
  fixtures() {
    ART="$SHELLSPEC_TMPBASE/art.mp3"
    NOART="$SHELLSPEC_TMPBASE/noart.mp3"
    magick -size 64x64 xc:navy "$SHELLSPEC_TMPBASE/cover.png"
    ffmpeg -v error -f lavfi -i sine=frequency=440:duration=1 \
      -i "$SHELLSPEC_TMPBASE/cover.png" -map 0:a -map 1:v \
      -c:a libmp3lame -c:v png -disposition:v:0 attached_pic \
      -id3v2_version 3 "$ART"
    ffmpeg -v error -f lavfi -i sine=frequency=440:duration=1 \
      -c:a libmp3lame "$NOART"
  }
  BeforeAll 'fixtures'
  BeforeEach 'setup'

  It 'extracts embedded cover art into the cache'
    Skip if 'complete-only: real ffmpeg cover-art extraction (~100 ms)' spec_complete_only
    When run zsh -f -c "zsh -f '$SCRIPT' -W 80 -H 24 '$ART' >/dev/null
      files=(\$XDG_CACHE_HOME/preview/*.png(N)); print \${#files}"
    The output should equal "1"
  End

  It 'still shows metadata when there is no art'
    When run zsh -f "$SCRIPT" -W 80 -H 24 "$NOART"
    The status should be success
    The output should include "Audio"
  End

  It 'caches nothing for artless audio'
    When run zsh -f -c "zsh -f '$SCRIPT' -W 80 -H 24 '$NOART' >/dev/null
      files=(\$XDG_CACHE_HOME/preview/*.png(N)); print \${#files}"
    The output should equal "0"
  End
End

Describe 'preview: pdf paging'
  Skip if 'complete-only: real PDF page rasterization, three renders (~450 ms)' spec_complete_only
  SCRIPT="$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview"

  setup() {
    export XDG_CACHE_HOME="$SHELLSPEC_TMPBASE/pcache"
    rm -rf "$XDG_CACHE_HOME"
    PDF="$SHELLSPEC_TMPBASE/two.pdf"
    [ -f "$PDF" ] || magick -size 100x100 xc:red xc:blue "$PDF"
  }
  BeforeEach 'setup'

  It 'caches pages; --skip past the end clamps to the last page'
    When run zsh -f -c "zsh -f '$SCRIPT' -W 40 -H 12 '$PDF' >/dev/null
      zsh -f '$SCRIPT' -W 40 -H 12 --skip 1 '$PDF' >/dev/null
      zsh -f '$SCRIPT' -W 40 -H 12 --skip 99 '$PDF' >/dev/null
      files=(\$XDG_CACHE_HOME/preview/*.png(N)); print \${#files}"
    The output should equal "2"
  End
End

Describe 'preview: adobe'
  Skip if 'complete-only: real magick PSD render (~95 ms)' spec_complete_only
  SCRIPT="$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview"

  setup() {
    export XDG_CACHE_HOME="$SHELLSPEC_TMPBASE/adcache"
    rm -rf "$XDG_CACHE_HOME"
    export BAT_CACHE_PATH="$HOME/.cache/bat"
    PSD="$SHELLSPEC_TMPBASE/pic.psd"
    [ -f "$PSD" ] || magick -size 32x32 xc:tomato "$PSD"
  }
  BeforeEach 'setup'

  It 'renders PSD visually (cached), not as a hex dump'
    When run zsh -f -c "zsh -f '$SCRIPT' -W 80 -H 24 '$PSD' >/dev/null
      files=(\$XDG_CACHE_HOME/preview/*.png(N)); print \${#files}"
    The output should equal "1"
  End
End

Describe 'preview: archives'
  SCRIPT="$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview"

  setup() {
    export XDG_CACHE_HOME="$SHELLSPEC_TMPBASE/arcache"
    D="$SHELLSPEC_TMPBASE/ar"
  }
  # Built once, before the group: an ouch and a gzip run.
  fixtures() {
    D="$SHELLSPEC_TMPBASE/ar"; mkdir -p "$D"
    print "zstd archive member" >"$D/f.txt"
    (cd "$D" && ouch compress -q -y f.txt a.tar.zst)
    gzip -kf "$D/f.txt"
  }
  BeforeAll 'fixtures'
  BeforeEach 'setup'

  It 'lists tar.zst contents instead of hex-dumping'
    Skip if 'complete-only: the whole preview over a real ouch listing (~100 ms)' spec_complete_only
    When run zsh -f "$SCRIPT" -W 80 -H 24 "$D/a.tar.zst"
    The status should be success
    The output should include "f.txt"
    The output should not include "┌────────┬"
  End

  It 'lists gzip contents'
    When run zsh -f "$SCRIPT" -W 80 -H 24 "$D/f.txt.gz"
    The status should be success
    The output should include "f.txt"
  End
End

Describe 'preview: --pixels machine interface'
  SCRIPT="$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview"

  setup() {
    export XDG_CACHE_HOME="$SHELLSPEC_TMPBASE/xcache"
    rm -rf "$XDG_CACHE_HOME"
    export BAT_CACHE_PATH="$HOME/.cache/bat"
  }
  # Built once, before the group: a magick and an ffmpeg run.
  fixtures() {
    PNG="$SHELLSPEC_TMPBASE/dot.png"
    magick -size 8x8 xc:lime "$PNG"
    VID2="$SHELLSPEC_TMPBASE/clip2.mp4"
    ffmpeg -v error -f lavfi -i testsrc=duration=1:size=128x96:rate=10 \
      -pix_fmt yuv420p "$VID2"
    TXT="$SHELLSPEC_TMPBASE/plain.txt"
    print "plain text body" >"$TXT"
  }
  BeforeAll 'fixtures'
  BeforeEach 'setup'

  It 'returns the source path as raster for displayable images'
    When run zsh -f "$SCRIPT" --pixels "$PNG"
    The status should be success
    The line 1 of output should equal "$PNG"
    The output should include "Image"
  End

  It 'returns a cached frame as raster for video'
    Skip if 'complete-only: real ffmpeg frame extraction (~90 ms)' spec_complete_only
    When run zsh -f -c "line=\$(zsh -f '$SCRIPT' --pixels '$VID2' | head -1)
      [[ \$line == \$XDG_CACHE_HOME/preview/*.png && -s \$line ]] && print ok"
    The output should equal "ok"
  End

  It 'returns an empty raster line plus text for text files'
    When run zsh -f "$SCRIPT" --pixels "$TXT"
    The status should be success
    The line 1 of output should equal ""
    The output should include "plain text body"
  End

  It 'exits 2 when --pixels has no path'
    When run zsh -f "$SCRIPT" --pixels
    The status should equal 2
    The stderr should include "Usage"
  End
End

Describe 'preview: raw-path handling'
  SCRIPT="$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview"

  setup() {
    export XDG_CACHE_HOME="$SHELLSPEC_TMPBASE/qcache"
    export BAT_CACHE_PATH="$HOME/.cache/bat"
    RAW="$SHELLSPEC_TMPBASE/back\\slash.txt"
    print "raw path body" >"$RAW"
  }
  BeforeEach 'setup'

  It 'prefers an existing raw path over fzf unquoting (yazi hands raw paths)'
    When run zsh -f "$SCRIPT" -W 60 -H 20 "$RAW"
    The status should be success
    The output should include "raw path body"
  End
End

Describe 'preview: svg + font sample (Mode B fixes)'
  SCRIPT="$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview"

  setup() {
    export XDG_CACHE_HOME="$SHELLSPEC_TMPBASE/mcache"
    rm -rf "$XDG_CACHE_HOME"
    export BAT_CACHE_PATH="$HOME/.cache/bat"
    SVG="$SHELLSPEC_TMPBASE/box.svg"
    [ -f "$SVG" ] || printf '%s' '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="40"><rect width="40" height="40" fill="teal"/></svg>' >"$SVG"
    FONT=$(zsh -f -c 'print -l /System/Library/Fonts/Supplemental/*.ttf(N) ~/Library/Fonts/*.ttf(N) 2>/dev/null | head -1')
  }
  BeforeEach 'setup'

  It 'converts svg to a cached raster for --pixels (rsvg-convert path)'
    Skip if 'complete-only: real rsvg-convert render (~95 ms)' spec_complete_only
    command -v rsvg-convert >/dev/null || skip "rsvg-convert not installed"
    When run zsh -f -c "line=\$(zsh -f '$SCRIPT' --pixels '$SVG' | head -1)
      [[ \$line == \$XDG_CACHE_HOME/preview/*.png && -s \$line ]] && print ok"
    The output should equal "ok"
  End

  It 'builds the font sample from the font cmap'
    [ -n "$FONT" ] || skip "no .ttf font found on this machine"
    command -v fc-query >/dev/null || skip "fc-query not installed"
    When run zsh -f -c "PREVIEW_NO_RUN=1 PREVIEW_LIB='$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib'; source '$SCRIPT'
      s=\$(font-sample-text '$FONT') && [[ -n \$s ]] && print sampled"
    The output should equal "sampled"
  End
End

Describe 'preview: office + iwork'
  SCRIPT="$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview"

  setup() {
    export XDG_CACHE_HOME="$SHELLSPEC_TMPBASE/ocache"
    rm -rf "$XDG_CACHE_HOME"
    export BAT_CACHE_PATH="$HOME/.cache/bat"
    DOCX="$SHELLSPEC_TMPBASE/qa.docx"
    # Built by the one example that reads it (pandoc: ~300 ms), so the fast
    # suite, which skips that example, never builds it.
    NUMBERS="$SHELLSPEC_TMPBASE/qa.numbers"
  }
  # Built once, before the group: a magick and a zip run.
  fixtures() {
    magick -size 120x90 xc:orchid "$SHELLSPEC_TMPBASE/preview.jpg"
    (cd "$SHELLSPEC_TMPBASE" && zip -q qa.numbers preview.jpg)
  }
  BeforeAll 'fixtures'
  BeforeEach 'setup'

  # A Context of its own: the docx costs a pandoc run to build and a Quick
  # Look render to read, and a Skip inside an It would still build it.
  Context 'docx:'
    Skip if 'complete-only: pandoc builds a docx and Quick Look renders it (~450 ms)' spec_complete_only
    docx() { ! command -v pandoc >/dev/null || printf '# Office QA\n\nhello\n' | pandoc -f markdown -o "$SHELLSPEC_TMPBASE/qa.docx"; }
    BeforeAll 'docx'
  It 'renders a docx first page via Quick Look into the cache'
    # Only through ql-thumb: the qlmanage fallback leaves an icon bouncing in
    # the Dock on every run, so a test never reaches it. The stand-in checks
    # of both paths are in raster_office_spec.sh.
    [ -x "${RASTER_QL_THUMB_BIN:-$HOME/.local/libexec/ql-thumb}" ] || skip "ql-thumb not built (chezmoi apply builds it on macOS)"
    command -v pandoc >/dev/null || skip "pandoc not installed"
    When run zsh -f -c "line=\$(zsh -f '$SCRIPT' --pixels '$DOCX' | head -1)
      [[ \$line == \$XDG_CACHE_HOME/preview/*.png && -s \$line ]] && print ok"
    The output should equal "ok"
  End
  End

  It 'extracts the embedded iWork preview.jpg as the raster'
    When run zsh -f -c "line=\$(zsh -f '$SCRIPT' --pixels '$NUMBERS' | head -1)
      [[ \$line == \$XDG_CACHE_HOME/preview/*.png && -s \$line ]] && print ok"
    The output should equal "ok"
  End
End

# The standalone image viewer centres its picture; the fzf/yazi preview panes
# must NOT (the image sits above the metadata there). The knob is an env var,
# so the contract is "chafa gets --align only when it is set".
Describe 'preview: image alignment knob'
  setup() {
    T=$(mktemp -d); mkdir -p "$T/bin"
    printf '#!/bin/sh\necho "chafa $*" >> %s/chafa.calls\n' "$T" > "$T/bin/chafa"
    chmod +x "$T/bin/chafa"
    printf 'x' > "$T/img.png"
  }
  cleanup() { rm -rf "$T"; }
  BeforeEach 'setup'
  AfterEach 'cleanup'

  It 'passes --align through when PREVIEW_IMAGE_ALIGN is set'
    run_it() {
      PATH="$T/bin:$PATH" PREVIEW_IMAGE_ALIGN="center,center" \
        zsh -f -c 'w=100 h=25; source "$1"; preview-raster "$2"' _ \
        "$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview" "$T/img.png" 2>/dev/null || true
      cat "$T/chafa.calls" 2>/dev/null
    }
    When call run_it
    The output should include "--align center,center"
  End

  It 'omits --align when the knob is unset (the fzf preview pane)'
    run_it() {
      PATH="$T/bin:$PATH" \
        zsh -f -c 'unset PREVIEW_IMAGE_ALIGN; w=100 h=25; source "$1"; preview-raster "$2"' _ \
        "$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview" "$T/img.png" 2>/dev/null || true
      cat "$T/chafa.calls" 2>/dev/null
    }
    When call run_it
    The output should not include "--align"
  End
End

# The ~1 MB ceiling on one sixel image is tmux's input buffer, and only
# tmux's: elsewhere (Rex, a bare terminal) shrinking to fit it only makes the
# picture small. term-quick-view has the same rule.
Describe 'preview: sixel byte cap'
  setup() {
    T=$(mktemp -d); mkdir -p "$T/bin"
    # chafa: log the call, emit 1.2 MB. tmux: no answer for the buffer size.
    printf '#!/bin/sh\necho "chafa $*" >> %s/chafa.calls\nhead -c 1200000 /dev/zero\n' "$T" > "$T/bin/chafa"
    printf '#!/bin/sh\nexit 0\n' > "$T/bin/tmux"
    chmod +x "$T/bin/chafa" "$T/bin/tmux"
    printf 'x' > "$T/img.png"
  }
  cleanup() { rm -rf "$T"; }
  BeforeEach 'setup'
  AfterEach 'cleanup'

  renders() {
    env -u PREVIEW_IMAGE_MAX_BYTES "$@" PATH="$T/bin:$PATH" \
      zsh -f -c 'w=100 h=25; source "$1"; preview-raster "$2"' _ \
      "$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview" "$T/img.png" >/dev/null 2>&1 || true
    grep -c -- ' -s ' "$T/chafa.calls"
    tail -n 1 "$T/chafa.calls" | grep -o -- '-s [0-9x]*'
  }

  It 'renders an oversized image once, at full size, outside tmux'
    When call renders -u TMUX
    The line 1 of output should equal "1"
    The line 2 of output should equal "-s 100x25"
  End

  It 'still walks the shrink ladder inside tmux'
    Skip if 'complete-only: five rounds of a 1.2 MB chafa stand-in (~170 ms)' spec_complete_only
    When call renders TMUX=/tmp/s,1,0
    The line 1 of output should equal "5"
    The line 2 of output should equal "-s 25x6"
  End

  It 'honours an explicit ceiling anywhere'
    Skip if 'complete-only: five rounds of a 1.2 MB chafa stand-in (~115 ms)' spec_complete_only
    When call renders -u TMUX PREVIEW_IMAGE_MAX_BYTES=1000
    The line 1 of output should equal "5"
  End
End

# MED-16: fzf terminates the preview process on every selection change. The
# raster path renders through a temp file (pvraster.XXXXXX); without
# signal-scoped cleanup each kill strands one temp — raster::prune only reaps
# *.png under the cache dir, never these. The temp must be removed even when
# the process is killed mid-render.
Describe 'preview: raster temp cleanup on kill (MED-16)'
  SCRIPT="$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview"

  setup() {
    T=$(mktemp -d); mkdir -p "$T/bin" "$T/tmp"
    # chafa stub: emits a small raster to stdout (redirected to the temp by
    # preview-raster), says so on a FIFO, then blocks (a read on a FIFO that
    # nobody writes) so the test can kill it mid-render.
    mkfifo "$T/rendering" "$T/never"
    printf '#!/bin/sh\necho raster-bytes\necho rendering > "%s/rendering"\nread -r _ < "%s/never"\n' "$T" "$T" > "$T/bin/chafa"
    chmod +x "$T/bin/chafa"
    printf 'x' > "$T/img.png"
  }
  cleanup() { pkill -f "$T/bin/chafa" 2>/dev/null; rm -rf "$T"; }
  BeforeEach 'setup'
  AfterEach 'cleanup'

  It 'removes the temp file when the preview is killed mid-render'
    Skip if 'complete-only: a preview killed mid-render and joined (~115 ms)' spec_complete_only
    run_it() {
      TMPDIR="$T/tmp" PATH="$T/bin:$PATH" \
        zsh -f -c 'w=100 h=25; source "$1"; preview-raster "$2"' _ \
        "$SCRIPT" "$T/img.png" >/dev/null 2>&1 &
      local pid=$!
      local -a f
      # Rendezvous with the stub: it is running, so the temp it writes to
      # exists (asserted, or "clean" below would prove nothing).
      read -r _ <"$T/rendering"
      f=("$T"/tmp/pvraster.*(N))
      (( ${#f} )) || { echo "no temp file while rendering"; return 1; }
      # Kill the preview (pending TERM), then the blocked stub so the shell's
      # wait returns and it acts on the signal — mirrors fzf tearing the pane.
      kill -TERM "$pid" 2>/dev/null
      pkill -f "$T/bin/chafa" 2>/dev/null
      wait "$pid" 2>/dev/null
      f=("$T"/tmp/pvraster.*(N))
      (( ${#f} )) && echo leaked || echo clean
    }
    When call run_it
    The output should equal "clean"
  End
End

# fzf preview {} hands over RAW relative names (fd emits no ./ prefix), so a
# file literally named `-s` or `--color=always` arrives as $1 and used to be
# parsed as an option — by preview's own CLI loop (`help` matched the help
# arm) or by the downstream tool (bat swallowed `-s` and read empty stdin).
# The entry points normalize relative targets to ./<name> so no downstream
# tool ever sees a leading dash, and the help arm only matches real flags.
Describe 'preview: option-shaped filenames'
  SCRIPT="$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview"
  LIB="$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib"

  setup() {
    export XDG_CACHE_HOME="$SHELLSPEC_TMPBASE/cache"
    # Same reason as the sibling groups: the sandbox hides bat's compiled
    # cache, and bat 0.27 then BUILDS one in the empty dir on its first call
    # (~0.26 s, blowing the 0.25 s example budget) — so read the real one.
    export BAT_CACHE_PATH="$HOME/.cache/bat"
    ADV_TMP=$(mktemp -d)
    printf 'REAL DASH CONTENT\n'  > "$ADV_TMP/-s"
    printf 'REAL HELP CONTENT\n'  > "$ADV_TMP/help"
  }
  cleanup() { rm -rf "$ADV_TMP"; unset ADV_TMP; }
  BeforeEach 'setup'
  AfterEach 'cleanup'

  It 'previews a relative file named -s as content, not as a tool flag'
    When run zsh -f -c 'cd "$1" && PREVIEW_LIB="$2" zsh -f "$3" -W 60 -H 20 "-s"' _ "$ADV_TMP" "$LIB" "$SCRIPT"
    The status should be success
    The output should include 'REAL DASH CONTENT'
  End

  It 'previews a file named help instead of printing the usage text'
    When run zsh -f -c 'cd "$1" && PREVIEW_LIB="$2" zsh -f "$3" -W 60 -H 20 help' _ "$ADV_TMP" "$LIB" "$SCRIPT"
    The status should be success
    The output should include 'REAL HELP CONTENT'
    The output should not include 'Usage: preview'
  End
End

# Outside tmux a Kitty image is placed on the terminal itself, and fzf does
# not take it down: `preview` flags a picture it drew in an fzf pane and the
# next preview removes the terminal's images before drawing anything.
Describe 'preview: Kitty images in an fzf pane'
  SCRIPT="$SHELLSPEC_PROJECT_ROOT/home/dot_local/bin/executable_preview"

  setup() {
    KP_TMP=$(mktemp -d)
    export XDG_CACHE_HOME="$SHELLSPEC_TMPBASE/cache"
  }
  cleanup() { rm -rf "$KP_TMP"; }
  BeforeEach 'setup'
  AfterEach 'cleanup'

  # kp <env assignments…> -- <zsh code run with the script's functions>
  kp() {
    local -a envs=()
    while [[ "$1" != -- ]]; do envs+=("$1"); shift; done
    shift
    env -u TMUX -u FZF_PREVIEW_LINES -u ITERM_SESSION_ID -u LC_TERMINAL TERM_PROGRAM=rex \
      TMPDIR="$KP_TMP" PREVIEW_TTY="$KP_TMP/tty" PREVIEW_TTY_NAME=ttys042 PREVIEW_NO_RUN=1 \
      PREVIEW_LIB="$SHELLSPEC_PROJECT_ROOT/home/dot_local/lib" \
      PREVIEW_WIPE_IMAGES="$SHELLSPEC_PROJECT_ROOT/home/dot_local/libexec/executable_preview-wipe-images" "${envs[@]}" \
      zsh -f -c "source '$SCRIPT'; $1"
  }
  sent() {
    [[ -s "$KP_TMP/tty" ]] || { print none; return; }
    print -r -- "${${(j: :)${=$(od -An -c "$KP_TMP/tty")}}}"
  }

  It 'flags a picture drawn in an fzf pane of a Kitty terminal'
    flagged() { kp FZF_PREVIEW_LINES=20 -- 'kitty_mark'; ls "$KP_TMP"; }
    When call flagged
    The output should equal "preview-kitty.ttys042"
  End

  It 'deletes the terminal'"'"'s images before the next preview, once'
    wiped() {
      kp FZF_PREVIEW_LINES=20 -- 'kitty_mark; kitty_wipe; kitty_wipe'
      sent
      ls "$KP_TMP" | grep -c 'preview-kitty' || true
    }
    When call wiped
    The line 1 of output should equal '033 _ G a = d , d = A 033 \'
    The line 2 of output should equal "0"
  End

  It 'deletes nothing in a terminal where no picture was previewed'
    untouched() { kp FZF_PREVIEW_LINES=20 -- 'kitty_wipe'; sent; }
    When call untouched
    The output should equal "none"
  End

  It 'stays out of it inside tmux, where the picture is cells'
    in_tmux() { kp FZF_PREVIEW_LINES=20 TMUX=/tmp/s,1,0 PATH="$KP_TMP:$PATH" -- 'kitty_mark; kitty_wipe'; sent; ls "$KP_TMP" | grep -c 'preview-kitty' || true; }
    When call in_tmux
    The output should equal "none
0"
  End

  # The picture is one line to fzf however many rows it covers; the details
  # that follow must start below it, not underneath it.
  It 'moves down past the rows the picture covers before anything else is printed'
    below() {
      printf '%s\n' '#!/bin/sh' "printf '\\033_Ga=T,f=32,c=40,r=6,m=0;AAAA\\033\\\\\\n'" >"$KP_TMP/chafa"
      chmod +x "$KP_TMP/chafa"
      : >"$KP_TMP/pic.png"
      kp FZF_PREVIEW_LINES=20 FZF_PREVIEW_COLUMNS=50 PATH="$KP_TMP:$PATH" -- "preview-raster '$KP_TMP/pic.png'; print after" | tr -cd '\n' | wc -c | tr -d ' '
    }
    When call below
    # the image's own line, five more to clear its six rows, and "after"
    The output should equal "7"
  End

  It 'stays out of it outside fzf (yazi, the viewer)'
    no_fzf() { kp -- 'kitty_mark; kitty_wipe'; sent; ls "$KP_TMP" | grep -c 'preview-kitty' || true; }
    When call no_fzf
    The output should equal "none
0"
  End
End
