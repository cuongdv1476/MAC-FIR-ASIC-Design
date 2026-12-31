#!/usr/bin/env bash
# EE3201 MAC: every step of the flow. Run it on a compute node, for example
#   srun -p triptych -c 1 bash run.sh rtl
#
#   rtl     [version]                  RTL simulation               (M1)
#   ff      <option>                   flip-flop values for the SDC (M2)
#   syn     <option> <version> <T>     one Genus run at 0.97 T
#   sweep   <option> <version> [lo hi] pass/fail pair, then Tempus  (M2, M3)
#   sta     <option> <version> <T>     Tempus signoff of that run   (M3)
#   options                            sweep of "mac" on the four options (M3)
#   level   <option> <version> <T>     try a level: synthesis, signoff, gate level
#   gls     <option> <version> <T>     gate-level simulation        (M4)
#   path    <option> <version> <T> <from> <to>    Q3: same path in Genus
#   q9      <option> <version> <T>     Q9: Tempus without the reset lines
#   ext2sim                            filter: four sets of the testplan
#   ext2syn                            filter: Genus, HVT 1.0 V, 5 ns
#   all     (or nothing)               everything of the report, from the RTL
#
# Options: hvt1v0 hvt1v2 lvt1v0 lvt1v2     Versions: mac mac_l3 mac_l3b
# MARGIN=0.95 bash run.sh syn ...  synthesises at 0.95 T instead of 0.97 T
set -u
ROOT=$(cd "$(dirname "$0")" && pwd)
cd "$ROOT" || exit 2
. scripts/common.sh
unset DISPLAY
MARGIN=${MARGIN:-0.97}
SUM=reports/summary.csv
mkdir -p sim reports/syn reports/sta netlist constraints/run logs

names() {   # names <period>: directories of one run
  T=$(calc "$1")
  TAG=${OPT}_${VER}_T$T
  RS=reports/syn/$TAG
  RT=reports/sta/$TAG
  NET=netlist/$TAG/mac
  mkdir -p "$RS" "$RT" "netlist/$TAG"
}

# ------------------------------------------------------------ RTL simulation
do_rtl() {
  set_version "$1"
  mkdir -p "sim/run_rtl_$VER"
  ( use "$MOD_XCELIUM" xrun; cd "sim/run_rtl_$VER" &&
    xrun -sv -timescale 1ns/1ps +access+r "$ROOT/rtl/$VER.sv" "$ROOT/tb/tb_mac.sv" \
         -top tb_mac -defparam tb_mac.LATENCY=$LAT -l "$ROOT/sim/rtl_$VER.log" ) > /dev/null 2>&1
  res=$(grep '^TEST' "sim/rtl_$VER.log" 2> /dev/null)
  echo "== rtl $VER (L=$LAT): ${res:-no result, read sim/rtl_$VER.log}"
  case "$res" in "TEST PASSED"*) ;; *) return 1 ;; esac
}

# ----------------------------------------------------- flip-flop measurement
do_ff() {
  set_option "$1"
  w=reports/syn/ff_$OPT
  mkdir -p "$w/slow" "$w/fast"
  python3 scripts/ff_extract.py buf "$SLOW" > "$w/buf.txt" || die "cannot read BUFX2 from $SLOW"
  . "./$w/buf.txt"
  load=$(awk "BEGIN { printf \"%.6f\", 4 * $BUF_CIN }")
  cat > "$w/ff.sdc" <<EOF
create_clock -name clk -period 5.0 [get_ports clk_i]
set_clock_transition 0.050 [get_clocks clk]
set_input_delay  1.0 -clock clk [get_ports d_i]
set_output_delay 1.0 -clock clk [get_ports q_o]
set_driving_cell -lib_cell $BUF_CELL [get_ports d_i]
set_load $load [get_ports q_o]
set_case_analysis 1 [get_ports rst_ni]
EOF
  for c in slow fast; do
    l=$SLOW; [ $c = fast ] && l=$FAST
    ( use "$MOD_GENUS" genus
      LIB=$l SDC=$w/ff.sdc OUT=$w/$c genus -batch -files scripts/ff_syn.tcl \
        -log "logs/ff_${OPT}_$c" < /dev/null > "logs/ff_${OPT}_$c.out" 2>&1 )
    grep -q 'DFFRHQX1' "$w/$c/ff_bench.v" 2> /dev/null ||
      die "bench not mapped to DFFRHQX1, read logs/ff_${OPT}_$c.out"
    [ "$(grep -cE '^ *[A-Z][A-Z0-9]*X[0-9]+[A-Z]* ' "$w/$c/ff_bench.v")" = 1 ] ||
      echo "WARNING: more than one cell in $w/$c/ff_bench.v: the load is not 4 x BUFX2"
  done
  python3 scripts/ff_extract.py ff "$w/slow/ff_bench.sdf" "$w/fast/ff_bench.sdf" > "$w/ff.txt" ||
    die "cannot read the SDF in $w"
  cat "$w/buf.txt" "$w/ff.txt" > "constraints/ff_$OPT.txt"
  echo "== ff $OPT: $(paste -sd' ' "constraints/ff_$OPT.txt")"
}

