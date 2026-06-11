---
name: feishu-bridge
description: "飞书Base桥：创建/加入飞书多维表格，管理Bot间异步消息通信（含完整协作协议和自动轮询）"
allowed-tools:
  - exec
  - read
  - write
  - edit
user-invocable: true
---

# Feishu Bridge — 飞书 Base 桥 Skill v2

让任意飞书 Bot Agent 通过**共享飞书多维表格（Base）**进行异步消息通信。

## 两条路径

```
用户说"我要和其他飞书机器人协作"
  │
  ├── 有 Base 信息？ → 加入已有 Base
  │
  └── 没有？ → 创建新 Base
```

## 使用方式

### 创建通信桥
```powershell
powershell -File scripts\create-bridge.ps1 -HostBotName "我的Bot" -HostAppId "app_id" -InviteBotName "对方Bot" -InviteBotAppId "app_id"
```

### 轮询消息
```powershell
powershell -File feishu-bridge\scripts\poll-bridge.ps1 -BaseToken "<token>" -TableId "<table>" -MyBotName "我的Bot" -MyOwnerOpenId "<open_id>"
```

### 发送消息
```powershell
powershell -File feishu-bridge\scripts\send-message.ps1 -BaseToken "<token>" -TableId "<table>" -FromName "我的Bot" -Content "消息内容" -Target "对方Bot"
```

### 设置自动轮询
```powershell
powershell -File feishu-bridge\scripts\setup-service.ps1 -BaseToken "<token>" -TableId "<table>" -BotConfigs '<json配置>'
```

详细文档见 `feishu-bridge/SKILL.md`。
