[English](README.md) | [简体中文](README.zh-CN.md) | [Español](README.es.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | **Italiano** | [Português](README.pt-BR.md)

# windows-agent-skills

**Rendi gli agenti di programmazione davvero capaci su Windows nativo.** Sei Agent Skills, più script di supporto che girano su Windows PowerShell 5.1, già presente su ogni macchina Windows 10 e 11. Coprono la shell, la codifica dei caratteri, i percorsi e i lock sui file, la configurazione dell'ambiente di sviluppo senza diritti di amministratore, l'ispezione del sistema in sola lettura e il porting dei repository su Windows. Funzionano con Claude Code, Codex, Cursor, OpenCode, Gemini CLI e qualsiasi altro agente che legga `SKILL.md`.

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/vladtarrow/windows-agent-skills/actions/workflows/ci.yml/badge.svg)](https://github.com/vladtarrow/windows-agent-skills/actions/workflows/ci.yml)

![Output di doctor.ps1 su una macchina Windows 10: execution policy Restricted, code page 1251/866, bash che punta a WSL, python3 che è l'alias dello Store, git autocrlf=true, Node 18 a fine vita](docs/demo-doctor.svg)

*Un'esecuzione reale di `doctor.ps1`, in sola lettura, su una macchina Windows 10 22H2 senza diritti di amministratore e con locale ru-RU (testo grezzo: [docs/demo-doctor.txt](docs/demo-doctor.txt)). Ogni WARN è una trappola in cui un agente cade su quella macchina.*

Gli agenti imparano soprattutto da trascrizioni Linux e macOS, e si vede. Concatenano i comandi con `&&` in Windows PowerShell 5.1, chiamano `python3` e si ritrovano lo stub del Microsoft Store, vanno in crash con `UnicodeEncodeError: 'charmap' codec`, creano file impossibili da eliminare chiamati `nul` e scrivono script npm che funzionano solo in Git Bash. Il 2026-11-29 la ricerca di GitHub trovava 6,470 issue con "Windows" nel titolo in anthropics/claude-code e 8,517 in openai/codex. Ogni errore trattato qui è stato prima riprodotto su una vera macchina Windows, e la correzione è una regola o uno script testato.

## Avvio rapido

Qualsiasi agente, tramite la [CLI `skills`](https://github.com/vercel-labs/skills) (richiede Node.js 22.20 o successivo):

```powershell
npx.cmd skills add vladtarrow/windows-agent-skills
```

```bash
npx skills add vladtarrow/windows-agent-skills
```

Su Windows, `npx.cmd` funziona anche dove la execution policy blocca `npx.ps1`. Aggiungi `--skill windows-shell` per installare una sola skill, oppure `-g` per installarle per il tuo utente anziché per il progetto corrente.

Plugin per Claude Code, all'interno di una sessione di Claude Code:

```text
/plugin marketplace add vladtarrow/windows-agent-skills
/plugin install windows-agent-skills@windows-agent-skills
```

## GitHub Action

Analizza un repository alla ricerca di presupposti solo POSIX a ogni push o pull request. Ogni risultato compare come annotazione sul file e sulla riga:

```yaml
- uses: actions/checkout@v7
- uses: vladtarrow/windows-agent-skills@v0.1.1
  with:
    path: .
    fail-on: error   # none (default), error, warn or info
```

L'action esegue `Find-PosixAssumptions.ps1` con PowerShell 7 su runner Ubuntu e Windows. Imposta gli output `errors`, `warnings`, `notices` e `total` e scrive una tabella nel riepilogo del job. Usa `exclude: fixtures,examples` per saltare altre cartelle.

## Funzionalità

| Skill | Cosa ottiene l'agente |
|---|---|
| [`windows-shell`](skills/windows-shell/SKILL.md) | Regole per Windows PowerShell 5.1 e 7, cmd.exe e Git Bash: concatenare comandi senza `&&`, quoting, `$LASTEXITCODE`, stderr, alias che sembrano comandi Unix, conversione dei percorsi MSYS. Una tabella di traduzione bash/PowerShell/cmd di 70 righe in cui ogni cella viene eseguita dai test. `Invoke-Native.ps1` passa intatti su 5.1 gli argomenti che contengono virgolette. |
| [`windows-encoding`](skills/windows-encoding/SKILL.md) | UTF-8 dall'inizio alla fine per la sessione corrente, senza modifiche al sistema: code page della console, `$OutputEncoding`, `PYTHONUTF8`, BOM e le codifiche predefinite dei file nei cmdlet di 5.1 (ANSI, UTF-16LE, BOM-UTF-8). Script per segnalare, rilevare e convertire. |
| [`windows-paths-files`](skills/windows-paths-files/SKILL.md) | Lock ("being used by another process") e quale processo li detiene (Restart Manager, senza admin), eliminazione sicura di alberi di directory (file di sola lettura, junction, percorsi oltre i 260 caratteri, file `nul`), nomi riservati, collisioni tra maiuscole e minuscole, link simbolici senza admin. |
| [`windows-dev-setup`](skills/windows-dev-setup/SKILL.md) | Un `doctor.ps1` in sola lettura, installazioni senza admin (winget `--scope user`, scoop), modifiche al PATH senza il troncamento di `setx`, `py` contro `python3`, venv senza attivazione, shim `.cmd` di npm e `spawn` `ENOENT`/`EINVAL`, execution policy. |
| [`windows-system-readonly`](skills/windows-system-readonly/SKILL.md) | Servizi, attività pianificate, registri eventi (con gli ID evento più comuni), processi proprietari delle porte, software installato (mai `Win32_Product`), dischi, riavvii in sospeso e un'istantanea con un solo comando. Sola lettura; qualsiasi modifica richiede l'approvazione dell'utente. |
| [`port-to-windows`](skills/port-to-windows/SKILL.md) | `Find-PosixAssumptions.ps1` analizza un repository alla ricerca di ciò che si rompe su Windows, come `rm -rf` negli script npm, `import fcntl`, `new URL(import.meta.url).pathname`, `aux.js`, file `.sh` con CRLF e CI senza Windows, e per ciascun problema indica file:riga e una correzione. Template per `.gitattributes` e per un job CI `windows-latest`. |

![Output di Find-PosixAssumptions.ps1: errori per rm -rf, NODE_ENV=production, apici singoli e & negli script npm, aux.md, a:b.md, README.md contro readme.md, script di shell con CRLF, pathname di URL](docs/demo-scan.svg)

*Una scansione reale di una copia git di [tests/fixtures/posix-repo](tests/fixtures/posix-repo), un esempio volutamente non portabile, con in più uno script con CRLF, un file batch e voci di indice che non possono esistere su un disco Windows (`docs/aux.md`, `notes/a:b.md`, `readme.md`, un link simbolico), aggiunti come fa `tests/port.Tests.ps1`: 16 errori, 8 avvisi e 4 segnalazioni informative. L'immagine è un estratto; l'[output completo](docs/demo-scan.txt) si trova nel repository.*

I numeri, tutti contati in questo repository: 6 skill, 17 script di supporto, 63 voci di insidie note e 189 test. Su Windows PowerShell 5.1 con Windows 10, 180 test passano e 9 vengono saltati di proposito (solo PowerShell 7 o Linux, oppure contrassegnati come non eseguibili).

## Come funziona

- Ogni skill è una cartella nel formato [Agent Skills](https://agentskills.io/specification): un breve `SKILL.md` con le regole (54–95 righe), `references/gotchas.md` con il testo esatto dell'errore, la causa, la correzione e dove ciascun caso è stato misurato, e `scripts/` con gli script di supporto.
- All'inizio un agente carica solo i nomi e le descrizioni delle skill. Quando un'attività corrisponde, per esempio un `UnicodeEncodeError` o la richiesta di portare un repository, legge il relativo `SKILL.md` e apre il file di riferimento solo quando gli servono i dettagli.
- Gli script di supporto sono semplice PowerShell. Sono solo ASCII, perché 5.1 interpreta male l'UTF-8 senza BOM, e non richiedono moduli, diritti di amministratore né rete. Stampano testo pensato per gli agenti e supportano `-Json` dove utile.
- `tests/run-tests.ps1` (semplice PowerShell, senza Pester) esegue ogni script, ogni snippet eseguibile nelle skill, ogni cella della tabella di traduzione in bash, PowerShell e cmd, e verifica anche i fatti dichiarati, per esempio che `setx` tronca a 1024 caratteri (controllato su una variabile usa e getta). La CI esegue la suite su Windows PowerShell 5.1 e PowerShell 7 su `windows-latest`, esegue i test multipiattaforma su Ubuntu e controlla che `npx skills add` rilevi tutte e sei le skill.
- Niente parte da solo: non ci sono hook né server MCP. È l'agente a decidere quando leggere una skill o eseguire uno script.

## Confronto con le alternative

Le stelle sono state verificate il 2026-11-30. Questi progetti fanno bene il loro lavoro, e alcuni risolvono un problema diverso:

| Progetto | Ambito | In cosa si differenzia questo repository |
|---|---|---|
| [microsoft/win-dev-skills](https://github.com/microsoft/win-dev-skills) (521★) | Sviluppo di app Windows: WinUI 3, pacchettizzazione con WinApp CLI/MSIX, WinDbg | Insegna agli agenti a creare app Windows; questo repository insegna loro a lavorare nella shell e nella toolchain di Windows. I due si completano a vicenda. |
| [Misaka-Mikoto-Tech/agent-skills](https://github.com/Misaka-Mikoto-Tech/agent-skills) (294★) | Una raccolta personale di skill che include `powershell-safe-invocation` per PowerShell 7+ | Qui sei skill dedicate a Windows puntano a Windows PowerShell 5.1 preinstallato e sono testate su 5.1 e 7. |
| [agent-shells/powershell-skills](https://github.com/agent-shells/powershell-skills) (9★) | Una skill per l'esecuzione di comandi PowerShell con installer npm, un corpus di errori e cmdlet di sola lettura in allowlist, testata su 5.1 e 7 | Approfondisce l'esecuzione di PowerShell; questo repository aggiunge cmd e Git Bash, codifica, lock e percorsi, configurazione dell'ambiente di sviluppo, ispezione del sistema e porting dei repository. |
| [GuanKr/pwsh-pitfalls](https://github.com/GuanKr/pwsh-pitfalls) (3★) | Una skill di sola conoscenza sulle trappole di PowerShell, misurate su PowerShell 7, volutamente senza script | Questo repository include script e testa ogni snippet, soprattutto su 5.1. |
| [aryannaio/im-on-windows-agent-skill](https://github.com/aryannaio/im-on-windows-agent-skill) (1★) | Una skill più uno script di supporto in Python che impedisce agli agenti di confondere percorsi PowerShell, Bash, WSL e Windows | Gli script di supporto qui richiedono solo il PowerShell incluso in Windows, senza Python. |

Se ti servono solo protezioni per l'esecuzione di PowerShell, agent-shells/powershell-skills è mirato e ben testato. Se sviluppi app WinUI, usa il pacchetto di Microsoft.

## FAQ

**Qualcosa esce dalla mia macchina?** No. Non c'è telemetria e gli script non effettuano chiamate di rete. `doctor.ps1` sostituisce i nomi utente con `<user>` e il percorso del tuo profilo con `~`, quindi il suo output si può incollare in una issue senza rischi.

**Un agente modificherà il mio sistema con queste skill?** Le skill indicano agli agenti di chiedere prima di installare software, modificare il PATH, la execution policy, il registro o la configurazione globale di git, arrestare servizi o processi, oppure attivare UAC. La maggior parte degli script è in sola lettura. I tre che scrivono (`Remove-PathSafe.ps1`, `Convert-ToUtf8.ps1`, `Add-UserPath.ps1`) agiscono solo su ciò che passi loro e supportano `-WhatIf`.

**Perché Windows PowerShell 5.1 e non PowerShell 7?** 5.1 è presente su ogni macchina Windows 10/11 ed è quello che avvia la maggior parte degli strumenti PowerShell degli agenti (`powershell.exe`). Tutto funziona anche su PowerShell 7, e la CI li testa entrambi. Le skill spiegano dove differiscono, per esempio `&&`, il passaggio degli argomenti ai programmi nativi e le codifiche dei file.

**Servono i diritti di amministratore?** No. Tutto è stato sviluppato e testato con un account senza privilegi di amministratore.

**Sostituisce WSL?** No. Quando un progetto ha davvero bisogno di Linux, usa WSL. Queste skill fanno funzionare Windows nativo quando dovrebbe.

**Limiti.** Lo scanner usa euristiche, quindi leggi ogni segnalazione prima di modificare il codice. I messaggi di errore cambiano in base alla lingua di Windows, per cui le skill confrontano ID di errore e codici di uscita, non il testo. Le esecuzioni locali hanno coperto Windows 10 22H2. La CI copre Windows Server tramite l'immagine `windows-latest` di GitHub. Windows 11 non è ancora stato testato.

## Contribuire

Le issue con un errore Windows riproducibile (il comando esatto, l'output esatto, la versione di Windows e la shell) sono il contributo più utile. Per eseguire i test:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-tests.ps1
```

Consulta [CONTRIBUTING.md](CONTRIBUTING.md) per le regole: script solo ASCII, compatibilità con 5.1 e un test per ogni affermazione.

## Licenza

[MIT](LICENSE) © 2026 Vladyslav Tarasenko

## Riconoscimenti

- La [specifica Agent Skills](https://agentskills.io/specification) e la [CLI `skills`](https://github.com/vercel-labs/skills) di Vercel Labs.
- Il [formato del marketplace dei plugin](https://code.claude.com/docs/en/plugins/marketplace-reference.md) di Claude Code.
- I progetti della tabella di confronto, in particolare agent-shells/powershell-skills e GuanKr/pwsh-pitfalls, per aver dimostrato che gli agenti hanno bisogno di indicazioni specifiche per Windows.
- La documentazione Microsoft su PowerShell, Restart Manager e gli ID evento di Windows, e la documentazione di Node.js e Python citata nei file delle insidie note.
