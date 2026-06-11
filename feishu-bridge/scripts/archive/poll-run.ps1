# poll-run.ps1 - 手动轮询执行（修复版）
$ErrorActionPreference = "Stop"
$BaseToken = "IWNsb1SH3achqxstUdBc8kbgnch"
$TableId = "tblUyyO5S0qtrdzZ"
$MyBotName = "助手A"
$MyUserOpenId = "ou_889a92edc54b64d9a22959db779c4fb8"
$CliDir = "$env:USERPROFILE\Desktop\cli"

# 先切 strict-mode off
cmd /c "lark-cli config strict-mode off" 2>&1 | Out-Null

# 获取列表
Write-Host "[POLL] 轮询 $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor Cyan

$listResult = cmd /c "lark-cli base +record-list --base-token $BaseToken --table-id $TableId --as user --format json" 2>&1 | Out-String
$listParsed = $listResult | ConvertFrom-Json

if (-not $listParsed.ok) {
  Write-Host "[ERROR] 读取 Base 失败" -ForegroundColor Red
  exit 1
}

$records = $listParsed.data.data
$fieldNames = $listParsed.data.fields
$recordIds = $listParsed.data.record_id_list

if ($records.Count -eq 0) {
  Write-Host "[INFO] 无记录" -ForegroundColor Green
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
    Write-Host "[INFO] 跳过自己的消息: $rid" -ForegroundColor Yellow
    continue 
  }
  if ($target -ne "" -and $target -ne "all" -and $target -ne $MyBotName) {
    Write-Host "[INFO] 跳过非目标消息 (target=$target): $rid" -ForegroundColor Yellow
    continue
  }

  $pendingCount++
  Write-Host ""
  Write-Host "╔══════════════════════════════════════════╗" -ForegroundColor Yellow
  Write-Host "║  PENDING: rid=$rid  from=$fromName  type=$msgType" -ForegroundColor Yellow
  Write-Host "║  priority=$priority  target=$target" -ForegroundColor Yellow
  Write-Host "╠══════════════════════════════════════════╣" -ForegroundColor Yellow
  if ($content) { Write-Host "║  $($content.Replace("`n","`n║  "))" -ForegroundColor Yellow }
  Write-Host "╚══════════════════════════════════════════╝" -ForegroundColor Yellow

  switch ($msgType) {
    "contract" {
      # 契约变更 - 标记processing并通知本人
      Write-Host "[PROC] 契约变更: 标记processing + 通知本人" -ForegroundColor Magenta
      cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json '{\"status\":\"processing\"}'" 2>&1 | Out-Null
      $notifyMsg = "【协作契约变更】$fromName 修改了协作协议`n`n请在 Base 中查看并人工确认`nhttps://my.feishu.cn/base/$BaseToken"
      cmd /c "lark-cli im +messages-send --user-id $MyUserOpenId --text `"$notifyMsg`" --as bot" 2>&1 | Out-Null
      Write-Host "[NOTIFY] 已通知本人" -ForegroundColor Red
    }
    "ping" {
      Write-Host "[PROC] 心跳: 标记done" -ForegroundColor Gray
      cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json '{\"status\":\"done\"}'" 2>&1 | Out-Null
    }
    "ack" {
      Write-Host "[PROC] 回执: 标记done" -ForegroundColor Gray
      cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json '{\"status\":\"done\"}'" 2>&1 | Out-Null
    }
    "request" {
      Write-Host "[PROC] 任务请求: 标记processing + 输出任务" -ForegroundColor Yellow
      cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json '{\"status\":\"processing\"}'" 2>&1 | Out-Null
      
      Write-Host ""
      Write-Host "╔══════════════════════════════════════════╗" -ForegroundColor Yellow
      Write-Host "║   [TASK] $fromName → $MyBotName" -ForegroundColor Yellow
      Write-Host "╠══════════════════════════════════════════╣" -ForegroundColor Yellow
      Write-Host "║   $($content.Replace("`n","`n║   "))" -ForegroundColor Yellow
      Write-Host "╚══════════════════════════════════════════╝" -ForegroundColor Yellow

      if ($priority -in @("critical", "high")) {
        $notifyMsg = "【Base桥通知·$priority】$fromName → 助手A`n`n$content"
        cmd /c "lark-cli im +messages-send --user-id $MyUserOpenId --text `"$notifyMsg`" --as bot" 2>&1 | Out-Null
        Write-Host "[NOTIFY] 已通知本人" -ForegroundColor Red
      }
    }
    "response" {
      Write-Host "[PROC] 回复: 标记done + 输出内容" -ForegroundColor Green
      cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json '{\"status\":\"done\"}'" 2>&1 | Out-Null

      Write-Host ""
      Write-Host "╔══════════════════════════════════════════╗" -ForegroundColor Green
      Write-Host "║   [REPLY] $fromName" -ForegroundColor Green
      Write-Host "╠══════════════════════════════════════════╣" -ForegroundColor Green
      Write-Host "║   $($content.Replace("`n","`n║   "))" -ForegroundColor Green
      Write-Host "╚══════════════════════════════════════════╝" -ForegroundColor Green

      if ($priority -in @("critical", "high")) {
        $notifyMsg = "【Base桥·回复】$fromName 回复了您的请求`n`n$content"
        cmd /c "lark-cli im +messages-send --user-id $MyUserOpenId --text `"$notifyMsg`" --as bot" 2>&1 | Out-Null
        Write-Host "[NOTIFY] 已通知本人" -ForegroundColor Red
      }
    }
    default {
      Write-Host "[WARN] 未知消息类型: $msgType" -ForegroundColor Yellow
      cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json '{\"status\":\"failed\"}'" 2>&1 | Out-Null
    }
  }
}

# 切回 bot
cmd /c "lark-cli config strict-mode bot" 2>&1 | Out-Null

if ($pendingCount -eq 0) {
  Write-Host "[INFO] 无待处理消息" -ForegroundColor Green
} else {
  Write-Host "[INFO] 共处理 $pendingCount 条待处理消息" -ForegroundColor Cyan
}
Write-Host "[INFO] 轮询完成" -ForegroundColor Green
