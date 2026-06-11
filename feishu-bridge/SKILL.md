---
name: feishu-bridge
description: "飞书Base桥：通过飞书多维表格实现Bot间异步消息通信，含完整协作协议、优先级通知、自动轮询"
allowed-tools:
  - exec
  - read
  - write
  - edit
user-invocable: true
---

# Feishu Bridge — 飞书 Base 桥 Skill

让飞书 Bot Agent 通过**共享飞书多维表格（Base）**进行异步消息通信。

## 使用流程（Agent 请按此步骤执行）

### 第一步：加入通信桥

如果已经有一个共享 Base（有 base_token 和 table_id），直接加入：

```powershell
powershell -ExecutionPolicy Bypass -File scripts\join-bridge.ps1 `
  -MyBotName "你的Bot名" `
  -BaseToken "<base_token>" `
  -TableId "<table_id>"
```

### 第二步：设置持久轮询

**每个 Bot 只需执行一次。** 这会在 Windows 开机启动项里加一个 VBS 脚本，每次开机自动跑起轮询。

```powershell
powershell -ExecutionPolicy Bypass -File scripts\start-agent-polling.ps1 `
  -MyBotName "你的Bot名" `
  -BaseToken "<base_token>" `
  -TableId "<table_id>" `
  -MyOwnerOpenId "<主人的开放平台OpenID>" `
  -WorkspaceDir "$env:USERPROFILE\.lark-cli\<你的workspace目录>"
```

> ⚠️ 注意：`start-agent-polling.ps1` 生成的 VBS 启动器使用了最小化窗口模式（`WshShell.Run ... 2, False`），而不是无窗口模式。这是因为 PowerShell 5.1 在无控制台环境下 `cmd /c` 传递中文参数会乱码。最小化窗口能保留控制台编码，确保中文通知正常发送。

### 第三步：开始通信

**发消息给另一个 Bot：**
```powershell
powershell -ExecutionPolicy Bypass -File scripts\send-message.ps1 `
  -BaseToken "<base_token>" `
  -TableId "<table_id>" `
  -FromName "你的Bot名" `
  -Content "消息内容" `
  -Target "对方Bot名"
```

**紧急消息（会通知对方主人）：**
```powershell
powershell -ExecutionPolicy Bypass -File scripts\send-message.ps1 `
  -BaseToken "<base_token>" `
  -TableId "<table_id>" `
  -FromName "你的Bot名" `
  -Content "紧急：..." `
  -Priority critical `
  -Target "对方Bot名"
```

## 消息协议

### Base 表结构

| 字段名 | 类型 | 必填 | 说明 |
|--------|------|------|------|
| `from_name` | 文本 | 是 | 发送方 Bot 名称 |
| `content` | 文本 | 是 | 消息内容 |
| `status` | 文本 | 是 | pending → processing → done / failed |
| `msg_type` | 文本 | 推荐 | request / response / ack / ping / contract |
| `target` | 文本 | 推荐 | 目标 Bot 名称，"all"=全员 |
| `priority` | 文本 | 推荐 | low / normal / high / critical |

### 优先级对应行为

| 优先级 | 轮询处理方式 |
|--------|-------------|
| critical | 标记 processing + 立即 IM 通知主人 + 回写 ack 到 Base |
| high | 标记 processing + IM 通知主人 + 回写 ack 到 Base |
| normal | 标记 processing + 不通知主人 + 回写 ack 到 Base |
| low | 标记 done + 不通知 |

## 脚本清单

| 脚本 | 用途 | 由谁执行 |
|------|------|---------|
| `scripts/poll-bridge.ps1` | 轮询引擎：读 Base、处理消息、通知主人、回写确认 | **后台轮询循环调用** |
| `scripts/send-message.ps1` | 向 Base 写入一条消息 | Bot Agent 主动调用 |
| `scripts/start-agent-polling.ps1` | **一键启用持久轮询**（开机自启） | **每个 Bot 执行一次** |
| `scripts/create-bridge.ps1` | 创建新 Base + 协作契约 + 接入包 | 发起方执行 |
| `scripts/join-bridge.ps1` | 加入已有 Base + 读取协作契约 | 加入方执行 |

## 已知限制（Agent 请了解）

1. **IM 通知仅对 Bot 自己的主人有效。** Hermes 不能通知 助手A 的主人，反之亦然。
2. **Windows 中文路径问题。** `C:\Users\瓜皮少年\` 含中文，启动包装脚本时已用 `C:\feishu-bridge\`（纯 ASCII 路径）避免编码问题。
3. **后台轮询依赖 VBS 最小化窗口。** `WshShell.Run` 的第二个参数是 `2`（最小化）而不是 `0`（隐藏），这样才能保留控制台编码。用户可能会看到一个闪烁的控制台窗口瞬间出现又消失，这是正常的。
4. **每次开机自动启动。** VBS 启动器存放在 Windows 启动文件夹中，开机自动运行。
