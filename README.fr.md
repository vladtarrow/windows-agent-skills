[English](README.md) | [简体中文](README.zh-CN.md) | [Español](README.es.md) | [Deutsch](README.de.md) | **Français** | [Italiano](README.it.md) | [Português](README.pt-BR.md)

# windows-agent-skills

**Rendez les agents de code compétents sous Windows natif.** Six Agent Skills, accompagnées de scripts utilitaires qui tournent sur le Windows PowerShell 5.1 déjà présent sur toute machine Windows 10 et 11. Elles couvrent le shell, l'encodage, les chemins et les verrous de fichiers, la configuration d'un environnement de développement sans droits administrateur, l'inspection du système en lecture seule et le portage de dépôts vers Windows. Elles fonctionnent avec Claude Code, Codex, Cursor, OpenCode, Gemini CLI et tout autre agent qui lit `SKILL.md`.

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/vladtarrow/windows-agent-skills/actions/workflows/ci.yml/badge.svg)](https://github.com/vladtarrow/windows-agent-skills/actions/workflows/ci.yml)

![Sortie de doctor.ps1 sur une machine Windows 10 : stratégie d'exécution Restricted, pages de codes 1251/866, bash qui pointe vers WSL, python3 qui est l'alias du Store, git autocrlf=true, Node 18 en fin de vie](docs/demo-doctor.svg)

*Une exécution réelle de `doctor.ps1`, en lecture seule, sur une machine Windows 10 22H2 sans droits administrateur avec les paramètres régionaux ru-RU (texte brut : [docs/demo-doctor.txt](docs/demo-doctor.txt)). Chaque WARN est un piège dans lequel un agent tombe sur cette machine.*

Les agents apprennent surtout à partir de transcriptions Linux et macOS, et ça se voit. Ils enchaînent les commandes avec `&&` dans Windows PowerShell 5.1, appellent `python3` et tombent sur le stub du Microsoft Store, plantent sur `UnicodeEncodeError: 'charmap' codec`, créent des fichiers impossibles à supprimer nommés `nul` et écrivent des scripts npm qui ne fonctionnent que dans Git Bash. Le 2026-11-29, la recherche GitHub trouvait 6 470 issues avec « Windows » dans le titre dans anthropics/claude-code et 8 517 dans openai/codex. Chaque échec traité ici a d'abord été reproduit sur une vraie machine Windows, et le correctif est une règle ou un script testé.

## Démarrage rapide

N'importe quel agent, via le [CLI `skills`](https://github.com/vercel-labs/skills) (nécessite Node.js 22.20 ou plus récent) :

```powershell
npx.cmd skills add vladtarrow/windows-agent-skills
```

```bash
npx skills add vladtarrow/windows-agent-skills
```

Sous Windows, `npx.cmd` fonctionne aussi là où la stratégie d'exécution bloque `npx.ps1`. Ajoutez `--skill windows-shell` pour installer une seule skill, ou `-g` pour l'installer pour votre utilisateur plutôt que pour le projet courant.

Plugin Claude Code, dans une session Claude Code :

```text
/plugin marketplace add vladtarrow/windows-agent-skills
/plugin install windows-agent-skills@windows-agent-skills
```

## GitHub Action

Analysez un dépôt à la recherche d'hypothèses propres à POSIX à chaque push ou pull request. Chaque résultat apparaît comme une annotation sur le fichier et la ligne :

```yaml
- uses: actions/checkout@v7
- uses: vladtarrow/windows-agent-skills@v0.1.1
  with:
    path: .
    fail-on: error   # none (default), error, warn or info
```

L'action exécute `Find-PosixAssumptions.ps1` avec PowerShell 7 sur des runners Ubuntu et Windows. Elle définit les sorties `errors`, `warnings`, `notices` et `total`, et écrit un tableau dans le résumé du job. Utilisez `exclude: fixtures,examples` pour ignorer d'autres dossiers.

## Fonctionnalités

| Skill | Ce que l'agent obtient |
|---|---|
| [`windows-shell`](skills/windows-shell/SKILL.md) | Des règles pour Windows PowerShell 5.1 et 7, cmd.exe et Git Bash : enchaîner sans `&&`, guillemets et échappement, `$LASTEXITCODE`, stderr, alias qui ressemblent à des commandes Unix, conversion de chemins MSYS. Une table de correspondance bash/PowerShell/cmd de 70 lignes dont chaque cellule est exécutée par les tests. `Invoke-Native.ps1` transmet intacts sous 5.1 les arguments contenant des guillemets. |
| [`windows-encoding`](skills/windows-encoding/SKILL.md) | De l'UTF-8 de bout en bout pour la session courante, sans modifier le système : pages de codes de la console, `$OutputEncoding`, `PYTHONUTF8`, BOM, et encodages de fichier par défaut des cmdlets 5.1 (ANSI, UTF-16LE, BOM-UTF-8). Des scripts pour diagnostiquer, détecter et convertir. |
| [`windows-paths-files`](skills/windows-paths-files/SKILL.md) | Les verrous (« being used by another process ») et le processus qui les détient (Restart Manager, sans droits administrateur), la suppression sûre d'arborescences (fichiers en lecture seule, jonctions, chemins de plus de 260 caractères, fichiers `nul`), les noms réservés, les collisions de casse, les liens symboliques sans droits administrateur. |
| [`windows-dev-setup`](skills/windows-dev-setup/SKILL.md) | Un `doctor.ps1` en lecture seule, des installations sans droits administrateur (winget `--scope user`, scoop), des modifications du PATH sans la troncature de `setx`, `py` contre `python3`, des venvs sans activation, les shims npm `.cmd` et les erreurs `spawn` `ENOENT`/`EINVAL`, la stratégie d'exécution. |
| [`windows-system-readonly`](skills/windows-system-readonly/SKILL.md) | Services, tâches planifiées, journaux d'événements (avec les ID d'événement courants), processus propriétaires des ports, logiciels installés (jamais `Win32_Product`), disques, redémarrages en attente, et un instantané en une seule commande. En lecture seule ; toute modification exige l'accord de l'utilisateur. |
| [`port-to-windows`](skills/port-to-windows/SKILL.md) | `Find-PosixAssumptions.ps1` analyse un dépôt à la recherche de ce qui casse sous Windows, comme `rm -rf` dans les scripts npm, `import fcntl`, `new URL(import.meta.url).pathname`, `aux.js`, des fichiers `.sh` en CRLF ou une CI sans Windows, et indique fichier:ligne et un correctif pour chaque cas. Des modèles pour `.gitattributes` et un job CI `windows-latest`. |

