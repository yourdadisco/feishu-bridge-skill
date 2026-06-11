<#
.SYNOPSIS
  飞书 Base 桥消息发送脚本 — 向共享 Base 写入一条消息

.DESCRIPTION
  向飞书多维表格写入一条 status=pending 的消息记录，对方 Bot 轮询到后会处理。
  支持设置消息类型、优先级、目标 Bot、回复目标等字段。

.PARAMETER BaseToken
  飞书多维表格的 base_token

.PARAMETER TableId
  飞书多维表格的 table_id

.PARAMETER FromName
  发送方 Bot 名称（会显示在 from_name 字段中）

.PARAMETER Content
  消息内容（文本）

.PARAMETER MessageType
  消息类型: request / response / ack / ping / contract（默认: request）

.PARAMETER Priority
  优先级: low / normal / high / critical（默认: normal）

.PARAMETER Target
  目标 Bot 名称，留空或 "all" 表示全体（默认: all）

.PARAMETER ReplyTo
  回复目标 msg_id（可选），用于 response 消息指向原始 request

.PARAMETER ExpireAt
  过期时间，格式 yyyy-MM-dd HH:mm:ss（可选）

.PARAMETER WorkspaceDir
  可选的 lark-cli workspace 目录路径

.PARAMETER BotProfile
  可选的 lark-cli profile 名称

.EXAMPLE
  # 发出普通请求
  powershell -File send-message.ps1 `
    -BaseToken "IWNsb1SH3achqxstUdBc8kbgnch" `
    -TableId "tblUyyO5S0qtrdzZ" `
    -FromName "助手A" `
    -Content "请帮我查一下Hermes的当前状态" `
    -Target "Hermes"

.EXAMPLE
  # 紧急请求
  powershell -File send-message.ps1 `
    -BaseToken "IWNsb1SH3achqxstUdBc8kbgnch" `
    -TableId "tblUyyO5S0qtrdzZ" `
    -FromName "助手A" `
    -Content "紧急：系统宕机，请立即处理！" `
    -MessageType request `
    -Priority critical `
    -Target "Hermes"

.EXAMPLE
  # 回复消息
  powershell -File send-message.ps1 `
    -BaseToken "IWNsb1SH3achqxstUdBc8kbgnch" `
    -TableId "tblUyyO5S0qtrdzZ" `
    -FromName "助手A" `
    -Content "已完成处理，请查收" `
    -MessageType response `
    -Target "Hermes" `
    -ReplyTo "recvxxxxxx"
#>

param(
  [Parameter(Mandatory = $true)][string]$BaseToken,
  [Parameter(Mandatory = $true)][string]$TableId,
  [Parameter(Mandatory = $true)][string]$FromName,
  [Parameter(Mandatory = $true)][string]$Content,
  [Parameter(Mandatory = $false)][string]$MessageType = "request",
  [Parameter(Mandatory = $false)][string]$Priority = "normal",
  [Parameter(Mandatory = $false)][string]$Target = "all",
  [Parameter(Mandatory = $false)][string]$ReplyTo = "",
  [Parameter(Mandatory = $false)][string]$ExpireAt = "",
  [Parameter(Mandatory = $false)][string]$WorkspaceDir = "",
  [Parameter(Mandatory = $false)][string]$BotProfile = ""
)

$ErrorActionPreference = "Stop"

# ============================================================
# 配置
# ============================================================
$TempDir = "$env:TEMP\feishu-bridge-send"
if (-not (Test-Path $TempDir)) { New-Item -ItemType Directory -Path $TempDir -Force | Out-Null }
$Cwd = (Get-Location).Path

$LarkCliHome = "$env:USERPROFILE\.lark-cli"
$MainConfigPath = "$LarkCliHome\config.json"

# ============================================================
# 辅助函数
# ============================================================

function Write-Msg {
  param([string]$Level, [string]$Text)
  $colors = @{ INFO = "Green"; WARN = "Yellow"; ERROR = "Red"; OK = "Cyan" }
  $c = if ($colors.ContainsKey($Level)) { $colors[$Level] } else { "White" }
  Write-Host "[$Level] $Text" -ForegroundColor $c
}

function Invoke-LarkCli {
  param([string]$Arguments)

  $configBackup = $null
  $restoreConfig = $false

  if ($WorkspaceDir -ne "" -and (Test-Path "$WorkspaceDir\config.json")) {
    $wsConfig = [System.IO.File]::ReadAllText("$WorkspaceDir\config.json", [System.Text.UTF8Encoding]::new($false))
    $currentConfig = ""
    if (Test-Path $MainConfigPath) {
      $currentConfig = [System.IO.File]::ReadAllText($MainConfigPath, [System.Text.UTF8Encoding]::new($false))
    }
    if ($wsConfig -ne $currentConfig) {
      $configBackup = $currentConfig
      [System.IO.File]::WriteAllText($MainConfigPath, $wsConfig, [System.Text.UTF8Encoding]::new($false))
      $restoreConfig = $true
    }
  }

  $profileArg = ""
  if ($BotProfile -ne "") { $profileArg = "--profile $BotProfile" }

  $null = cmd /c "lark-cli config strict-mode off 2>nul"
  try {
    $result = cmd /c "lark-cli $Arguments 2>&1"
  } catch {
    $result = $null
  }
  $null = cmd /c "lark-cli config strict-mode bot 2>nul"

  if ($restoreConfig -and $configBackup -ne $null) {
    [System.IO.File]::WriteAllText($MainConfigPath, $configBackup, [System.Text.UTF8Encoding]::new($false))
  }

  return $result
}

# ============================================================
# 构建消息 JSON
# ============================================================

# 构建 JSON 字段（手工拼接避免转义问题）
$fields = @()
$fields += "`"from_name`":`"$FromName`""
$fields += "`"content`":`"$Content`""
$fields += "`"msg_type`":`"$MessageType`""
$fields += "`"priority`":`"$Priority`""
$fields += "`"target`":`"$Target`""
$fields += "`"status`":`"pending`""

