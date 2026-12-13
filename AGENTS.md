# Project instructions

## Windows 与命令执行

- Windows 环境使用当前 PowerShell 7；不得调用 `powershell.exe`（当前机器会降级到 Windows PowerShell 5.1）。除非任务明确要求，不嵌套调用 `pwsh.exe`、`cmd.exe`、Git Bash、WSL 或其他 shell。
- 确需启动独立 PowerShell 7 进程时，使用 `pwsh.exe -NoLogo -NoProfile`，避免加载用户 profile 注入额外命令与配置。
- 直接使用 PowerShell 语法；避免 Unix 命令及 `cat`、`find`、`where` 等含义不明确的别名或同名程序。
- PowerShell 字符串和正则在无需变量展开时使用单引号；需要展开时使用双引号，相邻字符有歧义时写 `${name}`。双引号字符串内使用反引号而非反斜杠转义。
- 多行文本使用 PowerShell here-string，不使用 Bash heredoc（`<<EOF`）。
- 将 `foreach`、`if` 等语句块的输出接入管道时，使用 `& { ... } | ...` 包裹，不直接在 `}` 后接 `|`。
- 命令失败时先检查命令、路径、引号及退出码，不随意切换 shell。

## 检索

- 文本检索优先使用 `rg`，文件枚举优先使用 `rg --files`，按文件名查找使用 `rg --files | rg`。
- 不把含 `*` 的路径直接作为 `rg` 的 PATH 参数；文件类型筛选使用 `-g`，目录通配先用 `Get-ChildItem -Directory -Path` 展开为 `FullName` 后再传给 `rg`。
- `rg` 不可用时，使用 PowerShell 的 `Get-ChildItem` 和 `Select-String`；如需安装工具，先征求用户同意。
- `rg` 退出码 `1` 表示没有匹配结果，不视为执行错误。

## Delivery and validation

- 完成用户要求的方案后，将相关改动提交并推送到 GitHub，除非用户另有说明。
- 推送后使用 GitHub Actions 中的 **Build for Windows x64** workflow 验证；报告 workflow run 的结论和链接。若失败，检查日志并继续修复、推送和验证，直至成功或明确说明阻塞原因。
