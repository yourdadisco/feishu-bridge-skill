# join-bridge.ps1 — 加入已有的 Base 桥
param(
  [Parameter(Mandatory=$true)][string]$MyBotName,
  [Parameter(Mandatory=$true)][string]$MyAppId,
  [Parameter(Mandatory=$true)][string]$BaseToken,
  [Parameter(Mandatory=$true)][string]$TableId,
  [Parameter(Mandatory=$false)][string]$OutputDir = "$env:USERPROFILE\Desktop\bridge-package"
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null }

Write-Host "=== 加入 Base 桥 ===" -ForegroundColor Cyan

# Step 1: 验证能否读取 Base
Write-Host "[1/3] 验证 Base 访问..." -ForegroundColor Yellow
$testResult = lark-cli base +record-list --base-token $BaseToken --table-id $TableId --as user --format json 2>&1
if ($testResult -match '"ok":\s*true') {
  Write-Host "  ✅ Base 访问正常" -ForegroundColor Green
} else {
  Write-Host "  ⚠️ 读取失败，可能需要先扫码授权: lark-cli auth login --domain base" -ForegroundColor Yellow
}

# Step 2: 生成接入包
Write-Host "[2/3] 生成接入包..." -ForegroundColor Yellow

$bridgedBots = @(@{ bot_name = $MyBotName })
$bridgedBotsJson = $bridgedBots | ConvertTo-Json -Compress

$configTemplate = Get-Content "$PSScriptRoot\..\templates\接入配置.json" -Raw
$configJson = $configTemplate `
  -replace '\$\{BASE_TOKEN\}', $BaseToken `
  -replace '\$\{TABLE_ID\}', $TableId `
  -replace '\$\{MY_BOT_NAME\}', $MyBotName `
  -replace '\$\{MY_APP_ID\}', $MyAppId `
  -replace '\$\{BRIDGED_BOTS_LIST\}', $bridgedBotsJson

if ($configJson -match '```json\n(.+?)\n```') {
  $configJson = $matches[1]
}
$configJson | Out-File -FilePath "$OutputDir\接入配置.json" -Encoding utf8

$guideTemplate = Get-Content "$PSScriptRoot\..\templates\接入指南.md" -Raw
$guideContent = $guideTemplate `
  -replace '\$\{HOST_BOT_NAME\}', $MyBotName `
  -replace '\$\{BASE_TOKEN\}', $BaseToken `
  -replace '\$\{TABLE_ID\}', $TableId `
  -replace '\$\{BRIDGED_BOTS_LIST\}', "当前桥中有: $MyBotName（以及 Base 协作者列表中的其他 Bot）"
$guideContent | Out-File -FilePath "$OutputDir\接入指南.md" -Encoding utf8

Write-Host "  ✅ 接入包已生成: $OutputDir" -ForegroundColor Green

# Step 3: 提示
Write-Host "[3/3] 下一步" -ForegroundColor Yellow
Write-Host "  1. 告知 Base 的创建者，将你的 Bot 添加为 Base 协作者"
Write-Host "  2. 将接入包发给目标 Agent" -ForegroundColor Cyan

Write-Host ""
Write-Host "=== 完成 ===" -ForegroundColor Cyan