# ------------------------------------------------------------------ synthesis
# do_syn <T>: synthesis at MARGIN*T; leaves ST and SL, adds a line to summary.csv
do_syn() {
  names "$1"
  TS=$(calc "$MARGIN*$T")
  mk_sdc "$OPT" "$TS" "constraints/run/${TAG}_syn.sdc"
  mk_sdc "$OPT" "$T"  "constraints/run/$TAG.sdc"
  rm -f "${NET:?}.v" "${NET:?}.sdf" "${RS:?}/timing.rpt"      # no result of an older run
  ( use "$MOD_GENUS" genus
    TOP=mac RTL=rtl/$VER.sv LIB=$SLOW SDC=constraints/run/${TAG}_syn.sdc OUT=$RS NET=$NET KEEP="" \
      genus -batch -files scripts/syn.tcl -log "logs/syn_$TAG" \
      < /dev/null > "logs/syn_$TAG.out" 2>&1 )
  [ -s "$NET.v" ] && grep -q '^SYN_DONE' "logs/syn_$TAG.out" ||
    die "Genus failed, read logs/syn_$TAG.out"
  if grep -qE 'failed +[1-9]' "logs/syn_$TAG.out"; then
    die "Genus rejected a line of the SDC, read logs/syn_$TAG.out"; fi
  if grep -qE '^ *SDFF' "$NET.v"; then die "scan flip-flops in $NET.v"; fi
  read -r ST SL <<< "$(path1 "$RS/timing.rpt" ps)"
  AR=$(area_of "$RS/area.rpt" mac)
  read -r LK PW <<< "$(power_of "$RS/power.rpt")"
  # Genus reports the power at the synthesis period, so the energy uses that period
  EN=$(awk -v p="${PW:-x}" -v t="$TS" \
       'BEGIN { if (p + 0 > 0) printf "%.4f", p * t * 1000; else print "?" }')
  head="option,version,T_ns,T_syn_ns,genus,wns_ns,cell_area_um2,leakage_W,total_W,energy_pJ"
  { echo "$head"; grep -v -e "^option," -e "^$OPT,$VER,$T," "$SUM" 2> /dev/null
    echo "$OPT,$VER,$T,$TS,$ST,$SL,${AR:-?},${LK:-?},${PW:-?},$EN"; } > "$SUM.tmp"
  mv "$SUM.tmp" "$SUM"
  echo "   syn  $OPT $VER T=$T (at $TS): $ST slack $SL ns, area ${AR:-?} um2, power ${PW:-?} W"
}

