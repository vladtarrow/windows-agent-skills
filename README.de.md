[English](README.md) | [简体中文](README.zh-CN.md) | [Español](README.es.md) | **Deutsch** | [Français](README.fr.md) | [Italiano](README.it.md) | [Português](README.pt-BR.md)

# windows-agent-skills

**Coding-Agents fit für natives Windows machen.** Sechs Agent Skills sowie Hilfsskripte, die unter Windows PowerShell 5.1 laufen, das auf jedem Rechner mit Windows 10 und 11 bereits vorhanden ist. Sie decken die Shell, Kodierung, Pfade und Dateisperren, die Einrichtung der Entwicklungsumgebung ohne Administratorrechte, die schreibgeschützte Systeminspektion und die Portierung von Repositories auf Windows ab. Sie funktionieren mit Claude Code, Codex, Cursor, OpenCode, Gemini CLI und jedem anderen Agent, der `SKILL.md` liest.

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/vladtarrow/windows-agent-skills/actions/workflows/ci.yml/badge.svg)](https://github.com/vladtarrow/windows-agent-skills/actions/workflows/ci.yml)

![Ausgabe von doctor.ps1 auf einem Windows-10-Rechner: Ausführungsrichtlinie Restricted, Codepages 1251/866, bash wird zu WSL aufgelöst, python3 ist der Store-Alias, git autocrlf=true, Node 18 am Ende des Supportzeitraums](docs/demo-doctor.svg)

*Ein echter Lauf des schreibgeschützten `doctor.ps1` auf einem Windows-10-22H2-Rechner ohne Administratorrechte mit dem Gebietsschema ru-RU (Rohtext: [docs/demo-doctor.txt](docs/demo-doctor.txt)). Jede WARN-Meldung ist eine Falle, in die ein Agent auf diesem Rechner tappt.*

Agents lernen überwiegend aus Linux- und macOS-Transkripten, und das merkt man. Sie verketten Befehle mit `&&` in Windows PowerShell 5.1, rufen `python3` auf und landen beim Microsoft-Store-Platzhalter, stürzen mit `UnicodeEncodeError: 'charmap' codec` ab, erzeugen nicht löschbare Dateien namens `nul` und schreiben npm-Skripte, die nur in Git Bash funktionieren. Am 2026-11-29 fand die GitHub-Suche 6,470 Issues mit „Windows“ im Titel in anthropics/claude-code und 8,517 in openai/codex. Jeder hier behandelte Fehler wurde zunächst auf einem echten Windows-Rechner reproduziert, und die Lösung ist eine getestete Regel oder ein getestetes Skript.

## Schnellstart

Für jeden Agent, über die [`skills` CLI](https://github.com/vercel-labs/skills) (erfordert Node.js 22.20 oder neuer):

```powershell
npx.cmd skills add vladtarrow/windows-agent-skills
```

```bash
npx skills add vladtarrow/windows-agent-skills
```

Unter Windows funktioniert `npx.cmd` auch dort, wo die Ausführungsrichtlinie `npx.ps1` blockiert. Mit `--skill windows-shell` wird ein einzelner Skill installiert, mit `-g` die Installation für den eigenen Benutzer statt für das aktuelle Projekt.

Als Claude-Code-Plugin, innerhalb einer Claude-Code-Sitzung:

```text
/plugin marketplace add vladtarrow/windows-agent-skills
/plugin install windows-agent-skills@windows-agent-skills
```

## GitHub Action

Prüft ein Repository bei jedem Push oder Pull Request auf reine POSIX-Annahmen. Jeder Fund erscheint als Annotation an Datei und Zeile:

```yaml
- uses: actions/checkout@v7
- uses: vladtarrow/windows-agent-skills@v0.1.1
  with:
    path: .
    fail-on: error   # none (default), error, warn or info
```

Die Action führt `Find-PosixAssumptions.ps1` mit PowerShell 7 auf Ubuntu- und Windows-Runnern aus. Sie setzt die Outputs `errors`, `warnings`, `notices` und `total` und schreibt eine Tabelle in die Job-Zusammenfassung. Mit `exclude: fixtures,examples` lassen sich weitere Ordner überspringen.

## Funktionen

| Skill | Was der Agent bekommt |
|---|---|
| [`windows-shell`](skills/windows-shell/SKILL.md) | Regeln für Windows PowerShell 5.1 und 7, cmd.exe und Git Bash: Verkettung ohne `&&`, Quoting, `$LASTEXITCODE`, stderr, Aliase, die wie Unix-Befehle aussehen, MSYS-Pfadkonvertierung. Eine Übersetzungstabelle bash/PowerShell/cmd mit 70 Zeilen, in der jede Zelle von den Tests ausgeführt wird. `Invoke-Native.ps1` übergibt Argumente mit eingebetteten Anführungszeichen unter 5.1 unverändert. |
| [`windows-encoding`](skills/windows-encoding/SKILL.md) | Durchgängig UTF-8 für die aktuelle Sitzung, ohne Systemänderungen: Konsolen-Codepages, `$OutputEncoding`, `PYTHONUTF8`, BOMs und die Datei-Standardkodierungen der 5.1-Cmdlets (ANSI, UTF-16LE, BOM-UTF-8). Skripte zum Anzeigen, Erkennen und Konvertieren. |
| [`windows-paths-files`](skills/windows-paths-files/SKILL.md) | Sperren („being used by another process“) und welcher Prozess sie hält (Restart Manager, ohne Administratorrechte), sicheres Löschen von Verzeichnisbäumen (schreibgeschützte Dateien, Junctions, Pfade über 260 Zeichen, `nul`-Dateien), reservierte Namen, Kollisionen bei Groß-/Kleinschreibung, symbolische Links ohne Administratorrechte. |
| [`windows-dev-setup`](skills/windows-dev-setup/SKILL.md) | Ein schreibgeschütztes `doctor.ps1`, Installationen ohne Administratorrechte (winget `--scope user`, scoop), PATH-Änderungen ohne Abschneiden durch `setx`, `py` versus `python3`, venvs ohne Aktivierung, npm-`.cmd`-Shims und `spawn` `ENOENT`/`EINVAL`, Ausführungsrichtlinie. |
| [`windows-system-readonly`](skills/windows-system-readonly/SKILL.md) | Dienste, geplante Aufgaben, Ereignisprotokolle (mit gängigen Ereignis-IDs), Port-Besitzer, installierte Software (niemals `Win32_Product`), Datenträger, ausstehende Neustarts und ein Snapshot mit einem einzigen Befehl. Schreibgeschützt; jede Änderung erfordert die Zustimmung des Benutzers. |
| [`port-to-windows`](skills/port-to-windows/SKILL.md) | `Find-PosixAssumptions.ps1` durchsucht ein Repository nach Dingen, die unter Windows nicht funktionieren, etwa `rm -rf` in npm-Skripten, `import fcntl`, `new URL(import.meta.url).pathname`, `aux.js`, `.sh`-Dateien mit CRLF und CI ohne Windows, und liefert für jeden Fund Datei:Zeile und eine Lösung. Vorlagen für `.gitattributes` und einen `windows-latest`-CI-Job. |

![Ausgabe von Find-PosixAssumptions.ps1: Fehler für rm -rf, NODE_ENV=production, einfache Anführungszeichen und & in npm-Skripten, aux.md, a:b.md, README.md vs. readme.md, Shell-Skript mit CRLF, URL pathname](docs/demo-scan.svg)

*Ein echter Scan einer Git-Kopie von [tests/fixtures/posix-repo](tests/fixtures/posix-repo), einem absichtlich nicht portablen Beispiel, ergänzt um ein Skript mit CRLF, eine Batchdatei und Indexeinträge, die auf einem Windows-Datenträger nicht existieren können (`docs/aux.md`, `notes/a:b.md`, `readme.md`, ein symbolischer Link), eingefügt auf dieselbe Weise wie in `tests/port.Tests.ps1`: 16 Fehler, 8 Warnungen und 4 Hinweise. Das Bild ist ein Ausschnitt; die [vollständige Ausgabe](docs/demo-scan.txt) liegt im Repository.*

Zahlen, alle in diesem Repository gezählt: 6 Skills, 17 Hilfsskripte, 63 Gotcha-Einträge und 189 Tests. Unter Windows PowerShell 5.1 auf Windows 10 bestehen 180 Tests, 9 werden planmäßig übersprungen (nur PowerShell 7 oder Linux, oder als nicht ausführbar markiert).

## Funktionsweise

- Jeder Skill ist ein Ordner im [Agent Skills](https://agentskills.io/specification)-Format: eine kurze `SKILL.md` mit Regeln (54–95 Zeilen), `references/gotchas.md` mit dem exakten Fehlertext, der Ursache, der Lösung und dem Ort, an dem jeder Fall gemessen wurde, sowie `scripts/` mit Hilfsskripten.
- Ein Agent lädt vorab nur die Namen und Beschreibungen der Skills. Passt eine Aufgabe, zum Beispiel ein `UnicodeEncodeError` oder die Bitte, ein Repository zu portieren, liest er die betreffende `SKILL.md` und öffnet die Referenzdatei nur, wenn er die Details braucht.
- Die Hilfsskripte sind reines PowerShell. Sie enthalten nur ASCII, weil 5.1 UTF-8 ohne BOM falsch liest, und benötigen weder Module noch Administratorrechte noch Netzwerkzugriff. Sie geben Text für Agents aus und unterstützen `-Json`, wo es sinnvoll ist.
- `tests/run-tests.ps1` (reines PowerShell, ohne Pester) führt jedes Skript aus, jedes ausführbare Snippet in den Skills, jede Zelle der Übersetzungstabelle in bash, PowerShell und cmd sowie die behaupteten Fakten selbst, zum Beispiel dass `setx` auf 1024 Zeichen kürzt (geprüft an einer Wegwerf-Variablen). Die CI führt die Suite unter Windows PowerShell 5.1 und PowerShell 7 auf `windows-latest` aus, führt die plattformübergreifenden Tests auf Ubuntu aus und prüft, dass `npx skills add` alle sechs Skills findet.
- Nichts läuft von selbst: Es gibt keine Hooks und keinen MCP-Server. Der Agent entscheidet, wann er einen Skill liest oder ein Skript ausführt.

## Vergleich mit Alternativen

Die Sterne wurden am 2026-11-30 geprüft. Diese Projekte sind gut in dem, was sie tun, und manche lösen ein anderes Problem:

| Projekt | Schwerpunkt | Unterschied zu diesem Repository |
|---|---|---|
| [microsoft/win-dev-skills](https://github.com/microsoft/win-dev-skills) (521★) | Entwicklung von Windows-Apps: WinUI 3, Paketierung mit WinApp CLI/MSIX, WinDbg | Es bringt Agents bei, Windows-Apps zu entwickeln; dieses Repository bringt ihnen bei, in der Windows-Shell und -Toolchain zu arbeiten. Beide ergänzen sich. |
| [Misaka-Mikoto-Tech/agent-skills](https://github.com/Misaka-Mikoto-Tech/agent-skills) (294★) | Eine persönliche Skill-Sammlung, die `powershell-safe-invocation` für PowerShell 7+ enthält | Hier zielen sechs Windows-Skills auf das vorinstallierte Windows PowerShell 5.1 und werden unter 5.1 und 7 getestet. |
| [agent-shells/powershell-skills](https://github.com/agent-shells/powershell-skills) (9★) | Ein Skill zum Ausführen von PowerShell-Befehlen mit npm-Installer, einem Fehlerkorpus und einer Allowlist schreibgeschützter Cmdlets, getestet unter 5.1 und 7 | Es geht beim Ausführen von PowerShell in die Tiefe; dieses Repository ergänzt cmd und Git Bash, Kodierung, Sperren und Pfade, die Einrichtung der Entwicklungsumgebung, Systeminspektion und Repository-Portierung. |
| [GuanKr/pwsh-pitfalls](https://github.com/GuanKr/pwsh-pitfalls) (3★) | Ein reiner Wissens-Skill mit PowerShell-Fallen, gemessen unter PowerShell 7, bewusst ohne Skripte | Dieses Repository liefert Skripte mit und testet jedes Snippet, hauptsächlich gegen 5.1. |
| [aryannaio/im-on-windows-agent-skill](https://github.com/aryannaio/im-on-windows-agent-skill) (1★) | Ein Skill plus ein Python-Hilfsprogramm, das Agents davon abhält, PowerShell-, Bash-, WSL- und Windows-Pfade zu vermischen | Die Hilfsskripte hier benötigen nur das mit Windows ausgelieferte PowerShell, ohne Python. |

Wer nur Leitplanken für die PowerShell-Ausführung braucht, ist mit agent-shells/powershell-skills gut bedient: fokussiert und gut getestet. Wer WinUI-Apps entwickelt, sollte das Paket von Microsoft verwenden.

## FAQ

**Verlässt irgendetwas meinen Rechner?** Nein. Es gibt keine Telemetrie, und die Skripte stellen keine Netzwerkverbindungen her. `doctor.ps1` ersetzt Benutzernamen durch `<user>` und den Profilpfad durch `~`, sodass die Ausgabe gefahrlos in ein Issue eingefügt werden kann.

**Verändert ein Agent damit mein System?** Die Skills weisen Agents an, nachzufragen, bevor sie Software installieren, PATH, die Ausführungsrichtlinie, die Registry oder die globale git-Konfiguration ändern, Dienste oder Prozesse beenden oder UAC auslösen. Die meisten Skripte sind schreibgeschützt. Die drei schreibenden (`Remove-PathSafe.ps1`, `Convert-ToUtf8.ps1`, `Add-UserPath.ps1`) wirken nur auf das, was ihnen übergeben wird, und unterstützen `-WhatIf`.

**Warum Windows PowerShell 5.1 und nicht PowerShell 7?** 5.1 ist auf jedem Rechner mit Windows 10/11 vorhanden und ist das, was die PowerShell-Tools der meisten Agents starten (`powershell.exe`). Alles läuft auch unter PowerShell 7, und die CI testet beide. Die Skills erklären, wo sie sich unterscheiden, zum Beispiel bei `&&`, der Übergabe von Argumenten an native Programme und Dateikodierungen.

**Brauche ich Administratorrechte?** Nein. Alles wurde unter einem Konto ohne Administratorrechte entwickelt und getestet.

**Ersetzt es WSL?** Nein. Wenn ein Projekt wirklich Linux braucht, ist WSL die richtige Wahl. Diese Skills sorgen dafür, dass natives Windows funktioniert, wo es funktionieren sollte.

**Grenzen.** Der Scanner arbeitet mit Heuristiken, daher sollte jeder Fund vor einer Codeänderung geprüft werden. Fehlermeldungen unterscheiden sich je nach Windows-Sprache, daher vergleichen die Skills Fehler-IDs und Exit-Codes statt Text. Lokale Läufe deckten Windows 10 22H2 ab. Die CI deckt Windows Server über das `windows-latest`-Image von GitHub ab. Windows 11 wurde noch nicht getestet.

## Mitwirken

Issues mit einem reproduzierbaren Windows-Fehler (der exakte Befehl, die exakte Ausgabe, Windows-Version und Shell) sind der nützlichste Beitrag. So werden die Tests ausgeführt:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-tests.ps1
```

Die Regeln stehen in [CONTRIBUTING.md](CONTRIBUTING.md): Skripte nur in ASCII, Kompatibilität mit 5.1 und ein Test für jede Behauptung.

## Lizenz

[MIT](LICENSE) © 2026 Vladyslav Tarasenko

## Danksagungen

- Die [Agent-Skills-Spezifikation](https://agentskills.io/specification) und die [`skills` CLI](https://github.com/vercel-labs/skills) von Vercel Labs.
- Das [Plugin-Marketplace-Format](https://code.claude.com/docs/en/plugins/marketplace-reference.md) von Claude Code.
- Die Projekte in der Vergleichstabelle, insbesondere agent-shells/powershell-skills und GuanKr/pwsh-pitfalls, weil sie gezeigt haben, dass Agents Windows-spezifische Anleitung brauchen.
- Die Microsoft-Dokumentation zu PowerShell, Restart Manager und Windows-Ereignis-IDs sowie die Node.js- und Python-Dokumentation, die in den Gotcha-Dateien zitiert wird.
