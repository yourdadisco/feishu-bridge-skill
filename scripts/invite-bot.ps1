# invite-bot.ps1 — 邀请新 Bot 加入已有的 Base
param(
  [Parameter(Mandatory=$true)][string]$HostBotName,
  [Parameter(Mandatory=$true)][string]$HostAppId,
  [Parameter(Mandatory=$true)][string]$BaseToken,
  [Parameter(Mandatory=$true)][string]$TableId,
  [Parameter(Mandatory=$true)][string]$InviteBotAppId,
  [Parameter(Mandatory=$true)][string]$InviteBotName,
  [Parameter(Mandatory=$false)][string]$OutputDir = "$env:USERPROFILE\Desktop\bridge-package"
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null }

Write-Host "=== 邀请 $InviteBotName 加入 Base 桥 ===" -ForegroundColor Cyan

# Step 1: 将 Bot 添加为 Base 协作者
Write-Host "[1/3] 添加协作者..." -ForegroundColor Yellow
# 先获取 app_token
$appToken = $BaseToken  # 飞书多维表格的 base_token 和 app_token 是同一个
$shareResult = lark-cli api POST "/open-apis/drive/v1/permissions/$appToken/members" --as user --data "{""member_type"":""app"",""member_id"":""$InviteBotAppId"",""perm"":""full_access""}" 2>&1 | ConvertFrom-Json
if ($shareResult.code -eq 0) {
  Write-Host "  ✅ 已添加 $InviteBotName 为协作者" -ForegroundColor Green
} else {
  Write-Host "  ⚠️ 共享失败: $($shareResult.msg)" -ForegroundColor Yellow
  Write-Host "  请手动在飞书多维表格中共享给应用: $InviteBotName ($InviteBotAppId)" -ForegroundColor Magenta
}

# Step 2: 重新生成接入包
Write-Host "[2/3] 生成接入包..." -ForegroundColor Yellow

$bridgedBots = @(
  @{ bot_name = $HostBotName },
  @{ bot_name = $InviteBotName }
)
$bridgedBotsJson = $bridgedBots | ConvertTo-Json -Compress

$configTemplate = Get-Content "$PSScriptRoot\..\templates\接入配置.json" -Raw
$configJson = $configTemplate `
  -replace '\$\{BASE_TOKEN\}', $BaseToken `
  -replace '\$\{TABLE_ID\}', $TableId `
  -replace '\$\{MY_BOT_NAME\}', $HostBotName `
  -replace '\$\{MY_APP_ID\}', $HostAppId `
  -replace '\$\{BRIDGED_BOTS_LIST\}', $bridgedBotsJson

if ($configJson -match '```json\n(.+?)\n```') {
  $configJson = $matches[1]
}
$configJson | Out-File -FilePath "$OutputDir\接入配置.json" -Encoding utf8

$guideTemplate = Get-Content "$PSScriptRoot\..\templates\接入指南.md" -Raw
$guideContent = $guideTemplate `
  -replace '\$\{HOST_BOT_NAME\}', $HostBotName `
  -replace '\$\{BASE_TOKEN\}', $BaseToken `
  -replace '\$\{TABLE_ID\}', $TableId `
  -replace '\$\{BRIDGED_BOTS_LIST\}', "当前桥中有: $HostBotName、$InviteBotName"
$guideContent | Out-File -FilePath "$OutputDir\接入指南.md" -Encoding utf8

Write-Host "  ✅ 接入包已生成: $OutputDir" -ForegroundColor Green

# Step 3: 提示
Write-Host "[3/3] 完成" -ForegroundColor Yellow
Write-Host "  将接入包发给 $InviteBotName 的开发者即可" -ForegroundColor Cyan

Write-Host ""
Write-Host "=== 完成 ===" -ForegroundColor Cyan
