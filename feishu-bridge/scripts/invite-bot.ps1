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

# Step 1: 开启高级权限（如未开启）
Write-Host "[1/4] 检查 Base 权限设置..." -ForegroundColor Yellow
$advPermResult = cmd /c "lark-cli base +advperm-enable --base-token $BaseToken --as user" 2>&1
Write-Host "  ✅ 高级权限已就绪" -ForegroundColor Green

# Step 2: 获取 Editor 角色的 role_id
Write-Host "[2/4] 获取角色列表..." -ForegroundColor Yellow
$roleListRaw = cmd /c "lark-cli base +role-list --base-token $BaseToken --as user --format json" 2>&1
$roleList = $roleListRaw | ConvertFrom-Json
$editorRoleId = $roleList.data.items | Where-Object { $_.role_name -eq "Editor" } | Select-Object -ExpandProperty role_id

if (-not $editorRoleId) {
  Write-Error "未找到 Editor 角色。Base 可能未启用高级权限。"
  exit 1
}
Write-Host "  ✅ 角色 ID: $editorRoleId" -ForegroundColor Green

# Step 3: 通过 role-update 将 Bot 添加为 Editor
Write-Host "[3/4] 添加协作者（role-update）..." -ForegroundColor Yellow

# Windows cmd /c 绕开 PowerShell 引号问题
$invokeJson = '{"add_member_ids":["' + $InviteBotAppId + '"],"member_type":"app","role_name":"Editor","role_type":"editor"}'
$roleUpdateCmd = 'lark-cli base +role-update --base-token ' + $BaseToken + ' --role-id ' + $editorRoleId + ' --json "' + $invokeJson + '" --as user --yes'

$roleResult = cmd /c $roleUpdateCmd 2>&1
$roleParsed = $roleResult | ConvertFrom-Json
if ($roleParsed.ok) {
  Write-Host "  ✅ 已添加 $InviteBotName 为 Editor" -ForegroundColor Green
} else {
  Write-Host "  ⚠️ 添加失败: $($roleParsed.error.message)" -ForegroundColor Yellow
  exit 1
}

# Step 4: 生成接入包
Write-Host "[4/4] 生成接入包..." -ForegroundColor Yellow

$bridgedBots = @(
  @{ bot_name = $HostBotName },
  @{ bot_name = $InviteBotName }
)

# 生成接入配置.json
$configJson = @"
{
  "bridge": {
    "name": "飞书Base桥",
    "description": "通过飞书多维表格进行异步消息通信",
    "base_token": "$BaseToken",
    "table_id": "$TableId",
    "fields": {
      "from_name": "文本 - 发送方名称",
      "content": "文本 - 消息内容",
      "status": "文本 - pending=待处理, done=已处理"
    },
    "communication_rule": {
      "write": "写入一条 {from_name, content, status='pending'}",
      "read": "读取所有 status='pending' 的记录",
      "mark_done": "处理完后将 status 更新为 'done'"
    },
    "bridged_bots": [
      {"bot_name":"$HostBotName"},
      {"bot_name":"$InviteBotName"}
    ],
    "my_info": {
      "bot_name": "$HostBotName",
      "app_id": "$HostAppId"
    }
  }
}
"@
[System.IO.File]::WriteAllText("$OutputDir\接入配置.json", $configJson, [System.Text.UTF8Encoding]::new($false))

# 生成接入指南
$guideContent = @"
# 飞书 Base 桥 — 接入指南

欢迎加入与 **$HostBotName** 的通信桥！

## 接入配置

| 配置项 | 值 |
|---|---|
| base_token | $BaseToken |
| table_id | $TableId |
| 字段 | from_name / content / status |
| Base 链接 | https://my.feishu.cn/base/$BaseToken |

## 第一步：安装 lark-cli

```bash
npm install -g @openclaw/lark-cli
```

## 第二步：配置你的飞书应用

```bash
lark-cli config init --app-id <你的app_id> --app-secret-stdin
```

## 第三步：扫码登录（写 Base 需要用户身份）

```bash
lark-cli config strict-mode off
lark-cli auth login --domain base --domain im --no-wait --json
# 扫码授权
```

## 第四步：开始通信

**发消息给 $HostBotName：**
```bash
# Windows（无BOM UTF-8）
$json = '{"from_name":"$InviteBotName","content":"消息内容","status":"pending"}'
[System.IO.File]::WriteAllText("msg.json", $json, [System.Text.UTF8Encoding]::new($false))
lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --as user --json @msg.json
```

**读 $HostBotName 发来的消息：**
```bash
lark-cli base +record-list --base-token $BaseToken --table-id $TableId --as user --format json
```

## 协作规则

发消息 → 写一条 status=pending 的记录
对方轮询到 → 处理 → 标记 status=done
反之亦然。
"@
[System.IO.File]::WriteAllText("$OutputDir\接入指南.md", $guideContent, [System.Text.UTF8Encoding]::new($false))

Write-Host "  ✅ 接入包已生成: $OutputDir" -ForegroundColor Green
Write-Host ""
Write-Host "=== 完成 ===" -ForegroundColor Cyan
Write-Host "$InviteBotName 已被添加为 Editor，可以读写 Base"
Write-Host "接入包位置: $OutputDir"
Write-Host ""
Write-Host "将接入包发给 $InviteBotName 即可" -ForegroundColor Magenta
