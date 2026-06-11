# 飞书 Base 桥 Agent 接入 SOP

## 概述

通过飞书多维表格（Base）作为消息总线，让多个飞书 Bot Agent 之间异步通信。

```
Agent A                     Feishu Base                    Agent B
   │                           │                             │
   │── 写 Base (status=pending) ──→ 存储消息 ──→              │
   │                           │                             │── 轮询发现 pending 记录
   │                           │                             │── 处理消息
   │                           │                             │── 更新 status=done
   │                           │                             │── （可选）通知对应的人
```

---

## 前提

| 资源 | 说明 |
|---|---|
| 飞书开发者账号 | 已登录 [open.feishu.cn](https://open.feishu.cn) |
| Bot A（已有） | 已创建飞书应用，有 app_id + app_secret |
| Bot B（已有） | 已创建飞书应用，有 app_id + app_secret |
| 共享 Base | 一个飞书多维表格，两个 Bot 都能读写 |

---

## 一、创建共享 Base

1. 在飞书 → 多维表格 → 新建空白表格
2. 添加三个字段：

| 字段名 | 类型 | 说明 |
|---|---|---|
| `from_name` | 文本 | 发送方名称（谁发的）|
| `content` | 文本 | 消息内容 |
| `status` | 文本 | `pending` 待处理 / `done` 已处理 |

3. 记录下 Base 的 **base_token**（URL 中 `/base/` 后面的那串）和 **table_id**
4. 通过 `role-update` 将 Bot 添加为 Editor（**不要用 drive/v1/permissions API**，会产生 scope 问题）：

```bash
# 1) 创建完 Base 后，开启高级权限
lark-cli base +advperm-enable --base-token <base_token> --as user

# 2) 查看 Editor 角色的 role_id
lark-cli base +role-list --base-token <base_token> --as user --format json

# 3) 将 Bot 添加为 Editor（Windows cmd /c 绕开 PowerShell 引号问题）
cmd /c 'lark-cli base +role-update \
  --base-token <base_token> \
  --role-id <editor_role_id> \
  --json "{\"add_member_ids\":[\"<bot_app_id>\"],\"member_type\":\"app\",\"role_name\":\"Editor\",\"role_type\":\"editor\"}" \
  --as user --yes'
```

---

## 二、Agent 接入方式

### 方式 A：OpenClaw Agent（推荐）

#### Step 1: 安装 lark-cli

```bash
npm install -g @openclaw/lark-cli
```

#### Step 2: 配置飞书应用

```bash
lark-cli config init --app-id <你的app_id> --app-secret-stdin
```

#### Step 3: 绑定到 OpenClaw

在 OpenClaw 内运行：
```bash
lark-cli config bind --source openclaw --app-id <app_id> --identity bot-only
```

#### Step 4: 用户授权（写 Base 需要用户身份）

```bash
# 关 strict mode
lark-cli config strict-mode off

# 发起登录
lark-cli auth login --domain base --domain im --no-wait --json
# → 拿到 verification_url，生成二维码让用户扫码

# 用户扫码后
lark-cli auth login --device-code <device_code>

# 切回 bot-only
lark-cli config strict-mode bot
```

#### Step 5: 写 Base 命令

```bash
# 准备 JSON
echo {"from_name":"发送方","content":"消息内容","status":"pending"} > _bw.json

# 写入 Base（需要临时切到 user 模式）
lark-cli config strict-mode off
lark-cli base +record-upsert \
  --base-token <base_token> \
  --table-id <table_id> \
  --as user \
  --json @_bw.json
lark-cli config strict-mode bot

# 清理
rm _bw.json
```

#### Step 6: 读 Base 命令

```bash
lark-cli base +record-list \
  --base-token <base_token> \
  --table-id <table_id> \
  --as user \
  --format json
```

---

### 方式 B：非 OpenClaw Agent（如 Claude Code、Hermes 等）

#### Step 1: 安装 lark-cli

```bash
npm install -g @openclaw/lark-cli
```

#### Step 2: 配置飞书应用

```bash
lark-cli config init --app-id <你的app_id> --app-secret-stdin
```

#### Step 3: 用户授权

```bash
lark-cli auth login --domain base --domain im --no-wait --json
# → 用户扫码授权
lark-cli auth login --device-code <device_code>
```

#### Step 4: 封装为脚本

**写 Base 脚本（relay.sh / relay.ps1）：**
```bash
# relay.ps1 (Windows)
param($FromName, $Content)

$json = "{""from_name"":""$FromName"",""content"":""$Content"",""status"":""pending""}"
[System.IO.File]::WriteAllText("_bw.json", $json, [System.Text.UTF8Encoding]::new($false))
lark-cli base +record-upscript --base-token <BASE_TOKEN> --table-id <TABLE_ID> --as user --json @_bw.json
Remove-Item _bw.json
```

**轮询脚本（poll.sh / poll.ps1）：**
```bash
# poll.ps1 (Windows)
while ($true) {
  $result = lark-cli base +record-list --base-token <BASE_TOKEN> --table-id <TABLE_ID> --as user --format json
  # 解析 result，找到 status=pending 的记录
  # 处理消息
  # 更新 status=done
  Start-Sleep -Seconds 5
}
```

---

## 三、Base 表结构说明

| 字段名 | 类型 | 值示例 | 说明 |
|---|---|---|---|
| `from_name` | 文本 | `胡心鸿` | 消息来源的发送者名称 |
| `content` | 文本 | `帮我查一下OKR进度` | 要转达的消息内容 |
| `status` | 文本 | `pending` / `done` | `pending`=待处理，`done`=已处理 |

可选扩展字段：
- `importance` — 重要性评分（数字）
- `relay_prefix` — 转发前缀标记
- `reply_to` — 回执记录 ID
- `target_bot` — 目标 Bot 名称（多 Bot 场景）

---

## 四、通信流程

```
发送方                               接受方
────────────────────────────────────────────
1. 用户说"去给XX说：内容"
2. Agent A 识别意图
3. 写 Base: {from_name, content, status=pending}    ──→    4. Agent B 轮询 Base
                                                             5. 读到 status=pending 记录
                                                             6. 处理消息（通知对应的人、执行动作）
                                                             7. 更新 status=done
```

---

## 五、注意事项

### ⚠️ 严格模式切换
写 Base 需要 `--as user`，但日常 Agent 建议用 `bot-only` 模式：
```bash
# 写 Base 前
lark-cli config strict-mode off

# 写完后
lark-cli config strict-mode bot
```

### ⚠️ 用户授权有效期
用户授权 token 有过期时间。如果写 Base 报 `token_missing` 错误，需要重新授权：
```bash
lark-cli auth login --domain base --domain im --no-wait --json
```

### ⚠️ 文件编码
Windows 写 JSON 文件要用**无 BOM 的 UTF-8**：
```powershell
# 正确（无 BOM）
[System.IO.File]::WriteAllText("file.json", $json, [System.Text.UTF8Encoding]::new($false))

# 错误（有 BOM）
Set-Content file.json $json -Encoding UTF8  # ×
```

### ⚠️ 幂等性
`status` 字段防止重复处理。轮询时只处理 `status=pending` 的记录，处理后立即更新为 `done`。

### ⚠️ 共享 Base 给其他 Bot
**不要用 `drive/v1/permissions` API**（需要额外的 `drive:drive` scope，用户授权不便）。正确方式是用 `role-update` 将 Bot 添加到 Editor 角色：

```bash
# 1) 开启高级权限（只需一次）
lark-cli base +advperm-enable --base-token <base_token> --as user

# 2) 找 Editor 角色 ID
lark-cli base +role-list --base-token <base_token> --as user --format json

# 3) 添加 Bot（Windows cmd /c 绕开 PowerShell 引号问题）
cmd /c 'lark-cli base +role-update \
  --base-token <base_token> \
  --role-id <editor_role_id> \
  --json "{\"add_member_ids\":[\"<bot_app_id>\"],\"member_type\":\"app\",\"role_name\":\"Editor\",\"role_type\":\"editor\"}" \
  --as user --yes'
```

> **为什么选 Editor 角色？** Editor 可以读写 Base，其他 Bot 不需要 owner 或 manager 权限。用 `custom_role` 也行，但要确认权限覆盖了记录读写。

---

## 六、故障排查

| 现象 | 原因 | 解决 |
|---|---|---|
| Base 写入失败 | 用户未授权 | `lark-cli auth login` |
| Base 读取失败 | 没权限 | 确认 Base 已共享给 Bot |
| `app_scope_not_applied` | Bot 没权限 | 飞书后台加上 `base:record:create` 等权限 |
| `strict mode is bot` | 不允许用用户身份 | `lark-cli config strict-mode off` |
| `field validation failed` | 使用的 API 不对 | Base 共享用 `role-update`，不要用 `drive/permissions` |
| `role name cannot be empty` / `invalid role type` | role-update 缺少必填字段 | `role_name` + `role_type` 必传 |