![Sortie de Find-PosixAssumptions.ps1 : erreurs pour rm -rf, NODE_ENV=production, apostrophes et & dans les scripts npm, aux.md, a:b.md, README.md contre readme.md, script shell en CRLF, pathname d'URL](docs/demo-scan.svg)

*Une analyse réelle d'une copie git de [tests/fixtures/posix-repo](tests/fixtures/posix-repo), un exemple volontairement non portable, avec en plus un script en CRLF, un fichier batch et des entrées d'index qui ne peuvent pas exister sur un disque Windows (`docs/aux.md`, `notes/a:b.md`, `readme.md`, un lien symbolique), ajoutés de la même façon que dans `tests/port.Tests.ps1` : 16 erreurs, 8 avertissements et 4 constats informatifs. L'image est un extrait ; la [sortie complète](docs/demo-scan.txt) se trouve dans le dépôt.*

Les chiffres, tous comptés dans ce dépôt : 6 skills, 17 scripts utilitaires, 63 entrées de pièges et 189 tests. Sous Windows PowerShell 5.1 sur Windows 10, 180 tests passent et 9 sont ignorés à dessein (PowerShell 7 ou Linux uniquement, ou marqués comme non exécutables).

## Fonctionnement

- Chaque skill est un dossier au format [Agent Skills](https://agentskills.io/specification) : un `SKILL.md` court contenant les règles (54 à 95 lignes), un `references/gotchas.md` avec le texte exact de l'erreur, sa cause, le correctif et l'endroit où chaque cas a été mesuré, et un dossier `scripts/` avec les utilitaires.
- Un agent ne charge au départ que les noms et descriptions des skills. Quand une tâche correspond, par exemple une `UnicodeEncodeError` ou une demande de portage d'un dépôt, il lit le `SKILL.md` concerné, et n'ouvre le fichier de référence que lorsqu'il a besoin du détail.
- Les scripts utilitaires sont du PowerShell simple. Ils sont uniquement en ASCII, car 5.1 lit mal l'UTF-8 sans BOM, et n'ont besoin d'aucun module, d'aucun droit administrateur ni d'aucun accès réseau. Ils affichent du texte destiné aux agents et prennent en charge `-Json` lorsque c'est utile.
- `tests/run-tests.ps1` (PowerShell simple, sans Pester) exécute chaque script, chaque extrait exécutable des skills, chaque cellule de la table de correspondance en bash, PowerShell et cmd, ainsi que les faits énoncés eux-mêmes, par exemple que `setx` tronque à 1024 caractères (vérifié sur une variable jetable). La CI exécute la suite sous Windows PowerShell 5.1 et PowerShell 7 sur `windows-latest`, lance les tests multiplateformes sur Ubuntu et vérifie que `npx skills add` détecte bien les six skills.
- Rien ne s'exécute tout seul : il n'y a ni hooks ni serveur MCP. C'est l'agent qui décide quand lire une skill ou lancer un script.

## Comparaison avec les alternatives

Les étoiles ont été relevées le 2026-11-30. Ces projets font bien ce qu'ils font, et certains résolvent un autre problème :

| Projet | Objectif | En quoi ce dépôt diffère |
|---|---|---|
| [microsoft/win-dev-skills](https://github.com/microsoft/win-dev-skills) (521★) | Développer des applications Windows : WinUI 3, empaquetage avec WinApp CLI/MSIX, WinDbg | Il apprend aux agents à développer des applications Windows ; ce dépôt leur apprend à travailler dans le shell et la chaîne d'outils de Windows. Les deux sont complémentaires. |
| [Misaka-Mikoto-Tech/agent-skills](https://github.com/Misaka-Mikoto-Tech/agent-skills) (294★) | Une collection personnelle de skills qui inclut `powershell-safe-invocation` pour PowerShell 7+ | Ici, six skills Windows ciblent le Windows PowerShell 5.1 préinstallé et sont testées sous 5.1 et 7. |
| [agent-shells/powershell-skills](https://github.com/agent-shells/powershell-skills) (9★) | Une skill d'exécution de commandes PowerShell avec un installateur npm, un corpus d'échecs et une liste blanche de cmdlets en lecture seule, testée sous 5.1 et 7 | Elle va loin sur l'exécution de PowerShell ; ce dépôt ajoute cmd et Git Bash, l'encodage, les verrous et les chemins, la configuration de l'environnement de développement, l'inspection du système et le portage de dépôts. |
| [GuanKr/pwsh-pitfalls](https://github.com/GuanKr/pwsh-pitfalls) (3★) | Une skill purement documentaire sur les pièges de PowerShell mesurés sous PowerShell 7, volontairement sans scripts | Ce dépôt fournit des scripts et teste chaque extrait, principalement sous 5.1. |
| [aryannaio/im-on-windows-agent-skill](https://github.com/aryannaio/im-on-windows-agent-skill) (1★) | Une skill accompagnée d'un utilitaire Python qui évite aux agents de mélanger PowerShell, Bash, WSL et chemins Windows | Les utilitaires d'ici n'ont besoin que du PowerShell fourni avec Windows, sans Python. |

Si vous voulez uniquement des garde-fous pour l'exécution de PowerShell, agent-shells/powershell-skills est ciblé et bien testé. Si vous développez des applications WinUI, utilisez le pack de Microsoft.

## FAQ

**Est-ce que quelque chose quitte ma machine ?** Non. Il n'y a aucune télémétrie, et les scripts ne font aucun appel réseau. `doctor.ps1` remplace les noms d'utilisateur par `<user>` et le chemin de votre profil par `~`, de sorte que sa sortie peut être collée sans risque dans une issue.

**Un agent va-t-il modifier mon système avec ça ?** Les skills demandent aux agents de poser la question avant d'installer un logiciel, de modifier le PATH, la stratégie d'exécution, le registre ou la configuration git globale, d'arrêter des services ou des processus, ou de déclencher l'UAC. La plupart des scripts sont en lecture seule. Les trois qui écrivent (`Remove-PathSafe.ps1`, `Convert-ToUtf8.ps1`, `Add-UserPath.ps1`) n'agissent que sur ce que vous leur passez et prennent en charge `-WhatIf`.

**Pourquoi Windows PowerShell 5.1 et pas PowerShell 7 ?** 5.1 est présent sur toutes les machines Windows 10/11, et c'est lui que lancent les outils PowerShell de la plupart des agents (`powershell.exe`). Tout fonctionne aussi sous PowerShell 7, et la CI teste les deux. Les skills expliquent où ils diffèrent, par exemple `&&`, le passage d'arguments aux programmes natifs et les encodages de fichier.

**Ai-je besoin de droits administrateur ?** Non. Tout a été développé et testé sous un compte sans droits administrateur.

**Est-ce que ça remplace WSL ?** Non. Quand un projet a vraiment besoin de Linux, utilisez WSL. Ces skills font fonctionner Windows natif là où il devrait fonctionner.

**Limites.** L'analyseur repose sur des heuristiques : lisez donc chaque constat avant de modifier le code. Les messages d'erreur varient selon la langue de Windows, c'est pourquoi les skills s'appuient sur les ID d'erreur et les codes de sortie, pas sur le texte. Les exécutions locales ont couvert Windows 10 22H2. La CI couvre Windows Server via l'image `windows-latest` de GitHub. Windows 11 n'a pas encore été testé.

## Contribuer

Les issues décrivant un échec reproductible sous Windows (la commande exacte, la sortie exacte, la version de Windows et le shell) sont la contribution la plus utile. Pour lancer les tests :

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-tests.ps1
```

Consultez [CONTRIBUTING.md](CONTRIBUTING.md) pour les règles : scripts uniquement en ASCII, compatibilité avec 5.1 et un test pour chaque affirmation.

## Licence

[MIT](LICENSE) © 2026 Vladyslav Tarasenko

## Remerciements

- La [spécification Agent Skills](https://agentskills.io/specification) et le [CLI `skills`](https://github.com/vercel-labs/skills) de Vercel Labs.
- Le [format de marketplace de plugins](https://code.claude.com/docs/en/plugins/marketplace-reference.md) de Claude Code.
- Les projets du tableau comparatif, en particulier agent-shells/powershell-skills et GuanKr/pwsh-pitfalls, pour avoir montré que les agents ont besoin de consignes spécifiques à Windows.
- La documentation Microsoft sur PowerShell, Restart Manager et les ID d'événement Windows, ainsi que les documentations de Node.js et Python citées dans les fichiers de pièges.
