#!/usr/bin/env bash
# update_selector.sh — pick which upgradable packages to update, as one group.
#
# The whole selection is simulated in one shot (apt-get -s --only-upgrade).
# A simulation that would REMOVE any package or touch a CORE package (libc,
# dbus, systemd, network-manager, apt, dpkg, ...) is flagged and needs an
# explicit "yes". Everything is logged to update_selector.log.
#
# Run:   sudo ./update_selector.sh     # list + select + install
#        ./update_selector.sh          # read-only: list + simulate, no installs
# Pager: n/p flip pages (25 rows), numbers are global across pages.
#        Select with numbers/ranges ("3 7 12-15", "all"), "info N" shows a
#        package's details, "q" quits.

set -u

SCRIPT_PATH="$(readlink -f "$0")"
SCRIPT_DIR="$(dirname "$SCRIPT_PATH")"
LOG_FILE="$SCRIPT_DIR/update_selector.log"

# Core packages: an upgrade that installs/removes any of these is risky.
CORE_RE='^(apt|apt-utils|dpkg|libc[0-9]|libc-bin|dbus|dbus-.+|systemd|systemd-.+|systemd-sysv|network-manager|udev|init|coreutils|util-linux|e2fsprogs|dash|bash)$'

# Colors only when stdout is a terminal, so piped output stays clean.
if [[ -t 1 ]]; then
  C_G=$'\e[32m'; C_R=$'\e[31m'; C_Y=$'\e[33m'; C_B=$'\e[1m'; C_0=$'\e[0m'
else
  C_G=''; C_R=''; C_Y=''; C_B=''; C_0=''
fi

log()  { printf '%s | %s | %s | %s\n' "$(date -Is)" "$1" "$2" "$3" >> "$LOG_FILE"; }
die()  { echo "ERROR: $*" >&2; exit 1; }

# detect_risks "<sim output>" — sets RISK_REASON (empty = clean).
detect_risks() {
  local sim=$1 touched n removals
  RISK_REASON=''
  removals=$(sed -nE 's/^Remv ([^ ]+).*/\1/p' <<<"$sim")
  if [[ -n $removals ]]; then
    RISK_REASON+="REMOVES: $(echo $removals)"$'\n'
  fi
  touched=$(sed -nE 's/^Inst ([^ ]+).*/\1/p; s/^Remv ([^ ]+).*/\1/p' <<<"$sim" | sort -u)
  while IFS= read -r n; do
    [[ -n $n ]] || continue
    if [[ $n =~ $CORE_RE ]] || [[ $(LC_ALL=C dpkg-query -W -f='${Essential}\n' "$n" 2>/dev/null) == *yes* ]]; then
      RISK_REASON+="CORE: $n"$'\n'
    fi
  done <<<"$touched"
}

