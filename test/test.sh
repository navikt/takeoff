#!/bin/bash
# Røyktest for takeoff. Kjører skriptet mot falske versjoner av open, osascript,
# nais, gcloud, brew, colima og PrivilegesCLI, så ingenting ekte startes.
#
#   test/test.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
takeoff="$root/takeoff"
T="$(mktemp -d "${TMPDIR:-/tmp}/takeoff-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT

export HOME="$T/home" NO_COLOR=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
mkdir -p "$HOME" "$T/stub"
calls="$T/calls"

stub() {
    printf '#!/bin/bash\necho "%s $*" >>"%s"\n%s\n' "$1" "$calls" "${2:-}" >"$T/stub/$1"
    chmod +x "$T/stub/$1"
}
stub open
stub osascript 'echo false'
stub pgrep 'exit 1'
stub gcloud
stub colima 'exit 1'
stub brew
stub topgrade
stub softwareupdate
stub msupdate
stub PrivilegesCLI
stub id 'echo staff'
stub nais '
case "$*" in
    "device status") exit 1 ;;
    "auth status --output json") echo "{\"nais\":{\"status\":\"not_logged_in\"},\"gcloud\":{\"status\":\"authenticated\"}}" ;;
esac'

failures=0
check() {
    local desc="$1"
    shift
    if "$@"; then
        echo "ok   $desc"
    else
        echo "FEIL $desc"
        failures=$((failures + 1))
    fi
}
called() { grep -qxF -- "$1" "$calls"; }
not_called() { ! grep -qF -- "$1" "$calls"; }
nothing_called() { test ! -s "$calls"; }
contains() { grep -qF -- "$1" "$T/out"; }
not_contains() { ! contains "$1"; }

run() {
    : >"$calls"
    set +e
    # Bare stubbene og systemverktøyene, så ekte nais, gcloud, brew o.l. aldri kjøres.
    PATH="$T/stub:/usr/bin:/bin" TAKEOFF_CONFIG="$T/config" "$takeoff" "$@" </dev/null >"$T/out" 2>&1
    status=$?
    set -e
}

git init -q "$T/origin"
git -C "$T/origin" commit -q --allow-empty -m første
git clone -q "$T/origin" "$T/repo"
git -C "$T/origin" commit -q --allow-empty -m andre

cat >"$T/config" <<EOF
NAIS=1
APPS=(Slack "Microsoft Outlook")
MEETING_URL="https://example.com/møte"
MEETING_UNTIL=24
REPOS=("$T/repo" "$T/finnes-ikke")
COMMANDS=("echo hei >\$HOME/kommando" "false")
COLIMA=1
UPDATE=brew
EOF

echo "# Hele rutinen"
run
check "avslutter med 1 når noe feiler" test "$status" -eq 1
check "starter apper" called "open -a Microsoft Outlook"
check "åpner møtet" called "open https://example.com/møte"
check "puller repoet" test "$(git -C "$T/repo" rev-list --count HEAD)" -eq 2
check "rapporterer repo som mangler" contains "could not pull $T/finnes-ikke"
check "starter naisdevice og kobler til" called "nais device connect"
check "logger inn i Nais når det trengs" called "nais auth login --nais"
check "logger ikke inn i gcloud når det er gyldig" not_called "gcloud auth login"
check "kjører egne kommandoer i hjemmemappa" test -f "$HOME/kommando"
check "rapporterer kommando som feiler" contains "failed: false"
check "starter colima" called "colima start"
check "oppdaterer med brew" called "brew upgrade"
check "oppdaterer ikke macOS uten MACOS_UPDATE" not_called "softwareupdate"
check "oppdaterer ikke Office uten OFFICE_UPDATE" not_called "msupdate"

echo "# Bare valgte steg"
git -C "$T/repo" reset -q --hard HEAD~1
run run update meeting
check "avslutter med 0" test "$status" -eq 0
check "kjører valgte steg" called "brew upgrade"
check "åpner møtet uten å starte apper" not_called "open -a"
check "puller ikke repoer" test "$(git -C "$T/repo" rev-list --count HEAD)" -eq 1
check "kobler ikke til naisdevice" not_called "nais device"
check "kjører stegene i fast rekkefølge" test "$(head -n 1 "$calls")" = "open https://example.com/møte"
run run tull
check "ukjent steg gir 2" test "$status" -eq 2
check "ukjent steg kjører ingenting" nothing_called
run nais
check "stegnavn uten run gir 2" test "$status" -eq 2
check "stegnavn uten run viser riktig kommando" contains "takeoff run nais"
check "stegnavn uten run kjører ingenting" nothing_called