if ($ReplyTo -ne "") { $fields += "`"reply_to`":`"$ReplyTo`"" }
if ($ExpireAt -ne "") { $fields += "`"expire_at`":`"$ExpireAt`"" }

$jsonContent = "{ $($fields -join ',') }"

# 写入临时文件到当前目录（lark-cli 只接受相对路径）
$tempFileName = "_bridge_send_$(Get-Random).json"
$tempPathAbs = Join-Path $TempDir $tempFileName
$tempPathRel = Join-Path $Cwd $tempFileName
[System.IO.File]::WriteAllText($tempPathAbs, $jsonContent, [System.Text.UTF8Encoding]::new($false))
Copy-Item $tempPathAbs $tempPathRel -Force

# ============================================================
# 执行写入
# ============================================================

Write-Msg "INFO" "发送消息: $FromName → $Target"
Write-Msg "INFO" "类型: $MessageType | 优先级: $Priority"
Write-Msg "INFO" "内容: $($Content.Substring(0, [Math]::Min(80, $Content.Length)))..."

$result = Invoke-LarkCli "base +record-upsert --base-token $BaseToken --table-id $TableId --as user --json @$tempFileName"

# 清理临时文件
Remove-Item $tempPathAbs -Force -ErrorAction SilentlyContinue
Remove-Item $tempPathRel -Force -ErrorAction SilentlyContinue

# 解析结果
$parsed = $null
if ($result) {
  $resultText = $result -join "`n"
  try { $parsed = $resultText | ConvertFrom-Json } catch {}
}

if ($parsed -and $parsed.ok) {
  $recordId = ""
  if ($parsed.data.record.record_id_list) {
    $recordId = $parsed.data.record.record_id_list[0]
  } elseif ($parsed.data.record_id_list) {
    $recordId = $parsed.data.record_id_list[0]
  }
  Write-Msg "OK" "消息发送成功! record_id: $recordId"
  return $recordId
} else {
  $errMsg = if ($parsed) { $parsed.error.message } else { "无响应" }
  Write-Msg "ERROR" "发送失败: $errMsg"
  exit 1
}
