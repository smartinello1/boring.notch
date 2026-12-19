# Agenti nel notch: design

Data: 2026-12-19 · Branch: `feature/agents-notch` · Fork di Boring Notch (`smartinello1/boring.notch`)

## Perché

Lasciare lavorare gli agenti (sessioni di Claude Code, Antigravity) e la CI (GitHub Actions) mentre si fa altro,
e accorgersi subito, guardando il notch, di cosa sta succedendo, di cosa ha finito e di cosa richiede attenzione,
senza dover controllare finestre e tab del browser. Tutte le funzioni esistenti di Boring Notch (musica,
calendario, shelf, HUD) restano.

## Obiettivi

- Mostrare in tempo reale lo stato delle sessioni di **Claude Code** (terminale e tab Code dell'app desktop).
- Mostrare lo stato delle sessioni di **Antigravity**, nei limiti di ciò che i suoi hook espongono.
- Mostrare le **GitHub Actions** in corso e appena concluse nei repo seguiti.
- A notch chiuso, informazioni sempre visibili e compatte; a notch aperto, una tab con il dettaglio.

## Non obiettivi

- Le chat di claude.ai (web o tab Chat): non c'è un modo pulito per leggerle.
- Leggere le notifiche di sistema di macOS.
- Vedere le sessioni di un Mac da un altro Mac: ogni Mac mostra solo le proprie sessioni (le Actions arrivano
  da GitHub e si vedono da ovunque).
- Agire sugli agenti dal notch (approvare permessi, fermare sessioni, rilanciare run).
- Distribuzione notarizzata.

## Anti-obiettivi (sarebbe un fallimento anche se funziona)

- Rallentare Claude Code o Antigravity: gli hook non devono mai bloccare l'agente in modo percepibile,
  anche con l'app chiusa.
- Coprire i menu delle app nella barra in alto o togliere spazio alla musica.
- Rumore: run dei bot, notifiche per cose che non richiedono niente.
- Rendere difficile riallinearsi con il progetto originale (modifiche sparse nei file esistenti).

## Vincoli

- L'app gira in **sandbox** (`boringNotch/boringNotch.entitlements`): può ricevere connessioni di rete
  (`network.server`) e farne (`network.client`), ma non leggere o scrivere file fuori dal proprio container.
  Quindi non può leggere `~/.claude`, eseguire `gh` o modificare `~/.claude/settings.json`.
- A notch chiuso lo spazio sono solo le due "ali" ai lati della fotocamera.
- Target macOS 14.0, Swift/SwiftUI, nessuna nuova dipendenza esterna necessaria.

## Approcci considerati (canale hook → app)

| | Approccio | Pro | Contro |
|---|---|---|---|
| **A (scelto)** | Server HTTP locale nell'app su `127.0.0.1`; gli hook fanno `curl` con il JSON dell'evento | Stesso meccanismo per Claude e Antigravity, già permesso dalla sandbox, testabile a mano con `curl`, facile da replicare su altri Mac | Con l'app chiusa gli eventi si perdono (lo stato si riallinea al primo evento successivo) |
| B | Gli hook scrivono file in una cartella osservata dall'app | Eventi conservati ad app chiusa | Cartella obbligata dentro il container della sandbox, pulizia file, più lento |
| C | Leggere i transcript di Claude Code in `~/.claude/projects/` | Nessun hook | Formato non documentato, nessun segnale affidabile di "ti aspetta", non copre Antigravity, serve un permesso extra |

L'utente ha scelto **A**.

## Decisioni dell'utente

- Fork di Boring Notch, mantenendo tutte le funzioni esistenti.
- Notch chiuso: **musica a sinistra**, a destra **un'icona dinamica per ogni sessione Claude/Antigravity e
  per ogni Action**, sempre visibili finché sono attive.
- Indicatore che riflette cosa sta facendo la sessione (pensa, scrive codice, esegue comandi…).
- **Avviso temporaneo** a ogni cambio di stato rilevante + **pallino** persistente per ciò che richiede attenzione.
- Repo GitHub configurabili **sia dalle impostazioni sia dal notch**.
- Contenuto della tab Agenti come da mockup sotto (approvato).
- Canale: server locale (A).

## Design

### Modello

Un'unica lista di **attività** osservate, ognuna con:

- `source`: `claudeCode` | `antigravity` | `githubActions`
- `id`: `session_id` (Claude) / `conversationId` (Antigravity) / run id (GitHub)
- `title`: nome della cartella del progetto (ultimo componente di `cwd`); per le Actions `repo · workflow · branch`.
  Se due sessioni hanno lo stesso nome si aggiunge un suffisso.
- `state`: `thinking` | `writingCode` | `runningCommand` | `reading` | `searchingWeb` | `subagent` | `waiting`
  | `finished` | `failed` | `stale` (per le Actions: `queued` | `running` | `succeeded` | `failed` | `cancelled`)
- `detail`: ultimo file o comando toccato, o messaggio di notifica
- `startedAt`, `updatedAt`, `needsAttention` (bool, guida il pallino), `seenAt`

La logica evento → stato è una funzione pura (riduttore), testabile senza UI.

### Server locale

- Ascolta solo su `127.0.0.1`, porta predefinita **47474**, modificabile nelle impostazioni.
  Implementato con `Network.framework` (`NWListener`), senza dipendenze.
- Endpoint: `POST /claude` e `POST /antigravity`. Il corpo è **il JSON nativo** che l'hook riceve su stdin,
  inoltrato così com'è: l'app fa il parsing dei formati di ciascuno strumento, gli hook restano una riga di shell.
- Header opzionale `X-Git-Remote` con l'URL del remote `origin` della cartella, usato per seguire in automatico
  le Actions del repo (vedi sotto).
- Risponde subito `204` e rifiuta connessioni non loopback. Nessuna autenticazione (strumento personale).
- `GET /health` per verifiche.

### Hook di Claude Code

In `~/.claude/settings.json`, per gli eventi `SessionStart`, `UserPromptSubmit`, `PreToolUse`, `PostToolUse`,
`Notification`, `Stop`, `SessionEnd`, lo stesso comando:

```sh
curl -s -m 1 -o /dev/null -X POST http://127.0.0.1:47474/claude \
  -H 'Content-Type: application/json' \
  -H "X-Git-Remote: $(git -C "$CLAUDE_PROJECT_DIR" remote get-url origin 2>/dev/null)" \
  --data-binary @-
```

`-m 1` garantisce che, con l'app chiusa, l'hook non rallenti Claude (connessione rifiutata in millisecondi).

Mappatura (campi del payload di Claude Code: `session_id`, `cwd`, `hook_event_name`, `tool_name`, `tool_input`,
`message`):

| Evento | Stato |
|---|---|
| `SessionStart` | crea l'attività, nessuna icona finché non arriva un prompt |
| `UserPromptSubmit` | `thinking` |
| `PreToolUse` `Edit`/`Write`/`MultiEdit`/`NotebookEdit` | `writingCode`, detail = nome file |
| `PreToolUse` `Bash` | `runningCommand`, detail = comando (troncato) |
| `PreToolUse` `Read`/`Grep`/`Glob` | `reading` |
| `PreToolUse` `WebSearch`/`WebFetch` | `searchingWeb` |
| `PreToolUse` `Task`/`Agent` | `subagent` |
| `PreToolUse` altro | `thinking` |
| `PostToolUse` | `thinking` |
| `Notification` | `waiting`, `needsAttention = true`, detail = messaggio — **ignorato se la sessione è già `finished`** (Claude manda una notifica anche quando resta inattivo dopo aver finito) |
| `Stop` | `finished` + avviso |
| `SessionEnd` | rimuove l'attività |

Qualsiasi evento successivo a `waiting` azzera `needsAttention` (l'utente ha risposto).
Se una sessione "al lavoro" non manda eventi per **10 minuti** (es. interrotta con Ctrl+C, che non genera `Stop`)
diventa `stale` (grigia). Le sessioni `finished`/`stale` spariscono dopo **30 minuti**.

### Hook di Antigravity

In `~/.gemini/config/hooks.json` (globale), stesso `curl` verso `/antigravity` (senza `X-Git-Remote`: per Antigravity niente auto-follow dei repo) per `SessionStart`,
`PreInvocation`, `PreToolUse`, `PostToolUse`, `Stop`. Campi: `conversationId`, `cwd`, `hookEventName`,
`toolCall.name`, `toolCall.args`, `terminationReason`, `fullyIdle`.

| Evento | Stato |
|---|---|
| `PreInvocation` | `thinking` |
| `PreToolUse` `write_file`/`edit_file` | `writingCode` |
| `PreToolUse` `run_command` | `runningCommand` |
| `PreToolUse` `read_file` | `reading` |
| `PreToolUse` `search_web` | `searchingWeb` |
| `PostToolUse` | `thinking` (un eventuale `error` va in detail, non cambia lo stato) |
| `Stop` con `terminationReason` = `ERROR` | `failed`, `needsAttention = true` |
| `Stop` con `USER_CANCELED` | rimuove l'attività |
| `Stop` altro | `finished` + avviso |

Limite: Antigravity **non ha un evento "ti aspetta"**, quindi per le sue sessioni lo stato `waiting` non esiste.
Gli hook di Antigravity sono stati segnalati come inaffidabili in alcune versioni: vanno verificati sul Mac
dell'utente prima di considerarli parte dell'MVP.

### GitHub Actions

- **Autenticazione: "Accedi con GitHub"** (richiesto dall'utente nell'MVP) con il **device flow**:
  l'app mostra un codice breve e apre `github.com/login/device`; l'utente incolla il codice e autorizza;
  l'app interroga `POST https://github.com/login/oauth/access_token` finché riceve il token.
  - Si usa una **GitHub App** (non una OAuth App) registrata una volta sull'account dell'utente, con
    "Enable Device Flow" attivo e permessi di **sola lettura** "Actions" e "Metadata". Motivo: una OAuth App
    per i repo privati richiederebbe lo scope `repo`, cioè accesso completo in scrittura. Il client ID della
    GitHub App è pubblico e va nel codice/configurazione; nessun client secret.
  - L'app va **installata** sugli account/organizzazioni dei repo da seguire (i token utente di una GitHub App
    vedono solo i repo dove è installata). La tab mostra un link "Installa su altri repo" se un repo seguito
    risponde 404/403.
  - I token utente scadono (8 ore) e si rinnovano con il refresh token (6 mesi): il poller rinnova in automatico;
    se il refresh fallisce torna lo stato "Accedi con GitHub".
  - Token e refresh token salvati nel **Portachiavi**. "Esci" nelle impostazioni li cancella.
  - **Riserva**: campo "Token personale" nelle impostazioni avanzate, per chi preferisce incollare un token.
  - La sandbox non permette di riusare il login di `gh`.
  - La registrazione della GitHub App la fa l'utente (guidata nel piano); il builder non crea account o app.
- **Utente**: `GET /user` all'avvio per conoscere il login.
- **Repo seguiti**: lista persistente (Defaults), modificabile da impostazioni e dal pulsante "+ repo" nella tab.
  In più, i repo ricavati da `X-Git-Remote` delle sessioni Claude sono seguiti **in automatico per 4 ore**
  dall'ultimo evento della sessione (solo remote `github.com`).
- **Polling**: `GET /repos/{owner}/{repo}/actions/runs?actor={login}&per_page=10` per repo, con `If-None-Match`
  (le risposte 304 non consumano quota). Ogni **15 s** se c'è almeno una run attiva, altrimenti ogni **60 s**.
  Solo run avviate dall'utente (`actor`).
- **Stati**: `queued`/`in_progress` → icona che gira; conclusa → avviso, verde (`success`) o rossa
  (`failure`/`timed_out`) con `needsAttention`; l'icona resta 10 s dopo l'avviso e poi esce dal notch chiuso.
  Nella tab le run concluse restano 30 minuti.
- Errori di rete, login scaduto o repo non accessibile: messaggio nella sezione GitHub della tab, nessun avviso.

### Notch chiuso

```
 [🎵 copertina]  ╭───[ notch ]───╮  [✳︎~] [✳︎✎] [⚙︎⟳]•
```

- **Sinistra**: musica come oggi.
- **Destra**: un'icona per ogni attività attiva (sessioni in un qualsiasi stato di lavoro, `waiting`,
  Actions in corso), in ordine di inizio. **Massimo 3**, poi `+N`.
  - Sessione: icona dello strumento con animazione per stato (respiro lento = pensa, matita = scrive codice,
    terminale = comando, lente = legge, globo = web); arancione = `waiting`; grigia = `stale`.
  - Action: icona che ruota; verde/rossa alla conclusione.
