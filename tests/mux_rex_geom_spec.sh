# The Rex layer geometry model (mux/rex.zsh): the smallest size holding N
# cells is N*r + c per window and axis; two recorded points give r and c.
Describe 'mux/rex.zsh — layer geometry model'
  Include home/dot_local/lib/mux-bootstrap.zsh

  setup() { MUX_REX_GEOM_FILE="$(mktemp -d)/rex-geom"; export MUX_REX_GEOM_FILE; }
  BeforeEach 'setup'

  It 'has no size for a window with fewer than two different points'
    run() {
      _mux_rx_geom_size 115x29 r 11 || print none
      _mux_rx_geom_add 115x29 r 10 0.36452
      _mux_rx_geom_add 115x29 r 10 0.36450
      _mux_rx_geom_size 115x29 r 11 || print still-none
    }
    When call run
    The output should equal "none
still-none"
  End

  It 'computes N*r + c plus the extra share of a cell from the two furthest points'
    run() {
      _mux_rx_geom_add 115x29 r 10 0.36452
      _mux_rx_geom_add 115x29 r 11 0.39000
      _mux_rx_geom_add 115x29 r 12 0.42578
      _mux_rx_geom_size 115x29 r 11 0
      _mux_rx_geom_size 115x29 r 11
      _mux_rx_geom_size 115x29 r 11 0.56
    }
    When call run
    # r = (0.42578 - 0.36452) / 2 = 0.03063, c = 0.36452 - 10 r = 0.05822
    The output should equal "0.39515
0.39699
0.41230"
  End

  It 'keeps windows and axes apart, and replaces a point for the same N'
    run() {
      _mux_rx_geom_add 115x29 c 53 0.46655
      _mux_rx_geom_add 115x29 c 77 0.67089
      _mux_rx_geom_add 80x24 c 53 0.9
      _mux_rx_geom_add 115x29 c 53 0.46655
      _mux_rx_geom_size 115x29 c 54 0
      _mux_rx_geom_size 115x29 r 10 || print no-rows
      grep -c '^115x29 c 53 ' "$MUX_REX_GEOM_FILE"
    }
    When call run
    The output should equal "0.47506
no-rows
1"
  End

  It 'keeps at most six points per window and axis'
    run() {
      for n in 10 11 12 13 14 15 16 17; do _mux_rx_geom_add 115x29 r $n 0.$n; done
      _mux_rx_geom_add 80x24 r 9 0.5
      grep -c '^115x29 r ' "$MUX_REX_GEOM_FILE"; grep -c '^80x24 r ' "$MUX_REX_GEOM_FILE"
      awk '$1 == "115x29" { print $3 }' "$MUX_REX_GEOM_FILE" | head -1
    }
    When call run
    The output should equal "6
1
12"
  End

  It 'refuses malformed points'
    When call _mux_rx_geom_add 115x29 r ten 0.3
    The status should be failure
  End
End
