#!/usr/bin/env bash
# Offline test of the watchdog's model-coexistence logic: no model, no GPU, no network. Run: bash tests/test-watchdog.sh
set -u
HERE="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
export HOME="$T/home"; mkdir -p "$HOME/.local/state/strata" "$T/bin" "$T/models.d"
fails=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected [$3] got [$2]"; fails=$((fails + 1)); fi; }

# stand-ins for the programs the watchdog calls: curl answers only for URLs listed in $T/up, pgrep only for names listed in $T/running
cat > "$T/bin/curl" <<'S'
#!/usr/bin/env bash
for a in "$@"; do while read -r u; do [ -n "$u" ] && [[ "$a" == *"$u"* ]] && exit 0; done < "$T_STATE/up"; done; exit 22
S
cat > "$T/bin/pgrep" <<'S'
#!/usr/bin/env bash
pat="${@: -1}"; while read -r n; do [ -n "$n" ] && [[ "$pat" == *"$n"* ]] && exit 0; done < "$T_STATE/running"; exit 1
S
chmod +x "$T/bin/curl" "$T/bin/pgrep"; export T_STATE="$T"; : > "$T/up"; : > "$T/running"; export PATH="$T/bin:$PATH"
cat > "$T/models.d/halogen.json" <<'J'
{"id": "halogen", "start": ["/x/Local AI/Halogen/start-halogen.sh"], "stop": ["podman", "stop", "halogen"], "ready_url": "http://127.0.0.1:8731/v1/models", "ready_timeout": 300}
J
export UBER_WATCH_MODELS_D="$T/models.d" STRATA_PRESET=p STRATA_MODEL=m WATCHDOG_SOURCE_ONLY=1
# shellcheck disable=SC1090
source "$HERE/uber-watch"

echo "8731" > "$T/up"
check "a model that answers is reported as answering" "$(other_model)" "halogen answering"
: > "$T/up"; echo "start-halogen.sh" > "$T/running"
check "a model that is still starting is reported as loading" "$(other_model)" "halogen loading"
: > "$T/running"; other_model >/dev/null; check "no other model: nothing reported" "$?" "1"

check "back-off after 1..6 memory failures" "$(for n in 1 2 3 4 5 6; do backoff_wait $n; done | tr '\n' ' ')" "1800 3600 7200 14400 14400 14400 "

LOG="$T/wd.log"; printf 'x\nstrata: The engine stopped: only 71.44 GiB of the card is free now (other programs hold the rest)\n' > "$LOG"
memory_failed; check "a memory shortage in the log is recognized" "$?" "0"
printf 'fine\nmodel is back\n' > "$LOG"; memory_failed; check "other log lines are not" "$?" "1"

# the chosen model: given time to start, dropped only after CHOSEN_GRACE
ACTIVE="$T/active-model"; echo '{"id":"cmd:halogen","kind":"command","ready_url":"http://127.0.0.1:8731/v1/models"}' > "$ACTIVE"; : > "$T/up"; : > "$T/running"
WATCHDOG_NOW=1000 chosen_check; check "not answering yet: the choice is kept" "$([ -e "$ACTIVE" ] && echo kept)" "kept"
WATCHDOG_NOW=$((1000 + CHOSEN_GRACE - 1)) chosen_check; check "one second before the grace ends: still kept" "$([ -e "$ACTIVE" ] && echo kept)" "kept"
WATCHDOG_NOW=$((1000 + CHOSEN_GRACE)) chosen_check; check "after the grace: back to the default" "$([ -e "$ACTIVE" ] && echo kept || echo dropped)" "dropped"
echo '{"id":"cmd:halogen","kind":"command","ready_url":"http://127.0.0.1:8731/v1/models"}' > "$ACTIVE"; down_since=0
WATCHDOG_NOW=5000 chosen_check; echo 8731 > "$T/up"; WATCHDOG_NOW=5900 chosen_check
check "it answered in time: the timer starts over" "$down_since" "0"
# still loading (its start program runs, the address does not answer yet): the timer starts over too, and the choice is kept past the grace
: > "$T/up"; echo "start-halogen.sh" > "$T/running"; down_since=0; echo '{"id":"cmd:halogen","kind":"command","ready_url":"http://127.0.0.1:8731/v1/models"}' > "$ACTIVE"
WATCHDOG_NOW=9000 chosen_check; WATCHDOG_NOW=$((9000 + 3 * CHOSEN_GRACE)) chosen_check
check "a model that is still loading is never dropped" "$([ -e "$ACTIVE" ] && echo kept)" "kept"
exit "$fails"
