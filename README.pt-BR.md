[English](README.md) | [简体中文](README.zh-CN.md) | [Español](README.es.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | **Português**

# windows-agent-skills

**Deixe os agentes de programação competentes no Windows nativo.** São seis Agent Skills, além de scripts auxiliares que rodam no Windows PowerShell 5.1, que já vem em toda máquina com Windows 10 e 11. Eles cobrem o shell, a codificação de caracteres, caminhos e bloqueios de arquivos, a configuração do ambiente de desenvolvimento sem direitos de administrador, a inspeção do sistema somente leitura e a portabilidade de repositórios para o Windows. Funcionam com Claude Code, Codex, Cursor, OpenCode, Gemini CLI e qualquer outro agente que leia `SKILL.md`.

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/vladtarrow/windows-agent-skills/actions/workflows/ci.yml/badge.svg)](https://github.com/vladtarrow/windows-agent-skills/actions/workflows/ci.yml)

![Saída do doctor.ps1 em uma máquina com Windows 10: política de execução Restricted, páginas de código 1251/866, bash apontando para o WSL, python3 sendo o alias da Store, git autocrlf=true, Node 18 em fim de vida](docs/demo-doctor.svg)

*Uma execução real do `doctor.ps1`, que é somente leitura, em uma máquina com Windows 10 22H2 sem administrador e com a localidade ru-RU (texto bruto: [docs/demo-doctor.txt](docs/demo-doctor.txt)). Cada WARN é uma armadilha em que um agente cai nessa máquina.*

Os agentes aprendem principalmente com transcrições de Linux e macOS, e isso fica evidente. Eles encadeiam comandos com `&&` no Windows PowerShell 5.1, chamam `python3` e caem no stub da Microsoft Store, quebram com `UnicodeEncodeError: 'charmap' codec`, criam arquivos chamados `nul` que não podem ser apagados e escrevem scripts npm que só funcionam no Git Bash. Em 2026-11-29, a busca do GitHub encontrou 6.470 issues com "Windows" no título em anthropics/claude-code e 8.517 em openai/codex. Cada falha tratada aqui foi primeiro reproduzida em uma máquina Windows real, e a correção é uma regra ou um script testado.

## Início rápido

Qualquer agente, por meio da [CLI `skills`](https://github.com/vercel-labs/skills) (requer Node.js 22.20 ou posterior):

```powershell
npx.cmd skills add vladtarrow/windows-agent-skills
```

```bash
npx skills add vladtarrow/windows-agent-skills
```

No Windows, `npx.cmd` também funciona quando a política de execução bloqueia `npx.ps1`. Adicione `--skill windows-shell` para instalar uma única skill, ou `-g` para instalar para o seu usuário em vez do projeto atual.

Plugin do Claude Code, dentro de uma sessão do Claude Code:

```text
/plugin marketplace add vladtarrow/windows-agent-skills
/plugin install windows-agent-skills@windows-agent-skills
```

## GitHub Action

Analise um repositório em busca de suposições exclusivas de POSIX a cada push ou pull request. Cada achado aparece como uma anotação no arquivo e na linha:

```yaml
- uses: actions/checkout@v7
- uses: vladtarrow/windows-agent-skills@v0.1.1
  with:
    path: .
    fail-on: error   # none (default), error, warn or info
```

A action executa `Find-PosixAssumptions.ps1` com PowerShell 7 em runners Ubuntu e Windows. Ela define as saídas `errors`, `warnings`, `notices` e `total` e escreve uma tabela no resumo do job. Use `exclude: fixtures,examples` para pular mais pastas.

## Recursos

| Skill | O que o agente recebe |
|---|---|
| [`windows-shell`](skills/windows-shell/SKILL.md) | Regras para o Windows PowerShell 5.1 e 7, o cmd.exe e o Git Bash: encadeamento sem `&&`, aspas, `$LASTEXITCODE`, stderr, aliases que parecem comandos Unix, conversão de caminhos do MSYS. Uma tabela de tradução bash/PowerShell/cmd com 70 linhas, em que cada célula é executada pelos testes. `Invoke-Native.ps1` repassa argumentos com aspas embutidas intactos no 5.1. |
| [`windows-encoding`](skills/windows-encoding/SKILL.md) | UTF-8 de ponta a ponta para a sessão atual, sem alterações no sistema: páginas de código do console, `$OutputEncoding`, `PYTHONUTF8`, BOMs e os padrões de arquivo dos cmdlets do 5.1 (ANSI, UTF-16LE, BOM-UTF-8). Scripts para relatar, detectar e converter. |
| [`windows-paths-files`](skills/windows-paths-files/SKILL.md) | Bloqueios ("being used by another process") e qual processo os mantém (Restart Manager, sem administrador), exclusão segura de árvores (arquivos somente leitura, junctions, caminhos com mais de 260 caracteres, arquivos `nul`), nomes reservados, colisões de maiúsculas e minúsculas, links simbólicos sem administrador. |
| [`windows-dev-setup`](skills/windows-dev-setup/SKILL.md) | Um `doctor.ps1` somente leitura, instalações sem administrador (winget `--scope user`, scoop), edições do PATH sem o truncamento do `setx`, `py` versus `python3`, venvs sem ativação, shims `.cmd` do npm e `spawn` `ENOENT`/`EINVAL`, política de execução. |
| [`windows-system-readonly`](skills/windows-system-readonly/SKILL.md) | Serviços, tarefas agendadas, logs de eventos (com IDs de eventos comuns), donos de portas, software instalado (nunca `Win32_Product`), discos, reinicializações pendentes e um snapshot com um único comando. Somente leitura; qualquer alteração precisa da aprovação do usuário. |
| [`port-to-windows`](skills/port-to-windows/SKILL.md) | `Find-PosixAssumptions.ps1` varre um repositório em busca do que quebra no Windows, como `rm -rf` em scripts npm, `import fcntl`, `new URL(import.meta.url).pathname`, `aux.js`, arquivos `.sh` com CRLF e CI sem Windows, e informa arquivo:linha e uma correção para cada caso. Modelos de `.gitattributes` e de um job de CI `windows-latest`. |

![Saída do Find-PosixAssumptions.ps1: erros para rm -rf, NODE_ENV=production, aspas simples e & em scripts npm, aux.md, a:b.md, README.md vs readme.md, script de shell com CRLF, pathname de URL](docs/demo-scan.svg)

*Uma varredura real de uma cópia git de [tests/fixtures/posix-repo](tests/fixtures/posix-repo), um exemplo propositalmente não portável, mais um script com CRLF, um arquivo batch e entradas de índice que não podem existir em um disco do Windows (`docs/aux.md`, `notes/a:b.md`, `readme.md`, um link simbólico), adicionados do mesmo jeito que `tests/port.Tests.ps1` faz: 16 erros, 8 avisos e 4 achados informativos. A imagem é um trecho; a [saída completa](docs/demo-scan.txt) está no repositório.*

Números, todos contados neste repositório: 6 skills, 17 scripts auxiliares, 63 entradas de armadilhas e 189 testes. No Windows PowerShell 5.1 no Windows 10, 180 testes passam e 9 são pulados de propósito (apenas PowerShell 7 ou Linux, ou marcados como não executáveis).

## Como funciona

- Cada skill é uma pasta no formato [Agent Skills](https://agentskills.io/specification): um `SKILL.md` curto com regras (54–95 linhas), `references/gotchas.md` com o texto exato do erro, a causa, a correção e onde cada caso foi medido, e `scripts/` com os auxiliares.
- De início, o agente carrega apenas os nomes e as descrições das skills. Quando uma tarefa corresponde, por exemplo um `UnicodeEncodeError` ou um pedido para portar um repositório, ele lê aquele `SKILL.md` e só abre o arquivo de referência quando precisa dos detalhes.
- Os scripts auxiliares são PowerShell puro. Usam somente ASCII, porque o 5.1 lê errado UTF-8 sem BOM, e não precisam de módulos, direitos de administrador nem rede. Imprimem texto para os agentes e aceitam `-Json` onde isso é útil.
- `tests/run-tests.ps1` (PowerShell puro, sem Pester) executa todos os scripts, todos os trechos executáveis das skills, todas as células da tabela de tradução em bash, PowerShell e cmd, e os próprios fatos afirmados, por exemplo que o `setx` trunca em 1024 caracteres (verificado em uma variável descartável). O CI roda a suíte no Windows PowerShell 5.1 e no PowerShell 7 em `windows-latest`, roda os testes multiplataforma no Ubuntu e verifica se `npx skills add` encontra as seis skills.
- Nada roda sozinho: não há hooks nem servidor MCP. É o agente que decide quando ler uma skill ou executar um script.

## Comparação com alternativas

As estrelas foram verificadas em 2026-11-30. Estes projetos são bons no que fazem, e alguns resolvem um problema diferente:

| Projeto | Foco | Em que este repositório difere |
|---|---|---|
| [microsoft/win-dev-skills](https://github.com/microsoft/win-dev-skills) (521★) | Criação de apps Windows: WinUI 3, empacotamento com WinApp CLI/MSIX, WinDbg | Ele ensina os agentes a criar apps Windows; este repositório os ensina a trabalhar no shell e no conjunto de ferramentas do Windows. Um complementa o outro. |
| [Misaka-Mikoto-Tech/agent-skills](https://github.com/Misaka-Mikoto-Tech/agent-skills) (294★) | Uma coleção pessoal de skills que inclui `powershell-safe-invocation` para PowerShell 7+ | Aqui, seis skills para Windows têm como alvo o Windows PowerShell 5.1 pré-instalado e são testadas no 5.1 e no 7. |
| [agent-shells/powershell-skills](https://github.com/agent-shells/powershell-skills) (9★) | Uma skill de execução de comandos PowerShell com instalador npm, um corpus de falhas e cmdlets somente leitura em lista de permissões, testada no 5.1 e no 7 | Ela se aprofunda na execução de PowerShell; este repositório acrescenta cmd e Git Bash, codificação, bloqueios e caminhos, configuração do ambiente de desenvolvimento, inspeção do sistema e portabilidade de repositórios. |
| [GuanKr/pwsh-pitfalls](https://github.com/GuanKr/pwsh-pitfalls) (3★) | Uma skill só de conhecimento, com armadilhas do PowerShell medidas no PowerShell 7, propositalmente sem scripts | Este repositório traz scripts e testa cada trecho, principalmente no 5.1. |
| [aryannaio/im-on-windows-agent-skill](https://github.com/aryannaio/im-on-windows-agent-skill) (1★) | Uma skill e um auxiliar em Python que evitam que os agentes misturem caminhos de PowerShell, Bash, WSL e Windows | Os auxiliares daqui precisam apenas do PowerShell que vem com o Windows, sem Python. |

Se você só quer proteções para a execução de PowerShell, agent-shells/powershell-skills é focado e bem testado. Se você cria apps WinUI, use o pacote da Microsoft.

## Perguntas frequentes

**Algo sai da minha máquina?** Não. Não há telemetria, e os scripts não fazem chamadas de rede. O `doctor.ps1` substitui nomes de usuário por `<user>` e o caminho do seu perfil por `~`, então a saída dele pode ser colada em uma issue com segurança.

**Um agente vai alterar meu sistema com isto?** As skills orientam os agentes a perguntar antes de instalar software, alterar o PATH, a política de execução, o registro ou a configuração global do git, parar serviços ou processos, ou acionar o UAC. A maioria dos scripts é somente leitura. Os três que gravam (`Remove-PathSafe.ps1`, `Convert-ToUtf8.ps1`, `Add-UserPath.ps1`) atuam apenas sobre o que você passa para eles e aceitam `-WhatIf`.

**Por que Windows PowerShell 5.1 e não PowerShell 7?** O 5.1 está em toda máquina com Windows 10/11 e é o que a maioria das ferramentas de PowerShell dos agentes inicia (`powershell.exe`). Tudo também roda no PowerShell 7, e o CI testa os dois. As skills explicam onde eles diferem, por exemplo `&&`, a passagem de argumentos para programas nativos e as codificações de arquivo.

**Preciso de direitos de administrador?** Não. Tudo foi desenvolvido e testado em uma conta sem administrador.

**Isto substitui o WSL?** Não. Quando um projeto realmente precisa de Linux, use o WSL. Estas skills fazem o Windows nativo funcionar quando ele deveria funcionar.

**Limitações.** O scanner usa heurísticas, então leia cada achado antes de alterar o código. As mensagens de erro variam conforme o idioma do Windows, por isso as skills comparam IDs de erro e códigos de saída, não o texto. As execuções locais cobriram o Windows 10 22H2. O CI cobre o Windows Server pela imagem `windows-latest` do GitHub. O Windows 11 ainda não foi testado.

## Como contribuir

Issues com uma falha reproduzível no Windows (o comando exato, a saída exata, a versão do Windows e o shell) são a contribuição mais útil. Para rodar os testes:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-tests.ps1
```

Veja [CONTRIBUTING.md](CONTRIBUTING.md) para as regras: scripts somente em ASCII, compatibilidade com o 5.1 e um teste para cada afirmação.

## Licença

[MIT](LICENSE) © 2026 Vladyslav Tarasenko

## Créditos

- A [especificação Agent Skills](https://agentskills.io/specification) e a [CLI `skills`](https://github.com/vercel-labs/skills) da Vercel Labs.
- O [formato de marketplace de plugins](https://code.claude.com/docs/en/plugins/marketplace-reference.md) do Claude Code.
- Os projetos da tabela de comparação, especialmente agent-shells/powershell-skills e GuanKr/pwsh-pitfalls, por mostrarem que os agentes precisam de orientações específicas para o Windows.
- A documentação da Microsoft sobre PowerShell, Restart Manager e IDs de eventos do Windows, e a documentação do Node.js e do Python citada nos arquivos de armadilhas.
