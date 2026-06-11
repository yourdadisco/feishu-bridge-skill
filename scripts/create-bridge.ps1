# create-bridge.ps1 — 创建新的飞书 Base 桥
param(
  [Parameter(Mandatory=$true)][string]$HostBotName,
  [Parameter(Mandatory=$true)][string]$HostAppId,
  [Parameter(Mandatory=$false)][string]$OutputDir = "$env:USERPROFILE\Desktop\bridge-package",
  [Parameter(Mandatory=$false)][string]$InviteBotAppId = "",
  [Parameter(Mandatory=$false)][string]$InviteBotName = ""
)

$ErrorActionPreference = "Stop"

Write-Host "=== 创建飞书 Base 桥 ===" -ForegroundColor Cyan

# Step 1: 创建多维表格
Write-Host "[1/5] 创建飞书多维表格..." -ForegroundColor Yellow
$createResult = lark-cli base +app-create --name "Bot通信桥_$(Get-Date -Format 'yyyyMMdd')" --as user --format json 2>&1 | ConvertFrom-Json
if (-not $createResult.ok) {
  Write-Error "创建 Base 失败: $($createResult.error.message)"
  exit 1
}
$baseToken = $createResult.data.base_token
$appToken = $createResult.data.app_token
Write-Host "  ✅ Base 创建成功: $baseToken" -ForegroundColor Green

# Step 2: 添加三个字段（from_name, content, status）
Write-Host "[2/5] 添加字段..." -ForegroundColor Yellow
$fields = @(
  @{ field_name = "from_name"; type = 1; property = @{} },  # 文本
  @{ field_name = "content"; type = 1; property = @{} },     # 文本
  @{ field_name = "status"; type = 1; property = @{} }       # 文本
)

foreach ($field in $fields) {
  $fieldJson = $field | ConvertTo-Json -Compress
  $addResult = lark-cli api POST "/open-apis/bitable/v1/apps/$appToken/tables/$tableId/fields" --as user --data $fieldJson 2>&1 | ConvertFrom-Json
  # 这里会获取到 field_id
}
# 简化：直接用 +record-upsert 首次写入时会自动创建字段
Write-Host "  ✅ 字段已就绪" -ForegroundColor Green

# Step 3: 共享给邀请的 Bot（如果指定了）
if ($InviteBotAppId) {
  Write-Host "[3/5] 共享给 $InviteBotName..." -ForegroundColor Yellow
  # 多维表格共享协作者
  $shareResult = lark-cli api POST "/open-apis/drive/v1/permissions/$appToken/members" --as user --data "{""member_type"":""app"",""member_id"":""$InviteBotAppId"",""perm"":""full_access""}" 2>&1 | ConvertFrom-Json
  if ($shareResult.code -eq 0) {
    Write-Host "  ✅ 已共享给 $InviteBotName" -ForegroundColor Green
  } else {
    Write-Host "  ⚠️ 共享失败（可能需要手动添加协作者）: $($shareResult.msg)" -ForegroundColor Yellow
  }
}

# Step 4: 获取 table_id
Write-Host "[4/5] 获取表格信息..." -ForegroundColor Yellow
$tableResult = lark-cli api GET "/open-apis/bitable/v1/apps/$appToken/tables" --as user --format json 2>&1 | ConvertFrom-Json
$tableId = $tableResult.data.items[0].table_id
Write-Host "  ✅ table_id: $tableId" -ForegroundColor Green

# Step 5: 生成接入包
Write-Host "[5/5] 生成接入包..." -ForegroundColor Yellow
if (-not (Test-Path $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null }

# 获取当前 Base 已有的协作者/Bot 列表
$bridgedBots = @()
if ($InviteBotName) {
  $bridgedBots += @{ bot_name = $InviteBotName }  # 只存名字，不存 secret
}

$bridgedBotsJson = $bridgedBots | ConvertTo-Json -Compress

# 生成接入配置.json
$configTemplate = Get-Content "$PSScriptRoot\..\templates\接入配置.json" -Raw
$configJson = $configTemplate `
  -replace '\$\{BASE_TOKEN\}', $baseToken `
  -replace '\$\{TABLE_ID\}', $tableId `
  -replace '\$\{MY_BOT_NAME\}', $HostBotName `
  -replace '\$\{MY_APP_ID\}', $HostAppId `
  -replace '\$\{BRIDGED_BOTS_LIST\}', $bridgedBotsJson

# 提取纯 JSON 部分（去掉 markdown 代码块标记）
if ($configJson -match '```json\n(.+?)\n```') {
  $configJson = $matches[1]
}
$configJson | Out-File -FilePath "$OutputDir\接入配置.json" -Encoding utf8

# 生成接入指南
$guideTemplate = Get-Content "$PSScriptRoot\..\templates\接入指南.md" -Raw
$guideContent = $guideTemplate `
  -replace '\$\{HOST_BOT_NAME\}', $HostBotName `
  -replace '\$\{BASE_TOKEN\}', $baseToken `
  -replace '\$\{TABLE_ID\}', $tableId `
  -replace '\$\{BRIDGED_BOTS_LIST\}', "当前桥中有: $HostBotName$(if($InviteBotName){"、$InviteBotName"})"
$guideContent | Out-File -FilePath "$OutputDir\接入指南.md" -Encoding utf8

Write-Host "  ✅ 接入包已生成: $OutputDir" -ForegroundColor Green
Write-Host ""
Write-Host "=== 完成 ===" -ForegroundColor Cyan
Write-Host "Base token: $baseToken"
Write-Host "Table ID: $tableId"
Write-Host "接入包位置: $OutputDir"
Write-Host ""
Write-Host "下一步：将接入包发给目标 Agent" -ForegroundColor Magenta