# --------------------------------------------------------------------- signoff
# do_sta <T> [sdc] [report dir]: returns 0 only if every check read here is met
do_sta() {
  names "$1"
  sdc=${2:-constraints/run/$TAG.sdc}; rt=${3:-$RT}; mkdir -p "$rt"
  [ -s "$NET.v" ] || die "no $NET.v: run 'syn' first"
  for k in setup hold recovery removal all_violators_late all_violators_early; do
    rm -f "${rt:?}/$k.rpt"; done
  for m in late early; do
    l=$SLOW; [ $m = early ] && l=$FAST
    ( use "$MOD_TEMPUS" tempus
      MODE=$m LIB=$l NETLIST=$NET.v SDC=$sdc OUT=$rt LOOPS=$LOOPS \
        tempus -stylus -files scripts/sta.tcl -log "logs/sta_${TAG}_$m" \
        < /dev/null > "logs/sta_${TAG}_$m.out" 2>&1 )
    grep -q "^STA_DONE $m" "logs/sta_${TAG}_$m.out" ||
      die "Tempus failed, read logs/sta_${TAG}_$m.out"
  done
  ok=1; line=
  for k in setup hold recovery removal; do
    read -r s v <<< "$(path1 "$rt/$k.rpt" ns)"
    [ "$s" = MET ] || ok=0
    line="$line $k $s $v;"
  done
  vl=$(nviol "$rt/all_violators_late.rpt" "^min_delay"); ve=$(nviol "$rt/all_violators_early.rpt" "^max_delay")
  [ "$vl" = 0 ] && [ "$ve" = 0 ] || ok=0
  echo "   sta  $OPT $VER T=$T:$line violations late/early $vl/$ve"
  echo "        read yourself: $rt/check_timing_late.rpt, $rt/check_timing_early.rpt"
  [ $ok = 1 ]
}

# ----------------------------------------------------------------------- sweep
do_sweep() {
  set_option "$1"; set_version "$2"
  eval "def=\$SWEEP_$OPT"
  lo=${3:-${def% *}}; hi=${4:-${def#* }}
  do_syn "$hi"; [ "$ST" = MET ] || die "$hi ns does not meet setup: start from a longer period"
  do_syn "$lo"; [ "$ST" = MET ] && die "$lo ns meets setup: start from a shorter period"
  while :; do                                   # halve the interval
    res=$(calc "($hi*0.02 < 0.1) ? $hi*0.02 : 0.1")
    holds "$hi - $lo <= $res + 0.0001" && break
    mid=$(calc "($lo+$hi)/2")
    do_syn "$mid"
    if [ "$ST" = MET ]; then hi=$mid; else lo=$mid; fi
  done
  echo "== sweep $OPT $VER: pair $lo ns (fails) / $hi ns (meets setup), at most $res ns apart"
  t=$hi; n=0
  until do_sta "$t"; do                         # signoff, else the next longer period
    ST=
    while [ "$ST" != MET ]; do
      n=$((n + 1))
      [ $n -le 8 ] || { echo "== $OPT $VER: no period signed off, read the reports"; return 1; }
      t=$(calc "$t+$res")
      echo "   not met, next longer period: $t ns"
      do_syn "$t"
    done
  done
  echo "== sweep $OPT $VER: shortest met period $t ns ($(calc "1000/$t") MHz)"
  { echo "option,version,fails_ns,meets_setup_ns,shortest_met_ns"
    grep -v -e "^option," -e "^$OPT,$VER," reports/shortest.csv 2> /dev/null
    echo "$OPT,$VER,$lo,$hi,$t"; } > reports/shortest.tmp
  mv reports/shortest.tmp reports/shortest.csv
}

# ------------------------------------------------------- gate-level simulation
do_gls() {
  names "$1"
  . "./constraints/ff_$OPT.txt"
  sdf=$NET.sdf; [ "${SDF_FROM:-genus}" = tempus ] && sdf=$RT/mac_tempus.sdf
  [ -s "$NET.v" ] && [ -s "$sdf" ] || die "no netlist or SDF for $TAG"
  w=sim/run_gls_$TAG; mkdir -p "$w"; cp "$sdf" "$w/mac.sdf"; log=sim/gls_$TAG.log
  tin=$(calc "$TCQ_MAX+0.050"); tout=$(calc "$TSU+0.050")
  { echo 'COMPILED_SDF_FILE = "mac.sdf.X",'; echo 'SCOPE = tb_mac.dut,'
    echo 'MTM_CONTROL = "MAXIMUM",';         echo 'LOG_FILE = "sdf.log";'; } > "$w/sdf_cmd.txt"
  ( use "$MOD_XCELIUM" xrun; cd "$w" && xmsdfc mac.sdf -output mac.sdf.X > sdfc.log 2>&1 &&
    xrun -sv -timescale 1ns/1ps +access+r -sdf_cmd_file sdf_cmd.txt \
      -defparam tb_mac.LATENCY=$LAT -defparam tb_mac.TCLK=$T \
      -defparam tb_mac.TIN=$tin -defparam tb_mac.TOUT=$tout \
      "$ROOT/tb/tb_mac.sv" "$ROOT/$NET.v" -v "$CELL_V" -top tb_mac \
      -l "$ROOT/$log" ) > /dev/null 2>&1
  ann=$(grep -h -m1 -i 'Annotation completed' "$log" 2> /dev/null | sed 's/^[ \t]*//')
  pd=$(grep -h -m1 'No\. of Pathdelays' "$log" 2> /dev/null |
       sed 's/.*Annotated = //; s/[ \t]*$//')
  tv=$(grep -c -i 'timing violation' "$log" 2> /dev/null)
  res=$(grep -h '^TEST' "$log" 2> /dev/null | tail -1)
  echo "== gls $TAG: ${ann:-no SDF annotation line} | path delays ${pd:-?}"
  echo "   timing violations ${tv:-?} | ${res:-no result, read $log}"
  case "$ann" in *"with 0 Errors"*) ;; *) return 1 ;; esac
  case "$pd"  in *"("[1-9]*) ;; *) return 1 ;; esac
  case "$res" in "TEST PASSED"*) ;; *) return 1 ;; esac
}

