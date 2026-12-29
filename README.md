# :flight_departure: Takeoff

`takeoff` er morgenrutinen på jobb-Mac-en i én kommando. Den tar deg fra bakken og opp i lufta, klar for en ny arbeidsdag.

Alle steg er valgfrie. Du skrur på det du vil ha i en konfigfil, og resten hoppes over. Feiler et steg, fortsetter skriptet, og feilene listes til slutt. Gikk alt bra, melder skriptet «Takeoff complete» :flight_departure:

## Installer

Klon repoet dit du vil ha det, og lag en lenke til skriptet i en mappe som ligger i `PATH`:

```sh
gh repo clone navikt/takeoff
cd takeoff
mkdir -p ~/.local/bin
ln -s "$PWD/takeoff" ~/.local/bin/takeoff
```

`~/.local/bin` ligger ikke i `PATH` på en ny Mac. Sjekk med `echo $PATH`. Mangler den, legger du den til og åpner en ny terminal. En annen mappe i `PATH` fungerer også.

```sh
echo 'export PATH="$HOME/.local/bin:$PATH"' >>~/.zprofile
```

Lag så konfigfila og åpne den:

```sh
takeoff init
takeoff config
```

`takeoff init` lager `~/.config/takeoff/config` med forklaring på alle valgene. `takeoff config` åpner fila i `$VISUAL` eller `$EDITOR`, eller i TextEdit hvis ingen av dem er satt. Alt er kommentert ut, så skriptet gjør ingenting før du kommenterer inn det du vil ha med, for eksempel:

```bash
SSH_KEY=~/.ssh/id_ed25519
APPS=(Slack "Microsoft Teams")
MEETING_URL="zoommtg://zoom.us/join?action=join&confno=123456789"
MEETING_FROM=8
MEETING_UNTIL=17
NAIS=1
BROWSER="Google Chrome"
COLIMA=1
UPDATE=brew
PRIVILEGES=1
COMMANDS=("cd ~/git/metarepo && just pull")
```

Vil du ha konfigfila et annet sted, setter du `TAKEOFF_CONFIG`. Konfigfila er din egen og blir ikke berørt når du oppdaterer skriptet.

Kjør morgenrutinen med `takeoff`. Med `takeoff list` ser du hvilke steg som er på.

Lenken peker på klonen din, så du oppdaterer skriptet med `git pull` i mappa du klonet til.

## Kommandoer

```sh
takeoff                  # Kjør rutinen
takeoff run nais repos   # Kjør bare disse stegene
takeoff list             # Vis stegene og om de er på
takeoff list -v          # Vis også hvordan stegene er satt opp
takeoff init             # Lag konfigfila
takeoff config           # Åpne konfigfila
takeoff config path      # Skriv ut hvor konfigfila ligger
takeoff help             # Vis hjelp
takeoff completion zsh   # Skriv ut tab-fullføring for zsh eller bash
```

### Kjør bare noen steg

Skriv navnet på stegene etter `takeoff run`. De kjøres i samme rekkefølge som ellers, uansett hvilken rekkefølge du skriver dem i. `takeoff run` uten stegnavn gjør det samme som `takeoff`.

Stegnavnene står under [Steg](#steg). Steget må fortsatt være skrudd på i konfigfila. Ber du om et steg som er av, sier skriptet fra og avslutter med feil.

### Vis stegene

`takeoff list` viser alle stegene, hva de gjør og om de er på eller av i konfigfila, uten å kjøre noe. Med `takeoff list -v` ser du også hvordan hvert steg er satt opp, for eksempel hvilke apper som startes og hvilke repoer som pulles.

### Tab-fullføring

Med tab-fullføring kan du trykke Tab for å fullføre kommandoer og stegnavn. I zsh ser du også hva hvert steg gjør. Legg til denne linja nederst i `~/.zshrc`:

```sh
source <(takeoff completion zsh)
```

Bruker du bash, legger du `eval "$(takeoff completion bash)"` i `~/.bashrc` i stedet. `source <(…)` virker ikke i bash 3.2, som følger med macOS. Åpne en ny terminal etterpå.

Har lenken et annet navn, for eksempel `,takeoff`, bruker du det navnet i linja. Da virker fullføringen for begge navnene.

## Steg

Stegene kjøres i denne rekkefølgen. Hvert steg skrus på med et valg i konfigfila, og konfigfila fra `takeoff init` forklarer alle valgene.

| Steg | Hva det gjør | Krever |
|---|---|---|
| `ssh` | Legger SSH-nøkkelen i ssh-agenten med passordfrasen fra nøkkelringen | |
| `apps` | Starter apper som ikke kjører fra før | |
| `meeting` | Åpner et fast møte, men bare i et tidsrom du velger | |
| `repos` | Puller repoer, bare fast-forward | `git` |
| `nais` | Kobler til [naisdevice](https://doc.nais.io/operate/naisdevice/) og logger inn i gcloud og Nais hvis innloggingen har gått ut | naisdevice, `nais`, `gcloud`, `jq` |
| `commands` | Kjører egne kommandoer i hjemmemappa | |
| `colima` | Starter colima | `colima` |
| `update` | Oppdaterer verktøy med `brew` eller `topgrade`, og eventuelt macOS og Microsoft Office | `brew` eller `topgrade`, eventuelt `PrivilegesCLI` |

## Detaljer

- Når naisdevice kobles til, kan nettleseren ha tilkoblinger fra før tunnelen kom opp, og da svarer ikke interne sider. Derfor spør skriptet om nettleseren skal startes på nytt. Fanene kommer bare tilbake hvis nettleseren er satt opp til å gjenåpne forrige økt.
- `nais auth status` sjekker ikke om gcloud-tokenene faktisk er gyldige, så skriptet ber om et token for å oppdage utløpt innlogging.

## Utvikling

Skriptet bruker Bash 3.2, som følger med macOS. Installer utviklerverktøyene med `brew install just shellcheck shfmt`. Kjør deretter fra rota av repoet:

```sh
just              # Vis tilgjengelige kommandoer
just check        # Test takeoff og sjekk Bash-koden og formateringen
just format       # Formater Bash-filene
just pre-commit   # Kjør også testene for GitHub-innstillingsverktøyet
```

`just pre-commit` krever også [mise](https://mise.jdx.dev/). Testene simulerer apper, innlogging og GitHub-kall, så de åpner ikke apper eller endrer GitHub-innstillinger. GitHub Actions kjører Bash-sjekkene på hver pull request.

## Henvendelser

Prosjektet vedlikeholdes av [@ejgal](https://github.com/ejgal). Spørsmål, feil og ønsker kan meldes som [issues](https://github.com/navikt/takeoff/issues). Se [CONTRIBUTING.md](CONTRIBUTING.md) hvis du vil bidra.