# expand_selection "3 7 12-15 all" — fills IDX (sorted, unique). Returns 1 on bad input.
expand_selection() {
  local sel=$1 tok a b n N=${#NAMES[@]}
  IDX=()
  for tok in $sel; do
    case $tok in
      all)
        IDX+=("$(seq 1 "$N")") ;;
      q|quit)
        exit 0 ;;
      [0-9]*-*)
        a=${tok%-*}; b=${tok#*-}
        [[ $a =~ ^[0-9]+$ && $b =~ ^[0-9]+$ ]] && (( a >= 1 && a <= b && b <= N )) || return 1
        IDX+=("$(seq "$a" "$b")") ;;
      [0-9]*)
        n=$tok
        [[ $n =~ ^[0-9]+$ ]] && (( n >= 1 && n <= N )) || return 1
        IDX+=("$n") ;;
      *)
        return 1 ;;
    esac
  done
  ((${#IDX[@]} > 0)) || return 1
  mapfile -t IDX < <(printf '%s\n' "${IDX[@]}" | sort -nu)
}

load_upgradable() {
  local l rest
  NAMES=(); OLDV=(); NEWV=()
  while IFS= read -r l; do
    [[ $l == *'upgradable from: '* ]] || continue
    NAMES+=("${l%%/*}")
    rest="${l#*/}"                       # <suite> <candidate> <arch> [...]
    rest="${rest#* }"                    # drop suite -> <candidate> <arch> [...]
    NEWV+=("${rest%% *}")
    OLDV+=("$( [[ $l == *'upgradable from: '* ]] && { v="${l##*upgradable from: }"; echo "${v%]}"; } )")
  done < <(LC_ALL=C apt list --upgradable 2>/dev/null)
}

# load_meta — fill SECTION/DESC/SIZE (aligned with NAMES) from one local
# apt-cache show batch call. First stanza per package wins.
load_meta() {
  local total=${#NAMES[@]} i name cur l
  SECTION=(); DESC=(); SIZE=()
  for ((i = 0; i < total; i++)); do SECTION+=('-'); DESC+=(''); SIZE+=(0); done
  local -A IDXOF=()
  for ((i = 0; i < total; i++)); do IDXOF[${NAMES[$i]}]=$i; done
  while IFS= read -r l; do
    case $l in
      'Package: '*)
        name=${l#'Package: '}
        if [[ -n ${IDXOF[$name]+x} && ${SECTION[${IDXOF[$name]}]} == '-' ]]; then cur=$name; else cur=''; fi ;;
      '')
        cur='' ;;
      'Section: '*)
        [[ -n $cur ]] && SECTION[${IDXOF[$cur]}]=${l#'Section: '} ;;
      'Size: '*)
        [[ -n $cur ]] && SIZE[${IDXOF[$cur]}]=${l#'Size: '} ;;
      'Description: '*)
        [[ -n $cur && -z ${DESC[${IDXOF[$cur]}]} ]] && DESC[${IDXOF[$cur]}]=${l#'Description: '} ;;
    esac
  done < <(LC_ALL=C apt-cache show "${NAMES[@]}" 2>/dev/null)
}

# size_fmt <bytes> — human readable download size.
size_fmt() {
  awk -v b="${1:-0}" 'BEGIN {
    if (b >= 1048576) printf "%.1f MiB", b / 1048576
    else if (b >= 1024) printf "%.0f KiB", b / 1024
    else printf "%d B", b
  }'
}

# print_rows <page> — 25 rows per page, global numbers.
print_rows() {
  local start=$(($1 * 25))
  local end=$((start + 25)) i
  (( end > ${#NAMES[@]} )) && end=${#NAMES[@]}
  echo "Showing $((start + 1))-$end of ${#NAMES[@]}"
  for (( i = start; i < end; i++ )); do
    printf '%5d) %-34s %-12s %10s  %s -> %s\n' \
      "$((i + 1))" "${NAMES[$i]}" "${SECTION[$i]}" "$(size_fmt "${SIZE[$i]}")" \
      "${OLDV[$i]}" "${NEWV[$i]}"
  done
}

# print_risks — colored MIGHT BREAK block from RISK_REASON.
print_risks() {
  local l
  printf '%sMIGHT BREAK:%s\n' "$C_R" "$C_0"
  while IFS= read -r l; do
    case $l in
      CORE:*) printf '%s  %s%s\n' "$C_Y" "$l" "$C_0" ;;
      *)      printf '%s  %s%s\n' "$C_R" "$l" "$C_0" ;;
    esac
  done <<<"$RISK_REASON"
}

# show_info <global row number> — detail card for one package.
show_info() {
  local n=$1
  if ! [[ $n =~ ^[0-9]+$ ]] || (( n < 1 || n > ${#NAMES[@]} )); then
    echo "info: need a row number between 1 and ${#NAMES[@]}."
    return
  fi
  local i=$((n - 1))
  local pkg=${NAMES[$i]} sim
  printf '%s── %s ──────────────────────%s\n' "$C_B" "$pkg" "$C_0"
  echo "Section: ${SECTION[$i]}   Download: $(size_fmt "${SIZE[$i]}")   ${OLDV[$i]} -> ${NEWV[$i]}"
  echo "${DESC[$i]:-no description}"
  sim=$(LC_ALL=C apt-get -s install --only-upgrade "$pkg" 2>&1)
  if (( $? == 0 )); then
    grep -E '^[0-9]+ upgraded' <<<"$sim" | head -n1
    local touched
    touched=$(sed -nE 's/^Inst ([^ ]+).*/\1/p; s/^Remv ([^ ]+).*/\1/p' <<<"$sim" | sort -u | tr '\n' ' ')
    [[ -n $touched ]] && echo "Touches: $touched"
    detect_risks "$sim"
    if [[ -n $RISK_REASON ]]; then print_risks; else printf '%sclean%s\n' "$C_G" "$C_0"; fi
  else
    printf '%ssimulation failed%s\n' "$C_R" "$C_0"
  fi
}

main() {
  (( EUID == 0 )) && MODE=real || MODE=dry
  if (( EUID != 0 )); then
    echo "Not root — READ-ONLY mode: lists and simulates only, installs nothing."
    echo "Run 'sudo $SCRIPT_PATH' to install."
  fi
  echo "Log file: $LOG_FILE"

  load_upgradable
  ((${#NAMES[@]} > 0)) || die "No upgradable packages (run 'sudo apt update' to refresh the index)."

  load_meta
  local PER=25 TOTAL=${#NAMES[@]} page=0 input ni
  local PAGES=$(( (TOTAL + PER - 1) / PER ))
  echo
  echo "Upgradable packages: $TOTAL (paged; numbers are global across pages)"
  while true; do
    print_rows "$page"
    printf 'Page %d/%d  ' "$((page + 1))" "$PAGES"
    read -r -p "[n]ext [p]rev [info N] [q]uit, or selection like '3 7 12-15' / 'all' > " input || die "Input closed."
    case $input in
      n)
        if (( (page + 1) * PER < TOTAL )); then (( page++ )); else echo "Already on the last page."; fi ;;
      p)
        if (( page > 0 )); then (( page-- )); else echo "Already on the first page."; fi ;;
      q|quit)
        exit 0 ;;
      info*)
        ni=${input#info}; ni=${ni# }
        [[ $ni =~ ^[0-9]+$ ]] || { echo "Usage: info N (row number)"; continue; }
        show_info "$ni" ;;
      *)
        expand_selection "$input" && break ||
          echo "Invalid selection — numbers/ranges like '3 7 12-15', 'all', or n / p / info N / q." ;;
    esac
  done

  local SELECTION=() idx
  for idx in "${IDX[@]}"; do SELECTION+=("${NAMES[$((idx - 1))]}"); done

  echo
  echo "Selected ${#SELECTION[@]} package(s) — simulating the whole group..."
  local sim rc summary proceed a
  sim=$(LC_ALL=C apt-get -s install --only-upgrade "${SELECTION[@]}" 2>&1); rc=$?
  if (( rc != 0 )); then
    sed 's/^/  /' <<<"$sim"
    log "$MODE" "group(${#SELECTION[@]})" "SIM-FAIL"
    die "Simulation failed — nothing installed."
  fi

  summary=$(grep -E '^[0-9]+ upgraded' <<<"$sim" | head -n1)
  detect_risks "$sim"
  if [[ -n $RISK_REASON ]]; then
    printf '%sSim: %s%s\n' "$C_R" "$summary" "$C_0"
  else
    printf '%sSim: %s%s\n' "$C_G" "$summary" "$C_0"
  fi
  if grep -q '^0 upgraded, 0 newly installed' <<<"$sim"; then
    log "$MODE" "group(${#SELECTION[@]})" "SKIPPED"
    die "Nothing to upgrade in this selection (already newest or held back)."
  fi

  proceed=0
  if [[ -n $RISK_REASON ]]; then
    print_risks
    if [[ $MODE == dry ]]; then
      echo "  (read-only mode: would need your 'yes' to install)"
      log dry "group(${#SELECTION[@]})" "RISKY"
    else
      read -r -p "Proceed anyway? Type 'yes' to install, anything else aborts: " a
      if [[ $a == yes || $a == y ]]; then
        proceed=1
      else
        echo "Aborted — nothing installed."
        log real "group(${#SELECTION[@]})" "DECLINED"
      fi
    fi
  elif [[ $MODE == dry ]]; then
    echo "  (read-only mode: would install here)"
    log dry "group(${#SELECTION[@]})" "SIM-OK"
  else
    proceed=1
  fi

  if (( proceed )); then
    echo "Installing ${#SELECTION[@]} package(s)..."
    if LC_ALL=C apt-get install -y --only-upgrade "${SELECTION[@]}"; then
      log real "group(${#SELECTION[@]})" "OK: ${SELECTION[*]}"
      echo "Done."
    else
      rc=$?
      log real "group(${#SELECTION[@]})" "FAILED exit=$rc"
      die "Install failed — stopping to avoid a broken state. Check 'sudo apt --fix-broken install'."
    fi
  fi

  echo
  echo "Log: $LOG_FILE"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main "$@"
fi
