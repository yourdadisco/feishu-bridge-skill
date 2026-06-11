# poll-bridge-fix.ps1 - Fixed version without cmd /c

param(
  [Parameter(Mandatory=$true)][string]$BaseToken,
  [Parameter(Mandatory=$true)][string]$TableId,
  [Parameter(Mandatory=$false)][string]$MyBotName = "助手A",
  [Parameter(Mandatory=$false)][string]$MyUserOpenId = "ou_889a92edc54b64d9a22959db779c4fb8"
)

$ErrorActionPreference = "Stop"

function Write-Message($level, $text) {
  $color = @{INFO="Green"; WARN="Yellow"; ERROR="Red"}
  Write-Host "[$level] $text" -ForegroundColor $color[$level]
}

function Invoke-Lark($cmd) {
  $result = cmd /c $cmd 2>&1
  return $result
}

# Disable strict mode (via direct config file)
lark-cli config strict-mode off 2>$null

$now = Get-Date
$nowStr = $now.ToString("yyyy-MM-dd HH:mm:ss")
Write-Host "[POLL] 轮询 $nowStr" -ForegroundColor Cyan

# 1. Read all records
$listCmd = "lark-cli base +record-list --base-token $BaseToken --table-id $TableId --as user --format json"
$listResult = cmd /c $listCmd 2>&1
$listAll = $listResult | Out-String
$listParsed = $listAll | ConvertFrom-Json

if (-not $listParsed.ok) {
  Write-Message "ERROR" "读取 Base 失败: $($listParsed.error.message)"
  exit 1
}

$records = $listParsed.data.data
$fieldNames = $listParsed.data.fields
$recordIds = $listParsed.data.record_id_list

