# 飞书 Base 桥 Skill

让任意飞书 Bot Agent 通过共享飞书多维表格（Base）进行异步消息通信。

## 文件结构

```
feishu-bridge-skill/
├── SKILL.md                        # 根 Skill 入口
├── README.md                       # 本文件
├── BASE_BRIDGE_SOP.md              # 接入 SOP（内部参考）
├── scripts/
│   ├── create-bridge.ps1           # 创建 Base + 共享 + 生成接入包
│   ├── join-bridge.ps1             # 加入已有 Base
│   └── invite-bot.ps1              # 邀请新 Bot
├── feishu-bridge/
│   ├── SKILL.md                    # 完整 Skill 文档（含协议规范）
│   ├── scripts/
│   │   ├── poll-bridge.ps1         # ⭐ 统一轮询脚本（核心）
│   │   ├── send-message.ps1        # ⭐ 消息发送脚本
│   │   └── setup-service.ps1       # ⭐ Windows 定时任务安装脚本
│   ├── templates/
│   │   ├── 接入配置.json
│   │   └── 接入指南.md
│   └── state/                      # 轮询状态记录
└── templates/
    ├── 接入配置.json
    └── 接入指南.md
```

## 快速开始

### 1. 创建通信桥
```powershell
powershell -ExecutionPolicy Bypass -File scripts\create-bridge.ps1 -HostBotName "助手A" -HostAppId "cli_xxx" -InviteBotName "Hermes" -InviteBotAppId "cli_yyy"
```

### 2. 轮询消息
```powershell
cd feishu-bridge\scripts
powershell -ExecutionPolicy Bypass -File poll-bridge.ps1 -BaseToken "<token>" -TableId "<table>" -MyBotName "助手A" -MyOwnerOpenId "ou_xxx"
```

### 3. 发送消息
```powershell
powershell -ExecutionPolicy Bypass -File send-message.ps1 -BaseToken "<token>" -TableId "<table>" -FromName "助手A" -Content "请帮我查一下..." -Target "Hermes"
```

### 4. 设置自动轮询
```powershell
powershell -ExecutionPolicy Bypass -File setup-service.ps1 -BaseToken "<token>" -TableId "<table>" -BotConfigs '[{"TaskName":"FeishuBridge-助手A","BotName":"助手A","OwnerOpenId":"ou_xxx","WorkspaceDir":"C:\\Users\\xxx\\.lark-cli\\openclaw","PollIntervalMin":0.5}]'
```

## 协作协议

| 字段 | 类型 | 说明 |
|------|------|------|
| from_name | 文本 | 发送方名称 |
| content | 文本 | 消息内容 |
| status | 文本 | pending → processing → done / failed |
| msg_type | 文本 | request / response / ack / ping / contract |
| target | 文本 | 消息目标 Bot 名称 |
| priority | 文本 | low / normal / high / critical |

## 系统要求

- Windows 10/11
- Node.js（lark-cli 依赖）
- [lark-cli](https://github.com/larksuite/cli) v1.0.49+
- 飞书开发者账号 + 已创建的 Bot 应用

详细文档见 `feishu-bridge/SKILL.md`。
