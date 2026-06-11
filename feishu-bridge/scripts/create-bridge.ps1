# create-bridge.ps1 — 创建完整的飞书 Base 桥（含协作契约 + 自动轮询）
param(
  [Parameter(Mandatory=$true)][string]$HostBotName,
  [Parameter(Mandatory=$true)][string]$HostAppId,
  [Parameter(Mandatory=$false)][string]$OutputDir = "$env:USERPROFILE\Desktop\bridge-package",
  [Parameter(Mandatory=$false)][string]$InviteBotAppId = "",
  [Parameter(Mandatory=$false)][string]$InviteBotName = "",
  [Parameter(Mandatory=$false)][string]$HostRole = "负责人",
  [Parameter(Mandatory=$false)][string]$InviteeRole = "待定",
  # 自动轮询参数（提供后自动创建 Windows 定时任务）
  [Parameter(Mandatory=$false)][string]$OwnerOpenId = "",
  [Parameter(Mandatory=$false)][string]$WorkspaceDir = "",
  [Parameter(Mandatory=$false)][int]$PollIntervalMin = 1
)

$ErrorActionPreference = "Stop"

Write-Host "=== 创建飞书 Base 桥（含协作协议）===" -ForegroundColor Cyan

# Step 1
Write-Host "[1/8] 准备环境..." -ForegroundColor Yellow
$null = cmd /c "lark-cli config strict-mode off 2>nul"
Write-Host "  ✅ strict-mode off" -ForegroundColor Green

# Step 2: 创建 Base
Write-Host "[2/8] 创建飞书多维表格..." -ForegroundColor Yellow
$createResult = cmd /c "lark-cli base +app-create --name Bot通信桥_$HostBotName --as user --format json" 2>&1
$createParsed = $createResult | ConvertFrom-Json
$baseToken = $createParsed.data.base_token
Write-Host "  ✅ Base 创建成功: https://my.feishu.cn/base/$baseToken" -ForegroundColor Green

# Step 3: 配置表 + 字段
Write-Host "[3/8] 配置表结构..." -ForegroundColor Yellow

$tableResult = cmd /c "lark-cli base +table-list --base-token $baseToken --as user --format json" 2>&1
$tableParsed = $tableResult | ConvertFrom-Json
$tableId = $tableParsed.data.items[0].table_id
cmd /c "lark-cli base +table-update --base-token $baseToken --table-id $tableId --name 消息中转 --as user --yes" 2>&1 | Out-Null

# 查看默认字段
$fieldListResult = cmd /c "lark-cli base +field-list --base-token $baseToken --table-id $tableId --as user --format json" 2>&1
$fieldListParsed = $fieldListResult | ConvertFrom-Json
$fields = $fieldListParsed.data.items
$textField = $fields | Where-Object { $_.type -eq "text" } | Select-Object -First 1

if ($textField) {
  cmd /c "lark-cli base +field-update --base-token $baseToken --table-id $tableId --field-id $($textField.field_id) --json ""{""name"":""content"",""type"":""text""}"" --as user --yes" 2>&1 | Out-Null
} else {
  Set-Content -Path "$env:TEMP\_f_create.json" -Value '{"field_name":"content","type":"text"}' -NoNewline
  cmd /c "lark-cli base +field-create --base-token $baseToken --table-id $tableId --as user --json @_f_create.json" 2>&1 | Out-Null
}

# 消息通信字段
$fieldsToCreate = @(
  @{name="from_name"; type="text"},
  @{name="status"; type="text"},
  @{name="msg_id"; type="text"},
  @{name="msg_type"; type="text"},
  @{name="reply_to"; type="text"},
  @{name="target"; type="text"},
  @{name="expire_at"; type="text"},
  @{name="priority"; type="text"}
)

# 先删除临时文件
Remove-Item "$env:TEMP\_f_*.json" -Force -ErrorAction SilentlyContinue