echo "# list"
run list
check "list avslutter med 0" test "$status" -eq 0
check "list viser steg som er på" grep -qE "^nais +on +# " "$T/out"
check "list viser steg som er av" grep -qE "^ssh +off +# " "$T/out"
check "list beskriver stegene" contains "# Pull git repos, fast-forward only"
check "list kjører ingenting" nothing_called
run list nais
check "list med steg gir 2" test "$status" -eq 2
run list -v
check "list -v viser innstillinger" grep -qxF "    app: Microsoft Outlook" "$T/out"
check "list -v viser møtetidene" grep -qxF "    opens between: 0:00-24:00" "$T/out"
check "list -v kjører ingenting" nothing_called
NO_COLOR='' run list --verbose
check "ingen farger når utskriften ikke går til en terminal" not_contains $'\033'

echo "# Møtet åpnes ikke etter MEETING_UNTIL"
echo "MEETING_UNTIL=0 REPOS=() COMMANDS=() NAIS=0 COLIMA=0 UPDATE=" >>"$T/config"
run
check "avslutter med 0" test "$status" -eq 0
check "åpner ikke møtet" not_called "open https://example.com/møte"
check "melder takeoff complete" contains "Takeoff complete"
run run colima apps
check "valgt steg som er av, gir 1" test "$status" -eq 1
check "sier fra om valgt steg som er av" contains "colima is not enabled in config"
check "kjører valgte steg som er på" called "open -a Slack"
check "kjører ikke valgt steg som er av" not_called "colima"

echo "# Privileges fjernes også når oppdateringen feiler"
printf 'UPDATE=brew\nPRIVILEGES=1\n' >"$T/config"
stub brew 'exit 1'
run
check "avslutter med 1" test "$status" -eq 1
check "gir admin-rettigheter" called "PrivilegesCLI --add"
check "fjerner admin-rettigheter" called "PrivilegesCLI --remove"
check "rapporterer feilet oppdatering" contains "update with brew failed"

echo "# Privileges rører ikke den som allerede er admin"
stub id 'echo staff admin'
stub brew
run
check "gir ikke admin-rettigheter" not_called "PrivilegesCLI"

echo "# MEETING_UNTIL med ledende null"
printf 'MEETING_URL=https://example.com/m\nMEETING_UNTIL=09\n' >"$T/config"
run
check "godtar 09" test "$status" -eq 0
check "leser ikke 09 som oktaltall" not_contains "value too great for base"
printf 'MEETING_URL=https://example.com/m\nMEETING_UNTIL=ni\n' >"$T/config"
run
check "avviser ugyldig MEETING_UNTIL" contains "MEETING_UNTIL must be an hour"

echo "# Møtet åpnes ikke før MEETING_FROM"
printf 'MEETING_URL=https://example.com/m\nMEETING_FROM=24\nMEETING_UNTIL=24\n' >"$T/config"
run
check "åpner ikke møtet" not_called "open https://example.com/m"
check "melder at det er for tidlig" contains "Before 24:00"
printf 'MEETING_URL=https://example.com/m\nMEETING_FROM=åtte\n' >"$T/config"
run
check "avviser ugyldig MEETING_FROM" contains "MEETING_FROM must be an hour"
printf 'MEETING_URL=https://example.com/m\nMEETING_UNTIL=25\n' >"$T/config"
run
check "avviser time over 24" contains "MEETING_UNTIL must be an hour"

echo "# macOS-oppdateringer er valgfrie"
printf 'UPDATE=brew\nMACOS_UPDATE=1\n' >"$T/config"
run
check "brew oppdaterer macOS med MACOS_UPDATE=1" called "softwareupdate --install --all"
printf 'UPDATE=topgrade\n' >"$T/config"
run
check "topgrade hopper over macOS og Office som standard" called "topgrade --disable system --disable microsoft_office --sudoloop --yes --no-ask-retry"
printf 'UPDATE=topgrade\nMACOS_UPDATE=1\n' >"$T/config"
run
check "topgrade oppdaterer macOS med MACOS_UPDATE=1" called "topgrade --disable microsoft_office --sudoloop --yes --no-ask-retry"
printf 'UPDATE=topgrade\nOFFICE_UPDATE=1\n' >"$T/config"
run
check "topgrade oppdaterer Office med OFFICE_UPDATE=1" called "topgrade --disable system --sudoloop --yes --no-ask-retry"
printf 'UPDATE=brew\nOFFICE_UPDATE=1\n' >"$T/config"
run
check "brew oppdaterer Office med OFFICE_UPDATE=1" called "msupdate --install"

echo "# Naisdevice får tidsavbrudd, men resten av rutinen fortsetter"
printf 'NAIS=1\nNAIS_CONNECT_TIMEOUT=1\nCOLIMA=1\n' >"$T/config"
stub nais '
case "$*" in
    "device status") exit 1 ;;
    "device connect") exec sleep 30 ;;
