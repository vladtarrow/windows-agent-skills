[English](README.md) | [简体中文](README.zh-CN.md) | **Español** | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Português](README.pt-BR.md)

# windows-agent-skills

**Haz que los agentes de programación sean competentes en Windows nativo.** Seis Agent Skills, más scripts auxiliares que funcionan con el Windows PowerShell 5.1 que ya trae cualquier equipo con Windows 10 y 11. Cubren la shell, la codificación, las rutas y los bloqueos de archivos, la configuración del entorno de desarrollo sin derechos de administrador, la inspección del sistema en solo lectura y la adaptación de repositorios a Windows. Funcionan con Claude Code, Codex, Cursor, OpenCode, Gemini CLI y cualquier otro agente que lea `SKILL.md`.

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/vladtarrow/windows-agent-skills/actions/workflows/ci.yml/badge.svg)](https://github.com/vladtarrow/windows-agent-skills/actions/workflows/ci.yml)

![Salida de doctor.ps1 en un equipo con Windows 10: directiva de ejecución Restricted, páginas de códigos 1251/866, bash que resuelve a WSL, python3 que es el alias de la Store, git autocrlf=true, Node 18 sin soporte](docs/demo-doctor.svg)

*Una ejecución real del `doctor.ps1` de solo lectura en un equipo con Windows 10 22H2 sin administrador y con la configuración regional ru-RU (texto sin formato: [docs/demo-doctor.txt](docs/demo-doctor.txt)). Cada WARN es una trampa en la que cae un agente en ese equipo.*

Los agentes aprenden sobre todo de transcripciones de Linux y macOS, y se nota. Encadenan comandos con `&&` en Windows PowerShell 5.1, llaman a `python3` y obtienen el stub de Microsoft Store, fallan con `UnicodeEncodeError: 'charmap' codec`, crean archivos llamados `nul` que no se pueden borrar y escriben scripts de npm que solo funcionan en Git Bash. El 2026-11-29, la búsqueda de GitHub encontró 6,470 issues con "Windows" en el título en anthropics/claude-code y 8,517 en openai/codex. Cada fallo que se trata aquí se reprodujo primero en un equipo real con Windows, y la solución es una regla o un script probados.

## Inicio rápido

Cualquier agente, mediante la [CLI `skills`](https://github.com/vercel-labs/skills) (requiere Node.js 22.20 o posterior):

```powershell
npx.cmd skills add vladtarrow/windows-agent-skills
```

```bash
npx skills add vladtarrow/windows-agent-skills
```

En Windows, `npx.cmd` también funciona cuando la directiva de ejecución bloquea `npx.ps1`. Añade `--skill windows-shell` para instalar una sola skill, o `-g` para instalar para tu usuario en lugar del proyecto actual.

Plugin de Claude Code, dentro de una sesión de Claude Code:

```text
/plugin marketplace add vladtarrow/windows-agent-skills
/plugin install windows-agent-skills@windows-agent-skills
```

## GitHub Action

Analiza un repositorio en busca de supuestos exclusivos de POSIX en cada push o pull request. Cada hallazgo aparece como una anotación en el archivo y la línea:

```yaml
- uses: actions/checkout@v7
- uses: vladtarrow/windows-agent-skills@v0.1.1
  with:
    path: .
    fail-on: error   # none (default), error, warn or info
```

La acción ejecuta `Find-PosixAssumptions.ps1` con PowerShell 7 en runners de Ubuntu y Windows. Define las salidas `errors`, `warnings`, `notices` y `total`, y escribe una tabla en el resumen del job. Usa `exclude: fixtures,examples` para omitir más carpetas.

## Características

| Skill | Qué obtiene el agente |
|---|---|
| [`windows-shell`](skills/windows-shell/SKILL.md) | Reglas para Windows PowerShell 5.1 y 7, cmd.exe y Git Bash: encadenar sin `&&`, entrecomillado, `$LASTEXITCODE`, stderr, alias que parecen comandos de Unix, conversión de rutas de MSYS. Una tabla de equivalencias bash/PowerShell/cmd de 70 filas en la que los tests ejecutan cada celda. `Invoke-Native.ps1` pasa intactos en 5.1 los argumentos con comillas incrustadas. |
| [`windows-encoding`](skills/windows-encoding/SKILL.md) | UTF-8 de principio a fin para la sesión actual, sin cambios en el sistema: páginas de códigos de la consola, `$OutputEncoding`, `PYTHONUTF8`, BOM y las codificaciones de archivo predeterminadas de los cmdlets de 5.1 (ANSI, UTF-16LE, BOM-UTF-8). Scripts para informar, detectar y convertir. |
| [`windows-paths-files`](skills/windows-paths-files/SKILL.md) | Bloqueos ("being used by another process") y qué proceso los mantiene (Restart Manager, sin administrador), borrado seguro de árboles (archivos de solo lectura, junctions, rutas de más de 260 caracteres, archivos `nul`), nombres reservados, colisiones de mayúsculas y minúsculas, enlaces simbólicos sin administrador. |
| [`windows-dev-setup`](skills/windows-dev-setup/SKILL.md) | Un `doctor.ps1` de solo lectura, instalaciones sin administrador (winget `--scope user`, scoop), cambios en PATH sin el truncamiento de `setx`, `py` frente a `python3`, venvs sin activación, shims `.cmd` de npm y `spawn` `ENOENT`/`EINVAL`, directiva de ejecución. |
| [`windows-system-readonly`](skills/windows-system-readonly/SKILL.md) | Servicios, tareas programadas, registros de eventos (con los ID de evento habituales), procesos dueños de puertos, software instalado (nunca `Win32_Product`), discos, reinicios pendientes y una instantánea con un solo comando. Solo lectura; cualquier cambio requiere la aprobación del usuario. |
| [`port-to-windows`](skills/port-to-windows/SKILL.md) | `Find-PosixAssumptions.ps1` analiza un repositorio en busca de lo que falla en Windows, como `rm -rf` en scripts de npm, `import fcntl`, `new URL(import.meta.url).pathname`, `aux.js`, archivos `.sh` con CRLF y CI sin Windows, e indica archivo:línea y una solución para cada caso. Plantillas para `.gitattributes` y un job de CI con `windows-latest`. |

![Salida de Find-PosixAssumptions.ps1: errores por rm -rf, NODE_ENV=production, comillas simples y & en scripts de npm, aux.md, a:b.md, README.md frente a readme.md, script de shell con CRLF, pathname de URL](docs/demo-scan.svg)

*Un análisis real de una copia git de [tests/fixtures/posix-repo](tests/fixtures/posix-repo), una muestra no portable a propósito, más un script con CRLF, un archivo por lotes y entradas de índice que no pueden existir en un disco de Windows (`docs/aux.md`, `notes/a:b.md`, `readme.md`, un enlace simbólico), añadidos igual que lo hace `tests/port.Tests.ps1`: 16 errores, 8 advertencias y 4 hallazgos informativos. La imagen es un extracto; la [salida completa](docs/demo-scan.txt) está en el repositorio.*

Cifras, todas contadas en este repositorio: 6 skills, 17 scripts auxiliares, 63 entradas de trampas conocidas y 189 tests. En Windows PowerShell 5.1 sobre Windows 10, pasan 180 tests y 9 se omiten por diseño (solo para PowerShell 7 o Linux, o marcados como no ejecutables).

## Cómo funciona

- Cada skill es una carpeta en el formato [Agent Skills](https://agentskills.io/specification): un `SKILL.md` breve con reglas (54–95 líneas), `references/gotchas.md` con el texto exacto del error, la causa, la solución y dónde se midió cada caso, y `scripts/` con los auxiliares.
- Un agente carga de entrada solo los nombres y las descripciones de las skills. Cuando una tarea coincide, por ejemplo un `UnicodeEncodeError` o una petición para adaptar un repositorio, lee ese `SKILL.md`, y abre el archivo de referencia solo cuando necesita el detalle.
- Los scripts auxiliares son PowerShell sin más. Son solo ASCII, porque 5.1 interpreta mal el UTF-8 sin BOM, y no necesitan módulos, ni derechos de administrador, ni red. Imprimen texto pensado para agentes y admiten `-Json` donde resulta útil.
- `tests/run-tests.ps1` (PowerShell sin más, sin Pester) ejecuta cada script, cada fragmento ejecutable de las skills, cada celda de la tabla de equivalencias en bash, PowerShell y cmd, y los propios hechos que se afirman, por ejemplo que `setx` trunca a 1024 caracteres (comprobado con una variable desechable). La CI ejecuta la batería en Windows PowerShell 5.1 y PowerShell 7 sobre `windows-latest`, ejecuta los tests multiplataforma en Ubuntu y comprueba que `npx skills add` detecta las seis skills.
- Nada se ejecuta por sí solo: no hay hooks ni servidor MCP. El agente decide cuándo leer una skill o ejecutar un script.

## Comparación con alternativas

Las estrellas se comprobaron el 2026-11-30. Estos proyectos hacen bien lo que hacen, y algunos resuelven un problema distinto:

| Proyecto | Enfoque | En qué se diferencia este repositorio |
|---|---|---|
| [microsoft/win-dev-skills](https://github.com/microsoft/win-dev-skills) (521★) | Crear aplicaciones de Windows: WinUI 3, empaquetado con WinApp CLI/MSIX, WinDbg | Enseña a los agentes a crear aplicaciones de Windows; este repositorio les enseña a trabajar en la shell y la cadena de herramientas de Windows. Se complementan. |
| [Misaka-Mikoto-Tech/agent-skills](https://github.com/Misaka-Mikoto-Tech/agent-skills) (294★) | Una colección personal de skills que incluye `powershell-safe-invocation` para PowerShell 7+ | Aquí, seis skills de Windows apuntan al Windows PowerShell 5.1 preinstalado y se prueban en 5.1 y 7. |
| [agent-shells/powershell-skills](https://github.com/agent-shells/powershell-skills) (9★) | Una skill para ejecutar comandos de PowerShell con instalador de npm, un corpus de fallos y cmdlets de solo lectura en lista de permitidos, probada en 5.1 y 7 | Profundiza en la ejecución de PowerShell; este repositorio añade cmd y Git Bash, codificación, bloqueos y rutas, configuración del entorno de desarrollo, inspección del sistema y adaptación de repositorios. |
| [GuanKr/pwsh-pitfalls](https://github.com/GuanKr/pwsh-pitfalls) (3★) | Una skill solo de conocimiento sobre trampas de PowerShell medidas en PowerShell 7, sin scripts a propósito | Este repositorio incluye scripts y prueba cada fragmento, principalmente contra 5.1. |
| [aryannaio/im-on-windows-agent-skill](https://github.com/aryannaio/im-on-windows-agent-skill) (1★) | Una skill más un auxiliar en Python que evita que los agentes mezclen rutas de PowerShell, Bash, WSL y Windows | Los auxiliares de aquí solo necesitan el PowerShell que viene con Windows, sin Python. |

Si solo quieres salvaguardas para ejecutar PowerShell, agent-shells/powershell-skills es un proyecto enfocado y bien probado. Si creas aplicaciones WinUI, usa el paquete de Microsoft.

## Preguntas frecuentes

**¿Sale algo de mi equipo?** No. No hay telemetría y los scripts no hacen llamadas de red. `doctor.ps1` sustituye los nombres de usuario por `<user>` y la ruta de tu perfil por `~`, así que puedes pegar su salida en un issue sin riesgo.

**¿Un agente cambiará mi sistema con esto?** Las skills indican a los agentes que pregunten antes de instalar software, cambiar PATH, la directiva de ejecución, el registro o la configuración global de git, detener servicios o procesos, o provocar un aviso de UAC. La mayoría de los scripts son de solo lectura. Los tres que escriben (`Remove-PathSafe.ps1`, `Convert-ToUtf8.ps1`, `Add-UserPath.ps1`) actúan solo sobre lo que les pasas y admiten `-WhatIf`.

**¿Por qué Windows PowerShell 5.1 y no PowerShell 7?** 5.1 está en todos los equipos con Windows 10/11 y es lo que inician las herramientas de PowerShell de la mayoría de los agentes (`powershell.exe`). Todo funciona también en PowerShell 7, y la CI prueba ambos. Las skills explican en qué se diferencian, por ejemplo `&&`, el paso de argumentos a programas nativos y las codificaciones de archivo.

**¿Necesito derechos de administrador?** No. Todo se desarrolló y probó con una cuenta sin administrador.

**¿Sustituye a WSL?** No. Cuando un proyecto de verdad necesita Linux, usa WSL. Estas skills hacen que Windows nativo funcione cuando debe hacerlo.

**Limitaciones.** El analizador usa heurísticas, así que revisa cada hallazgo antes de cambiar código. Los mensajes de error varían según el idioma de Windows, así que las skills comparan ID de error y códigos de salida, no texto. Las ejecuciones locales cubrieron Windows 10 22H2. La CI cubre Windows Server mediante la imagen `windows-latest` de GitHub. Windows 11 aún no se ha probado.

## Cómo contribuir

Los issues con un fallo de Windows reproducible (el comando exacto, la salida exacta, la versión de Windows y la shell) son la contribución más útil. Para ejecutar los tests:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-tests.ps1
```

Consulta [CONTRIBUTING.md](CONTRIBUTING.md) para ver las reglas: scripts solo en ASCII, compatibilidad con 5.1 y un test para cada afirmación.

## Licencia

[MIT](LICENSE) © 2026 Vladyslav Tarasenko

## Créditos

- La [especificación de Agent Skills](https://agentskills.io/specification) y la [CLI `skills`](https://github.com/vercel-labs/skills) de Vercel Labs.
- El [formato de marketplace de plugins](https://code.claude.com/docs/en/plugins/marketplace-reference.md) de Claude Code.
- Los proyectos de la tabla comparativa, en especial agent-shells/powershell-skills y GuanKr/pwsh-pitfalls, por demostrar que los agentes necesitan orientación específica para Windows.
- La documentación de Microsoft sobre PowerShell, Restart Manager y los ID de evento de Windows, y la documentación de Node.js y Python citada en los archivos de trampas conocidas.