foreach ($f in $fieldsToCreate) {
  $alreadyExists = $fields | Where-Object { $_.name -eq $f.name }
  if (-not $alreadyExists) {
    $fJson = "{`"field_name`":`"$($f.name)`",`"type`":`"$($f.type)`"}"
    Set-Content -Path "$env:TEMP\_f_$($f.name).json" -Value $fJson -NoNewline -Encoding Ascii
    cmd /c "lark-cli base +field-create --base-token $baseToken --table-id $tableId --as user --json @_f_$($f.name).json" 2>&1 | Out-Null
    Remove-Item "$env:TEMP\_f_$($f.name).json" -Force -ErrorAction SilentlyContinue
  }
}

Write-Host "  ✅ 表结构已配置: from_name / content / status / msg_id / msg_type / reply_to / target / expire_at / priority" -ForegroundColor Green
Write-Host "     table_id: $tableId"

# Step 4: 写入协作契约
Write-Host "[4/8] 写入协作契约到 Base..." -ForegroundColor Yellow

$now = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
$contractContent = "# 协作契约

## 1. 参与方
- $HostBotName (app_id: $HostAppId) — 角色: $HostRole
- $InviteBotName (app_id: $InviteBotAppId) — 角色: $InviteeRole

## 2. 消息协议
- msg_type: request / response / ack / ping / contract
- status: pending -> processing -> done / failed
- target: 消息发送的目标Bot名称
- reply_to: 回复目标msg_id
- expire_at: 超时时间 (Y-m-d H:i:s)，超时未处理自动标记 failed

## 3. 职责边界
$HostBotName（发起方）负责调度和分发任务。
$InviteBotName 的职责边界待双方协商确定。
双方需共同维护此契约，分工明确。

## 4. 变更规则
任何一方修改本契约内容 => 另一方收到 contract 通知 => 人工确认后才生效

## 5. 告警等级
- critical: 必须立即通知本人（如变更契约、紧急请求）
- high: 尽快通知本人（如重要任务完成/失败）
- normal: Agent 可自行处理，可选通知本人
- low: Agent 自行处理，不通知本人

## 6. 创建时间
$now"

Write-Host "  ⚠️  注意：创建后需要您手动对协作契约的职责边界进行补充和确认" -ForegroundColor Yellow
Write-Host "  协议内容已作为一条记录写入 Base，契约记录ID 在接入包中" -ForegroundColor Yellow

# Step 5: 生成分享链接提示
Write-Host "[5/8] 协作邀请..." -ForegroundColor Yellow
Write-Host ""
Write-Host "  ╔══════════════════════════════════════════════════════════════╗" -ForegroundColor Cyan
Write-Host "  ║  需要手动完成协作邀请                                       ║" -ForegroundColor Cyan
Write-Host "  ║                                                              ║" -ForegroundColor Cyan
Write-Host "  ║  1. 打开这个 Base 链接：                                     ║" -ForegroundColor Cyan
Write-Host "  ║     https://my.feishu.cn/base/$baseToken              ║" -ForegroundColor Cyan
Write-Host "  ║                                                              ║" -ForegroundColor Cyan
Write-Host "  ║  2. 右上角 [···] → 共享 → 开启链接分享                       ║" -ForegroundColor Cyan
Write-Host "  ║     权限设为「可编辑」                                       ║" -ForegroundColor Cyan
Write-Host "  ║                                                              ║" -ForegroundColor Cyan
Write-Host "  ║  3. 把链接发给对方 Bot 的开发者                               ║" -ForegroundColor Cyan
Write-Host "  ║                                                              ║" -ForegroundColor Cyan
Write-Host "  ║  4. 对方点链接申请权限后，你收到通知 → 点「授权」            ║" -ForegroundColor Cyan
Write-Host "  ║                                                              ║" -ForegroundColor Cyan
Write-Host "  ║  协作流程：创建者 → 生成链接 → 发给对方                      ║" -ForegroundColor Cyan
Write-Host "  ║           → 对方申请 → 创建者手动授权                        ║" -ForegroundColor Cyan
Write-Host "  ╚══════════════════════════════════════════════════════════════╝" -ForegroundColor Cyan
Write-Host ""

# Step 6: 生成接入包
Write-Host "[6/8] 生成接入包..." -ForegroundColor Yellow
if (-not (Test-Path $OutputDir)) { New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null }

$bridgedBotsList = @()
if ($InviteBotName) {
  $bridgedBotsList += @{bot_name = $InviteBotName; app_id = $InviteBotAppId; role = $InviteeRole}
}

# 接入配置.json
$configJson = @"
{
  "bridge": {
    "name": "飞书Base桥",
    "description": "通过飞书多维表格进行异步消息通信，带完整协作协议",
    "version": "2.0",
    "base_token": "$baseToken",
    "table_id": "$tableId",
    "fields": {
      "from_name": "文本 - 发送方名称",
      "content": "文本 - 消息内容",
      "status": "文本 - pending/processing/done/failed",
      "msg_id": "文本 - 消息唯一ID",
      "msg_type": "文本 - request/response/ack/ping/contract",
      "reply_to": "文本 - 回复的msg_id",
      "target": "文本 - 目标Bot名称",
      "expire_at": "文本 - 超时时间 (Y-m-d H:i:s)",
      "priority": "文本 - low/normal/high/critical"
    },
    "protocol": {
      "status_flow": "pending -> processing -> done | failed",
      "message_types": {
        "request": "请求对方执行任务",
        "response": "回复对方请求",
        "ack": "确认收到",
        "ping": "心跳保活",
        "contract": "协作契约变更通知"
      },
      "notify_level": {
        "critical": "必须通知本人",
        "high": "尽快通知本人",
        "normal": "Agent自行处理",
        "low": "不通知"
      }
    },
    "contract_record_id": "",
    "bridged_bots": $(ConvertTo-Json $bridgedBotsList -Compress),
    "my_info": {
      "bot_name": "$HostBotName",
      "app_id": "$HostAppId",
      "role": "$HostRole"
    }
  }
}
"@
[System.IO.File]::WriteAllText("$OutputDir\接入配置.json", $configJson, [System.Text.UTF8Encoding]::new($false))

# 接入指南.md
$guideContent = @"
# 飞书 Base 桥 — 接入指南 v2.0

欢迎加入与 **$HostBotName** 的通信桥！

## 接入配置

| 配置项 | 值 |
|---|---|
| base_token | $baseToken |
| table_id | $tableId |
| 字段 | from_name / content / status / msg_id / msg_type / reply_to / target / expire_at / priority |
| Base 链接 | https://my.feishu.cn/base/$baseToken |

## 第一步：安装 lark-cli

```bash
npm install -g @openclaw/lark-cli
```

## 第二步：配置你的飞书应用

```bash
lark-cli config init --app-id <你的app_id> --app-secret-stdin
```

## 第三步：扫码登录

```bash
lark-cli config strict-mode off
lark-cli auth login --domain base --domain im --no-wait --json
# 扫码授权后
lark-cli config strict-mode bot
```

## 第四步：了解协作协议

此 Base 已写入一份 **协作契约**（msg_type=contract 的记录）。
加入后双方共同维护此契约，任一方修改需另一方人工确认后才能生效。

**职责边界目前为：**
- $HostBotName — $HostRole
- $InviteBotName — $InviteeRole（您）

请查看 Base 中的契约记录并确认/修改。

## 第五步：开始通信

协议规范：

```
消息类型      说明
────────────────────────────────────────
request      请求对方执行任务
response     回复请求
ack          确认收到
ping         心跳（定期发送证明在线）
contract     协作契约变更通知

状态流转: pending → processing → done / failed
```

**发消息（request）：**
```bash
lark-cli base +record-upsert \
  --base-token $baseToken \
  --table-id $tableId \
  --as user \
  --json '{"from_name":"<你的Bot名>","content":"消息内容","msg_type":"request","priority":"normal","target":"<$HostBotName>","status":"pending"}'
```

**读消息（轮询）：**
```bash
# 读取所有 status=pending 的消息
lark-cli base +record-list \
  --base-token $baseToken \
  --table-id $tableId \
  --as user \
  --format json
```

**标记完成：**
```bash
lark-cli base +record-upsert \
  --base-token $baseToken \
  --table-id $tableId \
  --record-id <记录ID> \
  --as user \
  --json '{"status":"done"}'
```

## 告警等级规范

| 等级 | 说明 |
|---|---|
| critical | 必须立即通知本人 |
| high | 尽快通知本人 |
| normal | Agent自行处理 |
| low | 不通知 |

## 变更契约

需要修改职责边界时：
1. 修改契约记录的 content 字段
2. 将契约记录的 msg_type 改为 "contract"，status 改为 "pending"
3. 对方 Agent 检测到后通知其主人审核
4. 审核通过后标记 done，契约生效

$(if($InviteBotName){"当前桥中参与方: $HostBotName（$HostRole）、$InviteBotName（$InviteeRole）"}else{"当前桥中仅参与方: $HostBotName（$HostRole）"})
"@
[System.IO.File]::WriteAllText("$OutputDir\接入指南.md", $guideContent, [System.Text.UTF8Encoding]::new($false))

Write-Host "  ✅ 接入包已生成: $OutputDir" -ForegroundColor Green

# Step 7: 更新接入配置中的 contract_record_id
# 需要写入契约后再更新，但现在是先写契约还是先写配置？
# 这里跳过，等契约被写入 Base 后再更新
Write-Host "[7/8] 写入协作契约..." -ForegroundColor Yellow
$contractEscaped = $contractContent -replace "`n","\n"
$contractJson = @"
{"from_name":"$HostBotName","msg_type":"contract","status":"pending","priority":"critical","target":"all","content":"$contractEscaped"}
"@

Set-Content -Path "$env:TEMP\_contract_write.json" -Value $contractJson -NoNewline -Encoding Ascii
$contractResult = cmd /c "lark-cli base +record-upsert --base-token $baseToken --table-id $tableId --as user --json @_contract_write.json" 2>&1
Remove-Item "$env:TEMP\_contract_write.json" -Force -ErrorAction SilentlyContinue

# 解析契约 record_id
try {
  $contractParsed = $contractResult | ConvertFrom-Json
  $contractRecordId = $contractParsed.data.record.record_id_list[0]
  Write-Host "  ✅ 协作契约已写入 Base (record_id: $contractRecordId)" -ForegroundColor Green
  Write-Host "  ⚠️  注意：契约 status 为 pending，需要您审核确认后改为 done" -ForegroundColor Yellow
} catch {
  Write-Host "  ⚠️  写入契约记录成功，但未能获取 record_id" -ForegroundColor Yellow
  $contractRecordId = ""
}

# Step 8: 写入轮询脚本模板
Write-Host "[8/8] 生成轮询脚本模板..." -ForegroundColor Yellow

$pollScript = @"
# poll-bridge.ps1 — 自动轮询此 Base 的脚本模板
# 将此脚本放入你的 Agent 的定期任务中
# 用 cron 每 30-60 秒执行一次

param(`$BaseToken = "$baseToken", `$TableId = "$tableId", `$MyBotName = "你的Bot名")

`$ErrorActionPreference = "Stop"

lark-cli config strict-mode off

`$result = cmd /c "lark-cli base +record-list --base-token `$BaseToken --table-id `$TableId --as user --format json" 2>&1
`$parsed = `$result | ConvertFrom-Json

for (`$i = 0; `$i -lt `$parsed.data.data.Count; `$i++) {
  `$record = `$parsed.data.data[`$i]
  `$rid = `$parsed.data.record_id_list[`$i]
  `$fields = `$parsed.data.fields
  `$statusIdx = [array]::IndexOf(`$fields, "status")
  `$fromIdx = [array]::IndexOf(`$fields, "from_name")

  if (`$record[`$statusIdx] -ne "pending") { continue }
  if (`$record[`$fromIdx] -eq `$MyBotName) { continue }

  # 处理消息...
  Write-Host "收到消息: `$(`$record[([array]::IndexOf(`$fields, "content"))])"
  
  # 标记 done
  cmd /c "lark-cli base +record-upsert --base-token `$BaseToken --table-id `$TableId --record-id `$rid --as user --json `"{`"status`":`"done`"}`""
}

lark-cli config strict-mode bot
"@
[System.IO.File]::WriteAllText("$OutputDir\poll-bridge.ps1", $pollScript, [System.Text.UTF8Encoding]::new($false))

Write-Host "  ✅ 轮询脚本已生成: $OutputDir\poll-bridge.ps1" -ForegroundColor Green

# 切回 bot
$null = cmd /c "lark-cli config strict-mode bot 2>nul"

# 自动设置轮询（如果提供了 OwnerOpenId）
if ($OwnerOpenId -ne "") {
  Write-Host "[⚡] 设置自动轮询..." -ForegroundColor Yellow
  $taskName = "FeishuBridge-$HostBotName"
  $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
  $pollScriptPath = Join-Path $scriptDir "poll-bridge.ps1"

  if (Test-Path $pollScriptPath) {
    $wsArg = if ($WorkspaceDir -ne "") { " -WorkspaceDir '$WorkspaceDir'" } else { "" }
    $logDir = "$env:USERPROFILE\feishu-bridge-logs"
    if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }

    # 写一个 .ps1 包装脚本（.ps1 原生支持 Unicode 路径）
    $wrapperDir = "$env:USERPROFILE\feishu-bridge"
    if (-not (Test-Path $wrapperDir)) { New-Item -ItemType Directory -Path $wrapperDir -Force | Out-Null }
    $wrapperPath = "$wrapperDir\poll_$HostBotName.ps1"
    $wrapperContent = "& '$pollScriptPath' -BaseToken '$baseToken' -TableId '$tableId' -MyBotName '$HostBotName' -MyOwnerOpenId '$OwnerOpenId'" + $(if ($WorkspaceDir -ne "") { " -WorkspaceDir '$WorkspaceDir'" } else { "" })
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
Write-Host "=== 创建完成 ===" -ForegroundColor Cyan
Write-Host "Base token: $baseToken"
Write-Host "Table ID: $tableId"
Write-Host "接入包位置: $OutputDir"
Write-Host ""
Write-Host "下一步操作：" -ForegroundColor Yellow
Write-Host " 1. 打开 Base 查看协作契约 -> 确认职责边界 -> 改 status=done"
Write-Host " 2. 分享链接给对方 -> 对方申请 -> 你手动授权"
Write-Host " 3. 把接入包发给对方，对方按接入指南操作"
if ($OwnerOpenId -ne "") {
  Write-Host " 4. ✅ 轮询已自动设置，任务名: $taskName" -ForegroundColor Green
} else {
  Write-Host " 4. (可选) 设置自动轮询: 传 -OwnerOpenId 参数可自动创建定时任务" -ForegroundColor Yellow
}
Write-Host ""
