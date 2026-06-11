# join-bridge.ps1 — 加入已有的飞书 Base 桥（含自动轮询设置）
param(
  [Parameter(Mandatory=$true)][string]$MyBotName,
  [Parameter(Mandatory=$true)][string]$BaseToken,
  [Parameter(Mandatory=$true)][string]$TableId,
  [Parameter(Mandatory=$false)][string]$CliDir = "$env:USERPROFILE\Desktop\cli",
  # 自动轮询参数（提供后自动创建 Windows 定时任务）
  [Parameter(Mandatory=$false)][string]$OwnerOpenId = "",
  [Parameter(Mandatory=$false)][string]$WorkspaceDir = "",
  [Parameter(Mandatory=$false)][int]$PollIntervalMin = 1
)

$ErrorActionPreference = "Stop"

Write-Host "=== 加入飞书 Base 桥 ===" -ForegroundColor Cyan

# Step 1: 环境准备
Write-Host "[1/3] 准备环境..." -ForegroundColor Yellow
$null = cmd /c "lark-cli config strict-mode off 2>nul"
Write-Host "  ✅ strict-mode off" -ForegroundColor Green

# Step 2: 读取协作契约
Write-Host "[2/3] 读取协作契约..." -ForegroundColor Yellow
$listResult = cmd /c "lark-cli base +record-list --base-token $BaseToken --table-id $TableId --as user --format json" 2>&1

try {
  $listParsed = $listResult | ConvertFrom-Json
  
  # 找出 contract 类型的消息
  $recordIds = $listParsed.data.record_id_list
  $records = $listParsed.data.data
  $fields = $listParsed.data.fields
  
  $contractFound = $false
  for ($i = 0; $i -lt $records.Count; $i++) {
    $r = $records[$i]
    $rid = $recordIds[$i]
    $msgTypeIdx = [array]::IndexOf($fields, "msg_type")
    $contentIdx = [array]::IndexOf($fields, "content")
    $fromIdx = [array]::IndexOf($fields, "from_name")
    
    $msgType = if ($msgTypeIdx -ge 0) { $r[$msgTypeIdx] } else { "" }
    $content = if ($contentIdx -ge 0) { $r[$contentIdx] } else { "" }
    $fromName = if ($fromIdx -ge 0) { $r[$fromIdx] } else { "" }
    
    if ($msgType -eq "contract") {
      $contractFound = $true
      Write-Host "  ✅ 找到协作契约（来自 $fromName）：" -ForegroundColor Green
      Write-Host ""
      Write-Host $content
      Write-Host ""
      Write-Host "  ⚠️  请仔细阅读以上协议。确认后回复"确认"以加入协作" -ForegroundColor Yellow
      
      # 写一条确认记录
      $ackJson = @"
{"from_name":"$MyBotName","content":"已读取协作契约，等待确认加入","msg_type":"ack","target":"$fromName","priority":"critical","status":"pending"}
"@
      Set-Content -Path "$CliDir\_join_ack.json" -Value $ackJson -NoNewline -Encoding Ascii
      cmd /c "lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --as user --json @_join_ack.json" 2>&1 | Out-Null
      Remove-Item "$CliDir\_join_ack.json" -Force -ErrorAction SilentlyContinue
    }
  }
  
  if (-not $contractFound) {
    Write-Host "  ℹ️  未找到协作契约，可直接通信。建议双方约定协议内容后写入 Base" -ForegroundColor Yellow
  }
} catch {
  Write-Host "  ⚠️  读取契约失败: $_" -ForegroundColor Yellow
}

# Step 3: 建立轮询
Write-Host "[3/3] 写入接入配置..." -ForegroundColor Yellow

$configPath = "$CliDir\接入配置.json"
if (-not (Test-Path $configPath)) {
  $configJson = @"
{
  "bridge": {
    "name": "飞书Base桥",
    "version": "2.0",
    "base_token": "$BaseToken",
    "table_id": "$TableId",
    "fields": {
      "from_name": "文本",
      "content": "文本",
      "status": "文本 - pending/processing/done/failed",
      "msg_id": "文本",
      "msg_type": "文本 - request/response/ack/ping/contract",
      "reply_to": "文本",
      "target": "文本",
      "expire_at": "文本",
      "priority": "文本 - low/normal/high/critical"
    },
    "my_info": {
      "bot_name": "$MyBotName"
    }
  }
}
"@
  [System.IO.File]::WriteAllText($configPath, $configJson, [System.Text.UTF8Encoding]::new($false))
  Write-Host "  ✅ 接入配置已保存: $configPath" -ForegroundColor Green
} else {
  Write-Host "  ✅ 接入配置已存在" -ForegroundColor Green
}

# 切回 bot
$null = cmd /c "lark-cli config strict-mode bot 2>nul"

# 自动设置轮询（如果提供了 OwnerOpenId）
if ($OwnerOpenId -ne "") {
  Write-Host "[⚡] 设置自动轮询..." -ForegroundColor Yellow
  $taskName = "FeishuBridge-$MyBotName"
  $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
  $pollScriptPath = Join-Path $scriptDir "poll-bridge.ps1"

  if (Test-Path $pollScriptPath) {
    $wsArg = if ($WorkspaceDir -ne "") { " -WorkspaceDir '$WorkspaceDir'" } else { "" }
    $logDir = "$env:USERPROFILE\feishu-bridge-logs"
    if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }

    # 写一个 .ps1 包装脚本（.ps1 原生支持 Unicode 路径）
    $wrapperDir = "$env:USERPROFILE\feishu-bridge"
    if (-not (Test-Path $wrapperDir)) { New-Item -ItemType Directory -Path $wrapperDir -Force | Out-Null }
    $wrapperPath = "$wrapperDir\poll_$MyBotName.ps1"
    $wrapperContent = "& '$pollScriptPath' -BaseToken '$BaseToken' -TableId '$TableId' -MyBotName '$MyBotName' -MyOwnerOpenId '$OwnerOpenId'" + $(if ($WorkspaceDir -ne "") { " -WorkspaceDir '$WorkspaceDir'" } else { "" })
    [System.IO.File]::WriteAllText($wrapperPath, $wrapperContent, [System.Text.UTF8Encoding]::new($true))
    $taskCmd = "powershell -ExecutionPolicy Bypass -File `"$wrapperPath`""
    $createResult = cmd /c "schtasks /Create /TN `"$taskName`" /SC MINUTE /MO $PollIntervalMin /IT /RL LIMITED /F /TR `"$taskCmd`" 2>&1"

    if ($LASTEXITCODE -eq 0) {
      Write-Host "  ✅ 定时任务已创建: $taskName (每 $PollIntervalMin 分钟)" -ForegroundColor Green
      cmd /c "schtasks /Run /TN `"$taskName`" 2>&1" | Out-Null
      Write-Host "  ✅ 首次轮询已触发" -ForegroundColor Green
    } else {
      Write-Host "  ⚠️ 定时任务创建失败: $createResult" -ForegroundColor Yellow
    }
  } else {
    Write-Host "  ⚠️ poll-bridge.ps1 未找到: $pollScriptPath" -ForegroundColor Yellow
  }
}

Write-Host ""
Write-Host "=== 加入完成 ===" -ForegroundColor Cyan
if ($OwnerOpenId -eq "") {
  Write-Host ""
  Write-Host "小提示：加入时传 -OwnerOpenId 参数可自动创建轮询定时任务" -ForegroundColor Yellow
}
Write-Host ""
