param(
  [string]$BaseToken = "IWNsb1SH3achqxstUdBc8kbgnch",
  [string]$TableId = "tblUyyO5S0qtrdzZ",
  [string]$MyBotName = "助手A",
  [string]$MyUserOpenId = "ou_889a92edc54b64d9a22959db779c4fb8"
)

$ErrorActionPreference = "Stop"

function Write-Msg($level, $text) {
  $color = @{INFO="Green"; WARN="Yellow"; ERROR="Red"}
  Write-Host ("[{0}] {1}" -f $level, $text) -ForegroundColor $color[$level]
}

# 切 strict-mode
cmd /c "lark-cli config strict-mode off" 2>$null | Out-Null

$nowStr = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
Write-Host "[POLL] 轮询 $nowStr" -ForegroundColor Cyan

# 读取所有记录
$listResult = cmd /c "lark-cli base +record-list --base-token $BaseToken --table-id $TableId --as user --format json" 2>&1 | Out-String
$listParsed = $listResult | ConvertFrom-Json

if (-not $listParsed.ok) {
  Write-Msg "ERROR" ("读取 Base 失败: " + $listParsed.error.message)
  exit 1
}

$records = $listParsed.data.data
$fieldNames = $listParsed.data.fields
$recordIds = $listParsed.data.record_id_list

if ($records.Count -eq 0) {
  Write-Msg "INFO" "无 pending 消息"
  cmd /c "lark-cli config strict-mode bot" 2>$null | Out-Null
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
    Write-Msg "INFO" ("跳过自己的消息: " + $rid)
    continue
  }
  if ($target -ne "" -and $target -ne "all" -and $target -ne $MyBotName) {
    Write-Msg "INFO" ("跳过非目标消息 (target=" + $target + "): " + $rid)
    continue
  }

  $pendingCount++
  Write-Msg "INFO" ("处理消息 #" + $rid + " | from=" + $fromName + " | type=" + $msgType + " | priority=" + $priority)

  $tempJson = [System.IO.Path]::GetTempFileName() + ".json"

  if ($msgType -eq "contract") {
    # 协作契约更新通知
    Write-Host ""
    Write-Host "╔══════════════════════════════════════════╗" -ForegroundColor Magenta
    Write-Host "║       协作契约变更通知                   ║" -ForegroundColor Magenta
    Write-Host "╠══════════════════════════════════════════╣" -ForegroundColor Magenta
    Write-Host "║  对方: $fromName" -ForegroundColor Magenta
    Write-Host "║  请人工审核后确认/拒绝                 ║" -ForegroundColor Magenta
    Write-Host "╚══════════════════════════════════════════╝"
    Write-Host ""

    Set-Content -Path $tempJson -Value '{"status":"processing"}' -Encoding ASCII
    cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json @`"$tempJson`"" 2>&1 | Out-Null

    Write-Host "[NOTIFY] 通过飞书通知本人：契约变更" -ForegroundColor Red
    cmd /c "lark-cli im +messages-send --user-id $MyUserOpenId --text `"【协作契约变更】${fromName} 修改了协作协议`n`n请在 Base 中查看并人工确认`nhttps://my.feishu.cn/base/${BaseToken}`" --as bot" 2>&1 | Out-Null

  } elseif ($msgType -eq "ping") {
    Write-Msg "INFO" ("收到 " + $fromName + " 心跳")
    Set-Content -Path $tempJson -Value '{"status":"done"}' -Encoding ASCII
    cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json @`"$tempJson`"" 2>&1 | Out-Null

  } elseif ($msgType -eq "ack") {
    Write-Msg "INFO" ("收到 " + $fromName + " 的回执确认")
    Set-Content -Path $tempJson -Value '{"status":"done"}' -Encoding ASCII
    cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json @`"$tempJson`"" 2>&1 | Out-Null

  } elseif ($msgType -eq "request") {
    Write-Msg "INFO" ("收到来自 " + $fromName + " 的任务请求: " + $content)
    Set-Content -Path $tempJson -Value '{"status":"processing"}' -Encoding ASCII
    cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json @`"$tempJson`"" 2>&1 | Out-Null

    Write-Host ""
    Write-Host "╔══════════════════════════════════════════╗" -ForegroundColor Yellow
    Write-Host "║   [TASK] $fromName → $MyBotName" -ForegroundColor Yellow
    Write-Host "╠══════════════════════════════════════════╣" -ForegroundColor Yellow
    $contentLines = $content -split "`n"
    foreach ($cl in $contentLines) {
      Write-Host "║   $cl" -ForegroundColor Yellow
    }
    Write-Host "╚══════════════════════════════════════════╝"
    Write-Host ""

    if ($priority -in @("critical", "high")) {
      Write-Host "[NOTIFY] 优先级 $priority — 通过飞书通知本人" -ForegroundColor Red
      cmd /c "lark-cli im +messages-send --user-id $MyUserOpenId --text `"【Base桥通知·${priority}】${fromName} → 助手A`n`n${content}`" --as bot" 2>&1 | Out-Null
    }

  } elseif ($msgType -eq "response") {
    Write-Msg "INFO" ("收到 " + $fromName + " 的回复: " + $content)
    Set-Content -Path $tempJson -Value '{"status":"done"}' -Encoding ASCII
    cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json @`"$tempJson`"" 2>&1 | Out-Null

    Write-Host ""
    Write-Host "╔══════════════════════════════════════════╗" -ForegroundColor Green
    Write-Host "║   [REPLY] $fromName" -ForegroundColor Green
    Write-Host "╠══════════════════════════════════════════╣" -ForegroundColor Green
    $contentLines = $content -split "`n"
    foreach ($cl in $contentLines) {
      Write-Host "║   $cl" -ForegroundColor Green
    }
    Write-Host "╚══════════════════════════════════════════╝"
    Write-Host ""

    if ($priority -in @("critical", "high")) {
      cmd /c "lark-cli im +messages-send --user-id $MyUserOpenId --text `"【Base桥·回复】${fromName} 回复了您的请求`n`n${content}`" --as bot" 2>&1 | Out-Null
    }

  } else {
    Write-Msg "WARN" ("未知消息类型: " + $msgType)
    Set-Content -Path $tempJson -Value '{"status":"failed"}' -Encoding ASCII
    cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json @`"$tempJson`"" 2>&1 | Out-Null
  }

  Remove-Item $tempJson -Force -ErrorAction SilentlyContinue
}

cmd /c "lark-cli config strict-mode bot" 2>$null | Out-Null

if ($pendingCount -eq 0) {
  Write-Msg "INFO" "无来自对方的新消息"
}

Write-Msg "INFO" "轮询完成"