- **Pallino** all'estremità destra: arancione se c'è qualcosa in `waiting`, rosso se c'è qualcosa `failed`
  (il rosso vince). Si spegne quando l'utente apre la tab Agenti (le attività visibili diventano viste);
  `waiting` si spegne anche da solo quando la sessione riprende.
- Senza attività: il lato destro torna al visualizer della musica.
- Senza musica ma con attività: a sinistra ciò che Boring Notch mostrerebbe normalmente (faccina o niente),
  a destra le icone.
- La larghezza delle ali non deve superare quella che usa oggi la live activity della musica.

### Avviso

Su `finished`, `failed`, `waiting` e Action concluse: per **3 secondi** sotto il notch una riga
"icona · titolo · stato" (es. "✳︎ boring.notch · ha finito"), riusando il meccanismo `sneakPeek`
di `BoringViewCoordinator` con un nuovo tipo. Più eventi ravvicinati vanno in coda, non si sovrappongono.

### Tab Agenti (notch aperto)

Terza tab accanto a Home e Shelf.

```
 Home   Shelf   Agenti
 ─────────────────────────────────────────────
 SESSIONI
 ✳︎ boring.notch      scrive codice · ContentView.swift   4m
 ✳︎ api-server        ti aspetta · permesso per Bash      1m  🟠
 ◆ sito (Antigravity) ha finito                          12m
 ─────────────────────────────────────────────
 GITHUB ACTIONS                                     [+ repo]
 ⟳ boring.notch · build · main                       2m
 ✗ api-server · tests · feat/login                  fallita 🔴
```

