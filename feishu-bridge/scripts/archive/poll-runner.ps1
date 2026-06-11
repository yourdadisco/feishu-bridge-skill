# poll-runner.ps1 - lightweight version without cmd /c
param(
  [string]$BaseToken = "IWNsb1SH3achqxstUdBc8kbgnch",
  [string]$TableId = "tblUyyO5S0qtrdzZ",
  [string]$MyBotName = "助手A",
  [string]$MyUserOpenId = "ou_889a92edc54b64d9a22959db779c4fb8"
)

$ErrorActionPreference = "Stop"

$nowStr = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
Write-Host "[POLL] 轮询 $nowStr" -ForegroundColor Cyan

# Set env var to suppress strict mode prompt
$env:LARK_CLI_STRICT = "off"
lark-cli config strict-mode off 2>&1 | Out-Null

# 1. Read all records
Write-Host "[INFO] 读取 Base 记录..." -ForegroundColor Green
$listResult = lark-cli base +record-list --base-token $BaseToken --table-id $TableId --as user --format json 2>&1
$listParsed = $listResult | ConvertFrom-Json

if (-not $listParsed.ok) {
  Write-Host "[ERROR] 读取 Base 失败: $($listParsed.error.message)" -ForegroundColor Red
  exit 1
}

$records = $listParsed.data.data
$fieldNames = $listParsed.data.fields
$recordIds = $listParsed.data.record_id_list

if ($null -eq $records -or $records.Count -eq 0) {
  Write-Host "[INFO] Base 中无记录" -ForegroundColor Green
  # restore bot mode
  lark-cli config strict-mode bot 2>&1 | Out-Null
  exit 0
}

# 2. Find pending messages
$pendingCount = 0
for ($i = 0; $i -lt $records.Count; $i++) {
  $record = $records[$i]
  $rid = $recordIds[$i]

  $statusIdx = [array]::IndexOf($fieldNames, "status")
  $fromIdx = [array]::IndexOf($fieldNames, "from_name")
  $contentIdx = [array]::IndexOf($fieldNames, "content")
  $msgTypeIdx = [array]::IndexOf($fieldNames, "msg_type")
  $priorityIdx = [array]::IndexOf($fieldNames, "priority")
  $targetIdx = [array]::IndexOf($fieldNames, "target")

  $status = ""
  $fromName = ""
  $content = ""
  $msgType = ""
  $priority = "normal"
  $target = ""

  if ($statusIdx -ge 0 -and $statusIdx -lt $record.Count) { $status = $record[$statusIdx] }
  if ($fromIdx -ge 0 -and $fromIdx -lt $record.Count) { $fromName = $record[$fromIdx] }
  if ($contentIdx -ge 0 -and $contentIdx -lt $record.Count) { $content = $record[$contentIdx] }
  if ($msgTypeIdx -ge 0 -and $msgTypeIdx -lt $record.Count) { $msgType = $record[$msgTypeIdx] }
  if ($priorityIdx -ge 0 -and $priorityIdx -lt $record.Count) { $priority = $record[$priorityIdx] }
  if ($targetIdx -ge 0 -and $targetIdx -lt $record.Count) { $target = $record[$targetIdx] }

  if ($status -ne "pending") { continue }
  if ($fromName -eq $MyBotName) {
    Write-Host "[INFO] 跳过自己的消息: $rid" -ForegroundColor Green
    continue
  }
  if ($target -ne "" -and $target -ne "all" -and $target -ne $MyBotName) {
    Write-Host "[INFO] 跳过非目标消息 (target=$target): $rid" -ForegroundColor Green
    continue
  }

  $pendingCount++

  Write-Host ""
  Write-Host ("=" * 50) -ForegroundColor Cyan
  Write-Host "[处理] #$rid | from=$fromName | type=$msgType | priority=$priority" -ForegroundColor Yellow

  switch ($msgType) {
    "contract" {
      Write-Host ""
      Write-Host "╔══════════════════════════════════════════╗" -ForegroundColor Magenta
      Write-Host "║       协作契约变更通知                    ║" -ForegroundColor Magenta
      Write-Host "║  对方: $fromName" -ForegroundColor Magenta
      Write-Host "║  请人工审核后确认/拒绝" -ForegroundColor Magenta
      Write-Host "╚══════════════════════════════════════════╝" -ForegroundColor Magenta

      lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json '{"status":"processing"}' 2>&1 | Out-Null
      $notifyMsg = "【协作契约变更】$fromName 修改了协作协议\n\n请在 Base 中查看并人工确认\nhttps://my.feishu.cn/base/$BaseToken"
      lark-cli im +messages-send --user-id $MyUserOpenId --text $notifyMsg --as bot 2>&1 | Out-Null
      Write-Host "[NOTIFY] 已通过飞书通知本人：契约变更" -ForegroundColor Red
    }
    "ping" {
      Write-Host "[INFO] 收到 $fromName 心跳" -ForegroundColor Green
      lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json '{"status":"done"}' 2>&1 | Out-Null
    }
    "ack" {
      Write-Host "[INFO] 收到 $fromName 的回执确认" -ForegroundColor Green
      lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json '{"status":"done"}' 2>&1 | Out-Null
    }
    "request" {
      Write-Host ""
      Write-Host ("╔" + ("═" * 48) + "╗") -ForegroundColor Yellow
      Write-Host ("║  [TASK] $fromName → $MyBotName") -ForegroundColor Yellow
      Write-Host ("╠" + ("═" * 48) + "╣") -ForegroundColor Yellow
      Write-Host ("║  $content") -ForegroundColor Yellow
      Write-Host ("╚" + ("═" * 48) + "╝") -ForegroundColor Yellow

      lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json '{"status":"processing"}' 2>&1 | Out-Null

      if ($priority -in @("critical", "high")) {
        $notifyMsg = "【Base桥通知·$priority】$fromName → 助手A\n\n$content"
        lark-cli im +messages-send --user-id $MyUserOpenId --text $notifyMsg --as bot 2>&1 | Out-Null
        Write-Host "[NOTIFY] 优先级 $priority — 已通过飞书通知本人" -ForegroundColor Red
      }
    }
    "response" {
      Write-Host ""
      Write-Host ("╔" + ("═" * 48) + "╗") -ForegroundColor Green
      Write-Host ("║  [REPLY] $fromName") -ForegroundColor Green
      Write-Host ("╠" + ("═" * 48) + "╣") -ForegroundColor Green
      Write-Host ("║  $content") -ForegroundColor Green
      Write-Host ("╚" + ("═" * 48) + "╝") -ForegroundColor Green

      lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json '{"status":"done"}' 2>&1 | Out-Null

      if ($priority -in @("critical", "high")) {
        $notifyMsg = "【Base桥·回复】$fromName 回复了您的请求\n\n$content"
        lark-cli im +messages-send --user-id $MyUserOpenId --text $notifyMsg --as bot 2>&1 | Out-Null
        Write-Host "[NOTIFY] 已通过飞书通知本人：回复到达" -ForegroundColor Red
      }
    }
    default {
      Write-Host "[WARN] 未知消息类型: $msgType" -ForegroundColor Yellow
      lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json '{"status":"failed"}' 2>&1 | Out-Null
    }
  }
}

# Restore bot mode
lark-cli config strict-mode bot 2>&1 | Out-Null

if ($pendingCount -eq 0) {
  Write-Host "[INFO] 无来自对方的新消息" -ForegroundColor Green
}
Write-Host "[INFO] 轮询完成" -ForegroundColor Green