# ------------------------------------------------------------------- one level
do_level() {
  set_option "$1"; set_version "$2"
  for mg in 0.97 0.94 0.90; do
    MARGIN=$mg; do_syn "$3"
    if do_sta "$3"; then
      if do_gls "$3"; then
        echo "== level: $OPT $VER reaches T=$T ns, synthesised at $TS ns"
        # the SDC of the level you claim goes to its place in the submission
        [ "$OPT $VER $T" = "$CLAIM_OPT $CLAIM_VER $(calc "$CLAIM_T")" ] &&
          cp "constraints/run/$TAG.sdc" constraints/mac.sdc
        return 0
      fi
      echo "== level: timing met, gate-level simulation not passed"; return 1
    fi
  done
  echo "== level: $OPT $VER does not meet T=$T ns; explain why from $RT/setup.rpt"
  return 1
}

# ----------------------------------------------------------- questions Q3 and Q9
do_path() {
  names "$1"
  ( use "$MOD_GENUS" genus
    LIB=$SLOW NETLIST=$NET.v SDC=constraints/run/$TAG.sdc OUT=$RS FROM=$2 TO=$3 \
      genus -batch -files scripts/genus_path.tcl -log "logs/path_$TAG" \
      < /dev/null > "logs/path_$TAG.out" 2>&1 )
  echo "== same path, Genus:  $(path1 "$RS/genus_same_path.rpt" ps) ns"
  echo "   worst path, Tempus: $(path1 "$RT/setup.rpt" ns) ns"
}

do_q9() {
  names "$1"; base=constraints/run/$TAG.sdc
  grep -v -e '^set_ideal_network' -e '^set_input_delay .*rst_ni' "$base" \
    > "constraints/run/${TAG}_q9a.sdc"
  grep -v -e '^set_input_delay .*rst_ni' "$base" > "constraints/run/${TAG}_q9b.sdc"
  echo "== q9a: both reset lines removed"
  do_sta "$1" "constraints/run/${TAG}_q9a.sdc" "${RT}_q9a"
  echo "== q9b: ideal reset, last line removed"
  do_sta "$1" "constraints/run/${TAG}_q9b.sdc" "${RT}_q9b"
  return 0
}

# ----------------------------------------------------------------- Extension 2
do_ext2sim() {
  w=sim/run_ext2; mkdir -p "$w"
  ( use "$MOD_XCELIUM" xrun; cd "$w" &&
    xrun -sv -timescale 1ns/1ps +access+r "$ROOT/rtl/mac.sv" "$ROOT/rtl/ext2_fir.sv" \
      "$ROOT/tb/ext2_tb_fir.sv" -top ext2_tb_fir "+VEC=$ROOT/tb/ext2_vec" +DUMP \
      -l "$ROOT/sim/ext2_sim.log" ) > /dev/null 2>&1
  grep -E 'busy at most|^TEST' sim/ext2_sim.log
  grep -q '^TEST PASSED' sim/ext2_sim.log
}

