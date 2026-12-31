# Shared by all steps. Sourced by run.sh, which sets ROOT and changes into it.

. ./config.sh
exec 3>&2                                            # messages of die stay visible

# ------------------------------------------------------------------ PDK
PDK=/tools/eda/pdks/cadence/gpdk045
GSC=$PDK/gsclib045_all_v4.7

die()  { echo "STOP: $*" >&3; exit 2; }
calc() { awk "BEGIN { printf \"%.3f\", $* }"; }      # calc 0.97*5
holds() { awk "BEGIN { exit !($*) }"; }              # holds "1.2 < 3"

set_option() {   # hvt1v0 | hvt1v2 | lvt1v0 | lvt1v2
  case $1 in
    hvt1v0) VT=hvt; VDD=vdd1v0 ;;
    hvt1v2) VT=hvt; VDD=vdd1v2 ;;
    lvt1v0) VT=lvt; VDD=vdd1v0 ;;
    lvt1v2) VT=lvt; VDD=vdd1v2 ;;
    *) die "unknown option '$1' (hvt1v0 hvt1v2 lvt1v0 lvt1v2)" ;;
  esac
  OPT=$1
  SLOW=$GSC/all_lib_corners/slow_${VDD}_basicCells_${VT}.lib
  FAST=$GSC/all_lib_corners/fast_${VDD}_basicCells_${VT}.lib
  CELL_V=$GSC/gsclib045_${VT}/verilog/slow_${VDD}_basicCells_${VT}.v
  [ -r "$SLOW" ] || die "cannot read $SLOW (are you on a compute node?)"
}

set_version() {  # L and the registers of the accumulator loop of each RTL version
  case $1 in
    mac)    LAT=1; LOOPS="mac_dat_o_reg*" ;;
    mac_l3) LAT=5; LOOPS="lo_q_reg* hi_q_reg*" ;;
    mac_l3b) LAT=6; LOOPS="lo_q_reg* hi_q_reg*" ;;
    *) die "unknown RTL version '$1' (mac mac_l3 mac_l3b)" ;;
  esac
  VER=$1
}

use() {          # use <module> <program>
  if ! type module > /dev/null 2>&1; then
    for f in /etc/profile.d/modules.sh /usr/share/Modules/init/bash; do
      [ -r "$f" ] && . "$f" && break
    done
  fi
  module purge > /dev/null 2>&1
  module load "$1" > /dev/null 2>&1
  if [[ "$1" == *ssv231* ]]; then     # ICU libraries of Tempus 23.1, as in the course kit
    icu=/tools/eda2/cadence/SSV231/tools.lnx86/lib/64bit/RHEL/RHEL8
    if [ -d "$icu" ]; then
      export LD_LIBRARY_PATH=$icu:${LD_LIBRARY_PATH:-}
      export LD_PRELOAD="$icu/libicudata.so.50 $icu/libicuuc.so.50 $icu/libicui18n.so.50"
    fi
  fi
  command -v "$2" > /dev/null 2>&1 || die "module load $1 did not give '$2': fix config.sh"
}

# ------------------------------------------------------------- SDC of one run
# mk_sdc <option> <period> <file> [fir]
mk_sdc() {
  ff=constraints/ff_$1.txt
  [ -s "$ff" ] || die "no $ff: run 'bash run.sh ff $1' first"
  . "./$ff"
  mkdir -p "$(dirname "$3")"
  sed -E -e "s/^set T +[^ ]+/set T $2/" \
         -e "s/^set TCQ_MAX +[^ ]+/set TCQ_MAX $TCQ_MAX/" \
         -e "s/^set TCQ_MIN +[^ ]+/set TCQ_MIN $TCQ_MIN/" \
         -e "s/^set TSU +[^ ]+/set TSU $TSU/" \
         -e "s/^set THOLD +[^ ]+/set THOLD $THOLD/" \
         -e "s/^set BUF_CIN +[^ ]+/set BUF_CIN $BUF_CIN/" \
         -e "s/^set BUF_CELL +[^ ]+/set BUF_CELL $BUF_CELL/" \
         -e "s/^# This is the frame.*/# Filled in by run.sh: $1, period $2 ns, ff_$1.txt./" \
         -e '/^# (scripts write|To use it by hand)/d' constraints/mac_frame.sdc > "$3"
  if [ "${4:-}" = fir ]; then
    { echo; echo "# coefficients come from static registers (Section 6.3)"
      echo 'set_false_path -from [get_ports coef_dat_i*]'; } >> "$3"
  fi
  if grep '^set ' "$3" | grep -q FILL; then die "a FILL is left in $3"; fi
}

# --------------------------------------------------------- reading the reports
# path1 <report> <default unit>: "MET 0.012" in ns, or "UNKNOWN ?"
path1() {
  [ -s "$1" ] || { echo "UNKNOWN ?"; return; }
  awk -v u="$2" '
    /^Path 1:/ { st = ($3 == "MET" || $3 == "VIOLATED") ? $3 : ""
                 if (match($0, /\([-+0-9.eE]+ *(ps|ns)\)/)) {
                   s = substr($0, RSTART + 1, RLENGTH - 2); u = (s ~ /ps/) ? "ps" : "ns"
                   v = s + 0; ok = 1; exit } }
    !ok && /Slack *(Time|:=)/ { v = $NF + 0; ok = 1; exit }
    END { if (!ok) { print "UNKNOWN ?"; exit }
          if (u == "ps") v /= 1000
          printf "%s %.3f\n", (st != "" ? st : (v >= 0 ? "MET" : "VIOLATED")), v }' "$1"
}

# nviol <all_violators.rpt>: function of the course kit (ext3/run_step.sh)
nviol() {
  [ -s "$1" ] || { echo MISSING; return; }
  awk -v skip="${2:-}" '/^(max_delay\/setup|min_delay\/hold|Check type : )/ {
         if (open) n += (rows ? rows : 1); open = (skip == "" || $0 !~ skip); rows = 0
         if (/^max_delay/) su = 1; if (/^min_delay/) ho = 1; next }
       open && /^ *No paths found *$/ { open = 0; next }
       open && /^ *No Violations found *$/ { open = 0; next }
       open && /^ *No violating Checks with given description found *$/ { open = 0; next }
       open && (/VIOLATED/ || $NF ~ /^[-+]?[0-9.]+([eE][-+]?[0-9]+)?$/) { rows++ }
       END { if (open) n += (rows ? rows : 1)
             if (su && ho) print n + 0; else print "UNKNOWN" }' "$1"
}

area_of()  { awk -v t="$2" '$1 == t && NF >= 4 && !d { print $3; d = 1 }' "$1"; }
power_of() { awk '$1 == "Subtotal" && !d { print $2, $5; d = 1 }' "$1"; }   # leakage total
