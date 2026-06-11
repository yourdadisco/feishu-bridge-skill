<#
.SYNOPSIS
  启动 Bot Agent 的持久化后台轮询 — 让 agent 关闭后轮询仍在运行

.DESCRIPTION
  为指定的 Bot 创建开机自启的后台轮询进程，即使 agent 关闭、电脑重启，
  轮询也会自动恢复。每个 Bot 只需要执行一次此脚本。

.PARAMETER MyBotName
  Bot 名称（如 "Hermes"、"助手A"）

.PARAMETER BaseToken
  飞书多维表格 base_token

.PARAMETER TableId
  飞书多维表格 table_id

.PARAMETER MyOwnerOpenId
  Bot 主人的飞书 OpenID，用于通知

.PARAMETER WorkspaceDir
  lark-cli workspace 目录路径

.EXAMPLE
  # Hermes 启用后台轮询
  powershell -ExecutionPolicy Bypass -File start-agent-polling.ps1 `
    -MyBotName "Hermes" `
    -BaseToken "IWNsb1SH3achqxstUdBc8kbgnch" `
    -TableId "tblUyyO5S0qtrdzZ" `
    -MyOwnerOpenId "ou_65c457013551208447f35f4c21530af7" `
    -WorkspaceDir "$env:USERPROFILE\.lark-cli\hermes"

.EXAMPLE
  # 助手A（OpenClaw）启用后台轮询
  powershell -ExecutionPolicy Bypass -File start-agent-polling.ps1 `
    -MyBotName "助手A" `
    -BaseToken "IWNsb1SH3achqxstUdBc8kbgnch" `
    -TableId "tblUyyO5S0qtrdzZ" `
    -MyOwnerOpenId "ou_889a92edc54b64d9a22959db779c4fb8" `
    -WorkspaceDir "$env:USERPROFILE\.lark-cli\openclaw"
#>

param(
  [Parameter(Mandatory = $true)][string]$MyBotName,
  [Parameter(Mandatory = $true)][string]$BaseToken,
  [Parameter(Mandatory = $true)][string]$TableId,
  [Parameter(Mandatory = $true)][string]$MyOwnerOpenId,
  [Parameter(Mandatory = $true)][string]$WorkspaceDir
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

# 避免 bot 名里有中文导致路径问题，用 "Bot_$MyBotName" 做标签
$safeName = "Bot_$MyBotName"

# ============================================================
# 1. 创建持续轮询脚本
# ============================================================
Write-Host "[1/3] 创建轮询脚本..." -ForegroundColor Yellow

$pollScriptContent = @"
# Feishu Bridge 后台轮询 - $MyBotName
# 由 start-agent-polling.ps1 自动生成
# 每 30 秒扫描一次 Base，处理待处理消息
`$ScriptDir = '$ScriptDir'
`$PollScript = Join-Path `$ScriptDir 'poll-bridge.ps1'

while (`$true) {
  try {
    # 设置控制台为 UTF-8，确保中文不乱码
    `$null = cmd /c "chcp 65001 >nul 2>&1"
    & `$PollScript -BaseToken '$BaseToken' -TableId '$TableId' -MyBotName '$MyBotName' -MyOwnerOpenId '$MyOwnerOpenId' -WorkspaceDir '$WorkspaceDir'
  } catch {
    # 静默处理错误，防止循环中断
  }
  Start-Sleep -Seconds 30
}
"@

# 写入到 C:\feishu-bridge (纯 ASCII 路径，避免中文编码问题)
$bridgeDir = "C:\feishu-bridge"
if (-not (Test-Path $bridgeDir)) { New-Item -ItemType Directory -Path $bridgeDir -Force | Out-Null }
$runnerPath = Join-Path $bridgeDir "runner_$safeName.ps1"
[System.IO.File]::WriteAllText($runnerPath, $pollScriptContent, [System.Text.UTF8Encoding]::new($true))
Write-Host "  ✅ 轮询脚本: $runnerPath" -ForegroundColor Green

# ============================================================
# 2. 创建 VBS 静默启动器
# ============================================================
Write-Host "[2/3] 创建静默启动器..." -ForegroundColor Yellow

$vbsContent = @"
Set WshShell = CreateObject("WScript.Shell")
' 2 = Minimized window (has console, preserves encoding)
WshShell.Run "powershell -ExecutionPolicy Bypass -File ""$runnerPath""", 2, False
"@

$vbsPath = Join-Path $ScriptDir "starter_$safeName.vbs"
[System.IO.File]::WriteAllText($vbsPath, $vbsContent, [System.Text.Encoding]::ASCII)
Write-Host "  ✅ VBS 启动器: $vbsPath" -ForegroundColor Green

# ============================================================
# 3. 添加到开机启动
# ============================================================
Write-Host "[3/3] 添加到开机启动..." -ForegroundColor Yellow

$startupDir = "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup"
$startupLink = Join-Path $startupDir "FeishuBridge-$safeName.vbs"
Copy-Item $vbsPath $startupLink -Force
Write-Host "  ✅ 开机启动: $startupLink" -ForegroundColor Green

# ============================================================
# 4. 立即启动轮询
# ============================================================
Write-Host "[⚡] 立即启动轮询..." -ForegroundColor Yellow

# 先杀掉同名的旧进程
Get-Process -Name "powershell" -ErrorAction SilentlyContinue | Where-Object {
  $_.CommandLine -match [regex]::Escape($safeName)
} | Stop-Process -Force -ErrorAction SilentlyContinue

# 启动新的
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = "wscript"
$psi.Arguments = "`"$vbsPath`""
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
[System.Diagnostics.Process]::Start($psi) | Out-Null

Write-Host ""
Write-Host "✅ $MyBotName 后台轮询已启动!" -ForegroundColor Green
Write-Host "   - 每 30 秒扫描一次 Base" -ForegroundColor Green
Write-Host "   - 开机自动运行" -ForegroundColor Green
Write-Host "   - 无需打开 agent 或 Claude Code" -ForegroundColor Green
Write-Host ""
Write-Host "管理命令:" -ForegroundColor Cyan
Write-Host "  停止: 任务管理器结束 powershell 进程" -ForegroundColor Gray
Write-Host "  移除开机启动: 删除 $startupLink" -ForegroundColor Gray