do_ext2syn() {
  set_option hvt1v0
  RS=reports/syn/ext2_fir; mkdir -p "$RS" netlist/ext2_fir
  mk_sdc hvt1v0 5.000 constraints/ext2_fir.sdc fir
  ( use "$MOD_GENUS" genus
    TOP=ext2_fir RTL="rtl/mac.sv rtl/ext2_fir.sv" LIB=$SLOW SDC=constraints/ext2_fir.sdc OUT=$RS \
      NET=netlist/ext2_fir/ext2_fir \
      KEEP="mac ext2_ctrl* ext2_sample_buf ext2_op_sel ext2_round_sat" \
      genus -batch -files scripts/syn.tcl -log logs/ext2_syn \
      < /dev/null > logs/ext2_syn.out 2>&1 )
  grep -q '^SYN_DONE' logs/ext2_syn.out || die "Genus failed, read logs/ext2_syn.out"
  if grep -qE 'failed +[1-9]' logs/ext2_syn.out; then
    die "Genus rejected a line of the SDC, read logs/ext2_syn.out"; fi
  echo "== ext2 synthesis at 5 ns: setup $(path1 $RS/timing.rpt ps) ns"
  echo "   area $(area_of $RS/area.rpt ext2_fir) um2"
  echo "   area of each block: $RS/area.rpt"
}

ALL_OPT="hvt1v0 hvt1v2 lvt1v0 lvt1v2"
step=${1:-all}; [ $# -gt 0 ] && shift
need() { [ "$1" -ge "$2" ] || die "missing arguments, see the top of run.sh"; }
case $step in
  rtl)     do_rtl "${1:-mac}" ;;
  ff)      need $# 1; do_ff "$1" ;;
  syn)     need $# 3; set_option "$1"; set_version "$2"; do_syn "$3" ;;
  sta)     need $# 3; set_option "$1"; set_version "$2"; do_sta "$3" ;;
  sweep)   need $# 2; do_sweep "$@" ;;
  options) for o in $ALL_OPT; do do_sweep "$o" mac || exit 1; done ;;
  level)   need $# 3; do_level "$@" ;;
  gls)     need $# 3; set_option "$1"; set_version "$2"; do_gls "$3" ;;
  path)    need $# 5; set_option "$1"; set_version "$2"; do_path "$3" "$4" "$5" ;;
  q9)      need $# 3; set_option "$1"; set_version "$2"; do_q9 "$3" ;;
  ext2sim) do_ext2sim ;;
  ext2syn) do_ext2syn ;;
  all)     # a level that is not reached is a result, not an error of the flow
    bad=0
    for v in mac mac_l3 mac_l3b; do do_rtl $v || bad=1; done
    for o in $ALL_OPT; do do_ff $o; done
    for o in $ALL_OPT; do do_sweep $o mac || bad=1; done
    do_sweep "$CHOSEN_OPT" mac_l3b $SWEEP_L3 || bad=1
    set_option "$CHOSEN_OPT"; set_version mac_l3      # first try of Level 3: not met
    MARGIN=0.97; do_syn "$CHOSEN_L3_T"; do_sta "$CHOSEN_L3_T"
    do_level hvt1v0 mac 5.000 || bad=1
    do_path 5.000 "op_adat_i[13]" "mac_dat_o_reg[29]/D"
    do_q9 5.000
    do_level "$CHOSEN_OPT" mac "$CHOSEN_L2_T" || bad=1
    do_level "$CLAIM_OPT" "$CLAIM_VER" "$CLAIM_T" || bad=1
    do_ext2sim || bad=1
    do_ext2syn
    [ $bad = 0 ] && echo "== all steps clean" || echo "== a step is not clean, see above"
    exit $bad ;;
  *) die "unknown step '$step', see the top of run.sh" ;;
esac