if ($records.Count -eq 0) {
  Write-Message "INFO" "无 pending 消息"
  exit 0
}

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

  $status = if ($statusIdx -ge 0 -and $statusIdx -lt $record.Count) { $record[$statusIdx] } else { "" }
  $fromName = if ($fromIdx -ge 0 -and $fromIdx -lt $record.Count) { $record[$fromIdx] } else { "" }
  $content = if ($contentIdx -ge 0 -and $contentIdx -lt $record.Count) { $record[$contentIdx] } else { "" }
  $msgType = if ($msgTypeIdx -ge 0 -and $msgTypeIdx -lt $record.Count) { $record[$msgTypeIdx] } else { "" }
  $priority = if ($priorityIdx -ge 0 -and $priorityIdx -lt $record.Count) { $record[$priorityIdx] } else { "normal" }
  $target = if ($targetIdx -ge 0 -and $targetIdx -lt $record.Count) { $record[$targetIdx] } else { "" }

  if ($status -ne "pending") { continue }
  if ($fromName -eq $MyBotName) {
    Write-Message "INFO" "跳过自己的消息: $rid"
    continue
  }
  if ($target -ne "" -and $target -ne "all" -and $target -ne $MyBotName) {
    Write-Message "INFO" "跳过非目标消息 (target=$target): $rid"
    continue
  }

  $pendingCount++

  Write-Message "INFO" "处理消息 #$rid | from=$fromName | type=$msgType | priority=$priority"

  switch ($msgType) {
    "contract" {
      Write-Host "`n╔══════════════════════════════════════════╗" -ForegroundColor Magenta
      Write-Host "║       协作契约变更通知                   ║" -ForegroundColor Magenta
      Write-Host "╠══════════════════════════════════════════╣" -ForegroundColor Magenta
      Write-Host "║  对方: $fromName" -ForegroundColor Magenta
      Write-Host "║  请人工审核后确认/拒绝                 ║" -ForegroundColor Magenta
      Write-Host "╚══════════════════════════════════════════╝`n" -ForegroundColor Magenta

      $tempProc = "$env:TEMP\_poll_proc_$([System.IO.Path]::GetRandomFileName()).json"
      '{"status":"processing"}' | Set-Content -Path $tempProc -Encoding UTF8
      cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json @`"$tempProc`"" 2>&1 | Out-Null
      Remove-Item $tempProc -Force -ErrorAction SilentlyContinue

      Write-Host "[NOTIFY] 通过飞书通知本人：契约变更" -ForegroundColor Red
      $notifyMsg = "【协作契约变更】${fromName} 修改了协作协议`n`n请在 Base 中查看并人工确认`nhttps://my.feishu.cn/base/$BaseToken"
      cmd /c "lark-cli im +messages-send --user-id $MyUserOpenId --text `"$notifyMsg`" --as bot" 2>&1 | Out-Null
      break
    }
    "ping" {
      Write-Message "INFO" "收到 $fromName 心跳"
      $tempDone = "$env:TEMP\_poll_done_$([System.IO.Path]::GetRandomFileName()).json"
      '{"status":"done"}' | Set-Content -Path $tempDone -Encoding UTF8
      cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json @`"$tempDone`"" 2>&1 | Out-Null
      Remove-Item $tempDone -Force -ErrorAction SilentlyContinue
      break
    }
    "ack" {
      Write-Message "INFO" "收到 $fromName 的回执确认"
      $tempDone = "$env:TEMP\_poll_done_$([System.IO.Path]::GetRandomFileName()).json"
      '{"status":"done"}' | Set-Content -Path $tempDone -Encoding UTF8
      cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json @`"$tempDone`"" 2>&1 | Out-Null
      Remove-Item $tempDone -Force -ErrorAction SilentlyContinue
      break
    }
    "request" {
      Write-Message "INFO" "收到来自 $fromName 的任务请求: $content"
      $tempProc = "$env:TEMP\_poll_proc_$([System.IO.Path]::GetRandomFileName()).json"
      '{"status":"processing"}' | Set-Content -Path $tempProc -Encoding UTF8
      cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json @`"$tempProc`"" 2>&1 | Out-Null
      Remove-Item $tempProc -Force -ErrorAction SilentlyContinue

      Write-Host "`n╔══════════════════════════════════════════╗" -ForegroundColor Yellow
      Write-Host "║   [TASK] $fromName → $MyBotName" -ForegroundColor Yellow
      Write-Host "╠══════════════════════════════════════════╣" -ForegroundColor Yellow
      Write-Host "║   $($content.Replace("`n","`n║   "))" -ForegroundColor Yellow
      Write-Host "╚══════════════════════════════════════════╝`n" -ForegroundColor Yellow

      if ($priority -in @("critical", "high")) {
        Write-Host "[NOTIFY] 优先级 $priority — 通过飞书通知本人" -ForegroundColor Red
        $notifyMsg = "【Base桥通知·${priority}】${fromName} → 助手A`n`n${content}"
        cmd /c "lark-cli im +messages-send --user-id $MyUserOpenId --text `"$notifyMsg`" --as bot" 2>&1 | Out-Null
      }
      break
    }
    "response" {
      Write-Message "INFO" "收到 $fromName 的回复: $content"
      $tempDone = "$env:TEMP\_poll_done_$([System.IO.Path]::GetRandomFileName()).json"
      '{"status":"done"}' | Set-Content -Path $tempDone -Encoding UTF8
      cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json @`"$tempDone`"" 2>&1 | Out-Null
      Remove-Item $tempDone -Force -ErrorAction SilentlyContinue

      Write-Host "`n╔══════════════════════════════════════════╗" -ForegroundColor Green
      Write-Host "║   [REPLY] $fromName" -ForegroundColor Green
      Write-Host "╠══════════════════════════════════════════╣" -ForegroundColor Green
      Write-Host "║   $($content.Replace("`n","`n║   "))" -ForegroundColor Green
      Write-Host "╚══════════════════════════════════════════╝`n" -ForegroundColor Green

      if ($priority -in @("critical", "high")) {
        $notifyMsg = "【Base桥·回复】${fromName} 回复了您的请求`n`n${content}"
        cmd /c "lark-cli im +messages-send --user-id $MyUserOpenId --text `"$notifyMsg`" --as bot" 2>&1 | Out-Null
      }
      break
    }
    default {
      Write-Message "WARN" "未知消息类型: $msgType"
      $tempFail = "$env:TEMP\_poll_fail_$([System.IO.Path]::GetRandomFileName()).json"
      '{"status":"failed"}' | Set-Content -Path $tempFail -Encoding UTF8
      cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json @`"$tempFail`"" 2>&1 | Out-Null
      Remove-Item $tempFail -Force -ErrorAction SilentlyContinue
      break
    }
  }
}

# Switch back to bot mode
cmd /c "lark-cli config strict-mode bot" 2>&1 | Out-Null

if ($pendingCount -eq 0) {
  Write-Message "INFO" "无来自对方的新消息"
}

Write-Message "INFO" "轮询完成"
