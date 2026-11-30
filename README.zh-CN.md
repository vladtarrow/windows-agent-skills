[English](README.md) | **简体中文** | [Español](README.es.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Português](README.pt-BR.md)

# windows-agent-skills

**让编程智能体在原生 Windows 上真正好用。** 包含六个 Agent Skills，以及一组辅助脚本，这些脚本可直接运行在每台 Windows 10 和 11 机器都自带的 Windows PowerShell 5.1 上。内容涵盖 shell、编码、路径与文件锁、无需管理员权限的开发环境配置、只读的系统检查，以及将仓库移植到 Windows。适用于 Claude Code、Codex、Cursor、OpenCode、Gemini CLI 以及任何能读取 `SKILL.md` 的智能体。

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/vladtarrow/windows-agent-skills/actions/workflows/ci.yml/badge.svg)](https://github.com/vladtarrow/windows-agent-skills/actions/workflows/ci.yml)

![doctor.ps1 在一台 Windows 10 机器上的输出：执行策略为 Restricted，代码页为 1251/866，bash 解析到 WSL，python3 是 Microsoft Store 别名，git autocrlf=true，Node 18 已停止维护](docs/demo-doctor.svg)

*在一台使用 ru-RU 区域设置、非管理员账户的 Windows 10 22H2 机器上真实运行只读的 `doctor.ps1` 的结果（原始文本：[docs/demo-doctor.txt](docs/demo-doctor.txt)）。每一条 WARN 都是智能体在这台机器上会踩到的坑。*

智能体主要从 Linux 和 macOS 的会话记录中学习，这一点很明显。它们会在 Windows PowerShell 5.1 中用 `&&` 串联命令，调用 `python3` 却拿到 Microsoft Store 的占位程序，因 `UnicodeEncodeError: 'charmap' codec` 而崩溃，创建出名为 `nul`、删也删不掉的文件，还会写出只能在 Git Bash 中运行的 npm 脚本。2026-11-29，通过 GitHub 搜索，在 anthropics/claude-code 中找到 6,470 个标题含 "Windows" 的 issue，在 openai/codex 中找到 8,517 个。这里涉及的每一种故障都先在真实的 Windows 机器上复现过，对应的修复方案是一条经过测试的规则或一个脚本。

## 快速开始

任意智能体，通过 [`skills` CLI](https://github.com/vercel-labs/skills) 安装（需要 Node.js 22.20 或更高版本）：

```powershell
npx.cmd skills add vladtarrow/windows-agent-skills
```

```bash
npx skills add vladtarrow/windows-agent-skills
```

在 Windows 上，如果执行策略阻止了 `npx.ps1`，`npx.cmd` 依然可用。添加 `--skill windows-shell` 可只安装单个技能，添加 `-g` 则为当前用户安装，而不是安装到当前项目。

Claude Code 插件，在 Claude Code 会话中执行：

```text
/plugin marketplace add vladtarrow/windows-agent-skills
/plugin install windows-agent-skills@windows-agent-skills
```

## GitHub Action

在每次 push 或 pull request 时扫描仓库中只适用于 POSIX 的假设，每条结果都会以注释形式标在对应的文件和行上：

```yaml
- uses: actions/checkout@v7
- uses: vladtarrow/windows-agent-skills@v0.1.1
  with:
    path: .
    fail-on: error   # none (default), error, warn or info
```

该 Action 在 Ubuntu 和 Windows runner 上用 PowerShell 7 运行 `Find-PosixAssumptions.ps1`，设置输出 `errors`、`warnings`、`notices` 和 `total`，并在 job summary 中写入结果表。用 `exclude: fixtures,examples` 跳过更多文件夹。

## 功能

| 技能 | 智能体获得的能力 |
|---|---|
| [`windows-shell`](skills/windows-shell/SKILL.md) | 针对 Windows PowerShell 5.1 和 7、cmd.exe 以及 Git Bash 的规则：不用 `&&` 串联命令、引号处理、`$LASTEXITCODE`、stderr、看起来像 Unix 命令的别名、MSYS 路径转换。一张 70 行的 bash/PowerShell/cmd 对照表，其中每个单元格都由测试实际执行。`Invoke-Native.ps1` 可在 5.1 上原样传递内嵌引号的参数。 |
| [`windows-encoding`](skills/windows-encoding/SKILL.md) | 在当前会话中实现端到端 UTF-8，不修改系统设置：控制台代码页、`$OutputEncoding`、`PYTHONUTF8`、BOM，以及 5.1 cmdlet 的文件默认编码（ANSI、UTF-16LE、BOM-UTF-8）。附带用于报告、检测和转换的脚本。 |
| [`windows-paths-files`](skills/windows-paths-files/SKILL.md) | 文件锁（"being used by another process"）以及是哪个进程持有锁（Restart Manager，无需管理员权限），安全删除目录树（只读文件、junction、超过 260 个字符的路径、`nul` 文件），保留名称，大小写冲突，无需管理员权限的符号链接。 |
| [`windows-dev-setup`](skills/windows-dev-setup/SKILL.md) | 只读的 `doctor.ps1`，无需管理员权限的安装（winget `--scope user`、scoop），避免 `setx` 截断的 PATH 修改，`py` 与 `python3` 的区别，无需激活的 venv，npm `.cmd` shim 与 `spawn` `ENOENT`/`EINVAL`，执行策略。 |
| [`windows-system-readonly`](skills/windows-system-readonly/SKILL.md) | 服务、计划任务、事件日志（附常见事件 ID）、端口占用进程、已安装软件（绝不使用 `Win32_Product`）、磁盘、待重启状态，以及一条命令生成的系统快照。全部只读；任何更改都需要用户批准。 |
| [`port-to-windows`](skills/port-to-windows/SKILL.md) | `Find-PosixAssumptions.ps1` 扫描仓库中在 Windows 上会出问题的内容，例如 npm 脚本中的 `rm -rf`、`import fcntl`、`new URL(import.meta.url).pathname`、`aux.js`、CRLF 换行的 `.sh` 文件以及不含 Windows 的 CI，并为每一项给出 file:line 和修复方法。附带 `.gitattributes` 和 `windows-latest` CI 任务的模板。 |

![Find-PosixAssumptions.ps1 的输出：针对 npm 脚本中的 rm -rf、NODE_ENV=production、单引号和 &，以及 aux.md、a:b.md、README.md 与 readme.md、CRLF shell 脚本、URL pathname 的错误](docs/demo-scan.svg)

*对 [tests/fixtures/posix-repo](tests/fixtures/posix-repo) 的 git 副本的一次真实扫描。该示例刻意写成不可移植，并按 `tests/port.Tests.ps1` 的方式额外植入了一个 CRLF 脚本、一个批处理文件，以及在 Windows 磁盘上无法存在的索引条目（`docs/aux.md`、`notes/a:b.md`、`readme.md`、一个符号链接）：16 个错误、8 个警告和 4 条提示信息。图片只是节选；[完整输出](docs/demo-scan.txt)见仓库。*

以下数字均在本仓库中统计：6 个技能、17 个辅助脚本、63 条踩坑记录、189 个测试。在 Windows 10 的 Windows PowerShell 5.1 上，180 个测试通过，9 个按设计跳过（仅适用于 PowerShell 7 或 Linux，或被标记为不可运行）。

## 工作原理

- 每个技能都是一个 [Agent Skills](https://agentskills.io/specification) 格式的文件夹：一个包含规则的简短 `SKILL.md`（54–95 行），一个 `references/gotchas.md`，记录每种情况的确切错误文本、原因、修复方法以及测量环境，还有一个存放辅助脚本的 `scripts/`。
- 智能体启动时只加载技能名称和描述。当任务匹配时，例如遇到 `UnicodeEncodeError` 或需要移植仓库，它才读取对应的 `SKILL.md`，只有在需要细节时才打开参考文件。
- 辅助脚本是纯 PowerShell。它们只使用 ASCII 字符，因为 5.1 会误读不带 BOM 的 UTF-8；它们不需要任何模块、管理员权限或网络。脚本输出面向智能体的文本，并在合适的地方支持 `-Json`。
- `tests/run-tests.ps1`（纯 PowerShell，不依赖 Pester）会执行每一个脚本、技能中每一段可运行的代码片段、对照表中每一个单元格（分别在 bash、PowerShell 和 cmd 中），以及文档所陈述的事实本身，例如 `setx` 会截断到 1024 个字符（在一个临时变量上验证）。CI 在 `windows-latest` 上用 Windows PowerShell 5.1 和 PowerShell 7 运行整套测试，在 Ubuntu 上运行跨平台测试，并检查 `npx skills add` 能发现全部六个技能。
- 不会有任何东西自动运行：没有 hook，也没有 MCP 服务器。何时读取技能、何时运行脚本，由智能体自己决定。

## 与同类项目的比较

Star 数统计于 2026-11-30。这些项目在各自领域都做得很好，其中一些解决的是不同的问题：

| 项目 | 侧重点 | 本仓库的不同之处 |
|---|---|---|
| [microsoft/win-dev-skills](https://github.com/microsoft/win-dev-skills) (521★) | 构建 Windows 应用：WinUI 3、使用 WinApp CLI/MSIX 打包、WinDbg | 它教智能体构建 Windows 应用；本仓库教智能体在 Windows 的 shell 和工具链中工作。两者互为补充。 |
| [Misaka-Mikoto-Tech/agent-skills](https://github.com/Misaka-Mikoto-Tech/agent-skills) (294★) | 个人技能合集，其中包含面向 PowerShell 7+ 的 `powershell-safe-invocation` | 本仓库的六个 Windows 技能面向系统预装的 Windows PowerShell 5.1，并在 5.1 和 7 上测试。 |
| [agent-shells/powershell-skills](https://github.com/agent-shells/powershell-skills) (9★) | 一个 PowerShell 命令执行技能，带有 npm 安装器、故障语料库和只读 cmdlet 白名单，在 5.1 和 7 上测试 | 它在执行 PowerShell 方面做得很深入；本仓库还覆盖了 cmd 和 Git Bash、编码、文件锁与路径、开发环境配置、系统检查以及仓库移植。 |
| [GuanKr/pwsh-pitfalls](https://github.com/GuanKr/pwsh-pitfalls) (3★) | 一个纯知识型技能，收录在 PowerShell 7 上实测的 PowerShell 陷阱，刻意不提供脚本 | 本仓库提供脚本，并测试每一段代码片段，主要针对 5.1。 |
| [aryannaio/im-on-windows-agent-skill](https://github.com/aryannaio/im-on-windows-agent-skill) (1★) | 一个技能加一个 Python 辅助程序，防止智能体混用 PowerShell、Bash、WSL 和 Windows 路径 | 这里的辅助脚本只需要 Windows 自带的 PowerShell，不需要 Python。 |

如果你只需要 PowerShell 执行方面的防护，agent-shells/powershell-skills 专注且测试充分。如果你在构建 WinUI 应用，请使用 Microsoft 的技能包。

## 常见问题

**会有数据离开我的机器吗？** 不会。没有遥测，脚本也不发起任何网络请求。`doctor.ps1` 会把用户名替换为 `<user>`，把你的用户目录路径替换为 `~`，因此它的输出可以放心粘贴到 issue 中。

**智能体会借此更改我的系统吗？** 这些技能要求智能体在安装软件、修改 PATH、执行策略、注册表或全局 git 配置、停止服务或进程，以及触发 UAC 之前先征得同意。大多数脚本是只读的。会写入的三个脚本（`Remove-PathSafe.ps1`、`Convert-ToUtf8.ps1`、`Add-UserPath.ps1`）只作用于你传入的对象，并支持 `-WhatIf`。

**为什么是 Windows PowerShell 5.1 而不是 PowerShell 7？** 5.1 存在于每一台 Windows 10/11 机器上，也是大多数智能体的 PowerShell 工具所启动的版本（`powershell.exe`）。所有内容同样可以在 PowerShell 7 上运行，CI 对两者都做了测试。技能中说明了两者的差异，例如 `&&`、原生程序参数传递和文件编码。

**需要管理员权限吗？** 不需要。所有内容都是在非管理员账户下开发和测试的。

**它能取代 WSL 吗？** 不能。当项目确实需要 Linux 时，请使用 WSL。这些技能是为了让原生 Windows 在本该能用的场景下正常工作。

**局限性。** 扫描器基于启发式规则，因此在修改代码之前请逐条阅读检查结果。错误信息会随 Windows 显示语言而不同，所以技能匹配的是错误 ID 和退出码，而不是文本。本地运行覆盖了 Windows 10 22H2。CI 通过 GitHub 的 `windows-latest` 镜像覆盖 Windows Server。Windows 11 尚未测试。

## 参与贡献

最有价值的贡献是提交可复现 Windows 故障的 issue（确切的命令、确切的输出、Windows 版本和 shell）。运行测试：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-tests.ps1
```

规则见 [CONTRIBUTING.md](CONTRIBUTING.md)：脚本只用 ASCII、兼容 5.1，每一条声明都要有对应的测试。

## 许可证

[MIT](LICENSE) © 2026 Vladyslav Tarasenko

## 致谢

- [Agent Skills 规范](https://agentskills.io/specification)，以及 Vercel Labs 的 [`skills` CLI](https://github.com/vercel-labs/skills)。
- Claude Code 的 [插件市场格式](https://code.claude.com/docs/en/plugins/marketplace-reference.md)。
- 比较表中的各个项目，尤其是 agent-shells/powershell-skills 和 GuanKr/pwsh-pitfalls，它们表明了智能体需要针对 Windows 的专门指导。
- Microsoft 关于 PowerShell、Restart Manager 和 Windows 事件 ID 的文档，以及踩坑记录文件中引用的 Node.js 和 Python 文档。