esac'
run
check "bruker tidsgrensen i konfigfila" contains "naisdevice connection timed out (limit: 1 s)"
check "rapporterer en feil ved tidsavbrudd" test "$status" -eq 1
check "hopper over innlogging" not_called "nais auth status --output json"
check "starter colima etter tidsavbrudd" called "colima start"
printf 'NAIS=1\nNAIS_CONNECT_TIMEOUT=0\n' >"$T/config"
run
check "avviser en ugyldig tidsgrense" contains "NAIS_CONNECT_TIMEOUT must be a positive number of seconds"
check "kobler ikke til med ugyldig tidsgrense" not_called "nais device connect"

echo "# Mangler nais-verktøyene"
printf 'NAIS=1\n' >"$T/config"
rm "$T/stub/nais" "$T/stub/gcloud"
run
check "hopper over med advarsel" contains "missing: nais gcloud"

echo "# Alt er valgfritt"
rm "$T/config"
run
check "uten konfigfil avslutter med 1" test "$status" -eq 1
check "uten konfigfil henvises til init" contains "takeoff init"
check "uten konfigfil kjøres ingenting" nothing_called
run config
check "config uten konfigfil avslutter med 1" test "$status" -eq 1
check "config uten konfigfil henvises til init" contains "takeoff init"
run config path
check "config path virker uten konfigfil" grep -qxF "$T/config" "$T/out"
run init
check "init lager gyldig konfig" bash -n "$T/config"
check "init skriver stien alene på en linje" grep -qxF "  $T/config" "$T/out"
check "init lager ikke tom konfig" grep -q "^#NAIS=1$" "$T/config"
check "init viser hvordan konfigen åpnes" contains "takeoff config"
run
check "fersk konfig avslutter med 0" test "$status" -eq 0
check "fersk konfig sier at ingen steg er på" contains "No steps enabled"
check "fersk konfig kjører ingenting" nothing_called

echo "# init, help og ukjent kommando"
run init
check "init overskriver ikke" test "$status" -eq 1
run --init
check "--init er fjernet" test "$status" -eq 2
run help
check "help viser bruk" contains "takeoff init"
run --help
check "--help viser bruk" contains "takeoff init"
run tull
check "ukjent kommando gir 2" test "$status" -eq 2

echo "# config"
stub editor
VISUAL='' EDITOR="editor --wait" run config
check "config åpner i EDITOR med argumentene" called "editor --wait $T/config"
VISUAL=editor EDITOR=vim run config
check "config foretrekker VISUAL" called "editor $T/config"
VISUAL='' EDITOR='' run config
check "config uten editor åpner med open -t" called "open -t $T/config"
run config tull
check "config med ukjent argument gir 2" test "$status" -eq 2

echo "# Tab-fullføring"
# Kjører fullføringsfunksjonen med ord og markørposisjon, og skriver forslagene.
complete_bash() {
    bash -c 'source "$1"; shift; COMP_WORDS=("$@"); COMP_CWORD=$(($# - 1)); _takeoff; echo "${COMPREPLY[*]}"' _ "$T/completion" "$@"
}
complete_zsh() {
    zsh -f -c 'compdef() { :; }
_describe() { local -a a; a=("${(@P)${@[-1]}}"); print -r -- ${a%%:*}; }
_values() { shift; print -r -- "$@"; }
source "$1"; shift; words=("$@"); CURRENT=$#; _takeoff' _ "$T/completion" "$@"
}
run completion bash
cp "$T/out" "$T/completion"
check "bash: fullfører kommandoer" test "$(complete_bash takeoff l)" = "list"
check "bash: fullfører path til config" test "$(complete_bash takeoff config p)" = "path"
check "bash: fullfører stegnavn" test "$(complete_bash takeoff run c)" = "commands colima"
check "bash: fullfører valg til list" test "$(complete_bash takeoff list -)" = "-v --verbose"
run completion zsh
cp "$T/out" "$T/completion"
check "zsh: gyldig syntaks" zsh -n "$T/completion"
check "zsh: fullfører kommandoer" test "$(complete_zsh takeoff '')" = "run list init config help completion"
check "zsh: foreslår ikke steg som er valgt" test "$(complete_zsh takeoff run nais update '')" = "ssh apps meeting repos commands colima"
check "zsh: fullfører valg til list" test "$(complete_zsh takeoff list '')" = "-v --verbose"
ln -s "$takeoff" "$T/,takeoff"
"$T/,takeoff" completion zsh >"$T/out"
check "zsh: registrerer også navnet på lenken" contains "compdef _takeoff takeoff ,takeoff"
"$T/,takeoff" completion bash >"$T/out"
check "bash: registrerer også navnet på lenken" contains "complete -F _takeoff takeoff ,takeoff"
run completion fish
check "ukjent skall gir 2" test "$status" -eq 2

if ((failures > 0)); then
    echo "$failures test(er) feilet"
    exit 1
fi
echo "Alle tester gikk bra"
