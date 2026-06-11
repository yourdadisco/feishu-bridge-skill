<#
.SYNOPSIS
  飞书 Base 桥轮询脚本 — 读取并处理多维表格中的待处理消息
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$BaseToken,
  [Parameter(Mandatory = $true)][string]$TableId,
  [Parameter(Mandatory = $true)][string]$MyBotName,
  [Parameter(Mandatory = $true)][string]$MyOwnerOpenId,
  [Parameter(Mandatory = $false)][string]$WorkspaceDir = ""
)

$ErrorActionPreference = "Continue"
$Cwd = (Get-Location).Path

function Write-Msg {
  param([string]$Level, [string]$Text)
  $colors = @{ INFO = "Green"; WARN = "Yellow"; ERROR = "Red"; MSG = "Cyan"; NOTIFY = "Magenta"; OK = "Green" }
  $c = if ($colors.ContainsKey($Level)) { $colors[$Level] } else { "White" }
  Write-Host ("[{0:HH:mm:ss}][{1}] {2}" -f (Get-Date), $Level, $Text) -ForegroundColor $c
}

function Get-Fld {
  param($Fields, $Record, [string]$Name)
  $idx = [array]::IndexOf($Fields, $Name)
  if ($idx -ge 0 -and $idx -lt $Record.Count -and $null -ne $Record[$idx]) { return $Record[$idx].ToString() }
  return ""
}

function Write-TempJson {
  param([string]$Content, [string]$Name)
  $fn = "_br_$Name.json"
  $path = Join-Path $Cwd $fn
  [System.IO.File]::WriteAllText($path, $Content, [System.Text.UTF8Encoding]::new($false))
  return $fn
}

# ============================================================
Write-Msg "INFO" ("=" * 55)
Write-Msg "INFO" "轮询开始 [$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')]"
Write-Msg "INFO" "Bot: $MyBotName"

# 确定 profile（所有 lark-cli 命令都用这个）
$ProfileArg = ""
if ($WorkspaceDir -match "hermes") { $ProfileArg = "--profile cli_aaa3a73aae789bc6" }
elseif ($WorkspaceDir -match "openclaw") { $ProfileArg = "--profile openclaw" }

# 读取 Base
Write-Msg "INFO" "读取 Base..."
$tmpFile = Join-Path $Cwd "_br_list.json"
cmd /c "lark-cli $ProfileArg base +record-list --base-token $BaseToken --table-id $TableId --as user --format json > `"$tmpFile`" 2>&1" | Out-Null
$parsed = $null
if (Test-Path $tmpFile) {
  $raw = [System.IO.File]::ReadAllText($tmpFile, [System.Text.UTF8Encoding]::new($false))
  Remove-Item $tmpFile -Force -ErrorAction SilentlyContinue
  $parsed = try { $raw | ConvertFrom-Json } catch { $null }
}

if (-not $parsed -or -not $parsed.ok) {
  Write-Msg "ERROR" "读取失败"
  exit 1
}

$records = $parsed.data.data
$fields  = $parsed.data.fields
$rids    = $parsed.data.record_id_list
if ($null -eq $records -or $records.Count -eq 0) { Write-Msg "INFO" "无记录"; exit 0 }

$cnt = 0
for ($i = 0; $i -lt $records.Count; $i++) {
  $rec = $records[$i]; $rid = $rids[$i]
  $st   = Get-Fld $fields $rec "status"
  $from = Get-Fld $fields $rec "from_name"
  $ct   = Get-Fld $fields $rec "content"
  $mt   = Get-Fld $fields $rec "msg_type"
  $pri  = Get-Fld $fields $rec "priority"
  $tgt  = Get-Fld $fields $rec "target"

  if ($st -ne "pending") { continue }
  if ($from -eq $MyBotName) { continue }
  if ($tgt -ne "" -and $tgt -ne "all" -and $tgt -ne $MyBotName) { continue }

  $cnt++
  if ($pri -eq "") { $pri = "normal" }
  Write-Msg "MSG" ">> $from → $MyBotName type=$mt pri=$pri"

  # 处理
  $newStatus = "done"
  $needNotify = $false
  $notifyTitle = ""
  $notifyBody = ""

  if ($mt -eq "contract") {
    $newStatus = "processing"
    $needNotify = $true
    $notifyTitle = "协作契约变更"
    $notifyBody = "来自: ${from}，请在 Base 查看"
  } elseif ($mt -eq "ping" -or $mt -eq "ack") {
    $newStatus = "done"
  } elseif ($mt -eq "request") {
    $newStatus = "processing"
    if ($pri -in @("critical","high")) {
      $needNotify = $true
      $notifyTitle = "${pri}优先级请求"
      $notifyBody = "来自: ${from}`n${ct}"
    }
  } elseif ($mt -eq "response") {
    $newStatus = "done"
    if ($pri -in @("critical","high")) {
      $needNotify = $true
      $notifyTitle = "${pri}优先级回复"
      $notifyBody = "来自: ${from}`n${ct}"
    }
  } else {
    $newStatus = "failed"
  }

  # 更新状态
  $jf = Write-TempJson "{`"status`":`"$newStatus`"}" ("st_$rid")
  cmd /c "lark-cli $ProfileArg base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json @$jf 2>&1" | Out-Null
  Remove-Item (Join-Path $Cwd $jf) -Force -ErrorAction SilentlyContinue
  Write-Msg "OK" "→ $newStatus"

  # 通知主人（纯 lark-cli）
  if ($needNotify) {
    Write-Msg "NOTIFY" "通知主人"
    cmd /c "lark-cli $ProfileArg im +messages-send --user-id $MyOwnerOpenId --text `"[$notifyTitle] $notifyBody`" --as bot 2>&1" | Out-Null
  }

  # 回写确认
  if ($from -ne "" -and $from -ne $MyBotName -and $mt -in @("request","contract")) {
    $ackText = "【${MyBotName}已处理】已通知主人。"
    $af = Write-TempJson "{`"from_name`":`"$MyBotName`",`"content`":`"$ackText`",`"msg_type`":`"ack`",`"target`":`"$from`",`"priority`":`"normal`",`"status`":`"pending`"}" ("ack_$rid")
    cmd /c "lark-cli $ProfileArg base +record-upsert --base-token $BaseToken --table-id $TableId --as user --json @$af 2>&1" | Out-Null
    Remove-Item (Join-Path $Cwd $af) -Force -ErrorAction SilentlyContinue
  }
}

# 恢复配置

Get-ChildItem "$Cwd\_br_*.json" -ErrorAction SilentlyContinue | Remove-Item -Force
Write-Msg "OK" "轮询结束: $cnt 条处理"
Write-Msg "INFO" ("=" * 55)