- Clic su una sessione: porta in primo piano l'app in cui gira (terminale, Claude, Antigravity). Best effort:
  non si garantisce la scheda precisa.
- Clic su una Action: apre la run nel browser. Tasto destro: "Smetti di seguire il repo".
- "+ repo": campo `owner/repo` con validazione via API.
- Stato vuoto: breve testo con il link alle impostazioni per configurare hook e token.

### Impostazioni

Nuova sezione "Agenti" nella finestra impostazioni esistente:

- Attiva/disattiva ciascuna sorgente (Claude Code, Antigravity, GitHub).
- Porta del server e stato (in ascolto / errore porta occupata).
- Blocchi di configurazione hook per Claude Code e Antigravity, con pulsante "Copia".
- GitHub: pulsante "Accedi con GitHub" / "Esci", login rilevato; token personale come riserva nelle avanzate.
- Lista repo seguiti con aggiungi/rimuovi.
- Durata avviso e numero massimo di icone (default 3 s e 3).

### Organizzazione del codice

Tutto il nuovo codice in una cartella dedicata `boringNotch/agents/` (modello, riduttore, server, poller
GitHub, viste). Le modifiche ai file esistenti si limitano ai punti di aggancio: nuovo caso in `NotchViews`
(`enums/generic.swift`), nuova voce in `tabs` (`components/Tabs/TabSelectionView.swift`), ramo nello switch e
nella live activity di `ContentView.swift`, nuovo tipo di `sneakPeek` in `BoringViewCoordinator.swift`, sezione
in `SettingsView.swift`. Così il fork si riallinea con `upstream` con pochi conflitti.

### Test

- Test unitari del riduttore (eventi Claude, Antigravity, risposte GitHub → stato), incluse le regole
  `Notification` dopo `Stop`, `stale`, scadenze, auto-follow dei repo.
- Test del parsing dei payload con JSON di esempio salvati come fixture.
- Prova manuale del server con `curl` e verifica end-to-end con una vera sessione di Claude Code.

## Lasciato al builder

- Disegno preciso di icone e animazioni (SF Symbols dove possibile), entro i vincoli di spazio sopra.
- Come attivare l'app giusta al clic (bundle id dell'app padre del terminale, ecc.).
- Struttura interna del server HTTP minimo e gestione delle connessioni.
- Se creare un target di test nuovo (il progetto oggi non ne ha).

## Dopo l'MVP

- Pulsante "Installa hook" che scrive le configurazioni tramite il processo di supporto non in sandbox
  (`BoringNotchXPCHelper`).
