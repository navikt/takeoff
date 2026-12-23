# Bidra

Bidrag er velkomne, både fra Nav-ansatte og andre.

- **Feil og ønsker:** Opprett et [issue](https://github.com/navikt/flight-takeoff/issues).
- **Endringer:** Send en pull request. Hold den liten og beskriv hva den løser.

Når du endrer skriptet:

- Legg til en sjekk i `test/test.sh` for ny eller endret oppførsel.
- Skriv for bash 3.2, som følger med macOS. Det betyr blant annet ingen `mapfile`, assosiative arrays eller `${var,,}`.
- Nye steg skal hoppes over når de ikke er satt opp, og feil skal samles i `fail` i stedet for å stoppe skriptet.

Sikkerhetshull meldes ikke som issue. Bruk «Report a vulnerability» under fanen Security i repoet.
