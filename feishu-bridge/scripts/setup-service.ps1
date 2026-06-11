<#
.SYNOPSIS
  飞书 Base 桥轮询服务安装脚本 — 为 Bot 创建 Windows 定时任务

.DESCRIPTION
  为指定的飞书 Bot 创建 Windows Scheduled Task，定期执行 poll-bridge.ps1 轮询共享 Base。
  每个 Bot 需要自己的定时任务，参数各自独立。

  参数化设计：可同时设置多个 Bot，也可只设置一个。

.PARAMETER BotConfigs
  Bot 配置的 JSON 数组字符串。每个元素包含：
  - TaskName: Windows 任务名称
  - BotName: Bot 显示名称（用于消息过滤）
  - OwnerOpenId: Bot 主人飞书 OpenID（用于通知）
  - WorkspaceDir: 该 Bot 的 lark-cli workspace 目录
  - PollIntervalMin: 轮询间隔（分钟，默认 0.5 = 30秒）

.PARAMETER BaseToken
  飞书多维表格 base_token（所有 Bot 共享同一个）

.PARAMETER TableId
  飞书多维表格 table_id（所有 Bot 共享同一个）

.PARAMETER ScriptDir
  poll-bridge.ps1 所在目录（默认脚本同目录）

.EXAMPLE
  # 为 Hermes 创建轮询任务
  powershell -File setup-service.ps1 `
    -BaseToken "IWNsb1SH3achqxstUdBc8kbgnch" `
    -TableId "tblUyyO5S0qtrdzZ" `
    -BotConfigs '[{"TaskName":"FeishuBridge-Hermes","BotName":"Hermes","OwnerOpenId":"ou_65c457013551208447f35f4c21530af7","WorkspaceDir":"C:\\Users\\瓜皮少年\\.lark-cli\\hermes","PollIntervalMin":0.5}]'

.EXAMPLE
  # 同时为两个 Bot 创建轮询任务
  powershell -File setup-service.ps1 `
    -BaseToken "IWNsb1SH3achqxstUdBc8kbgnch" `
    -TableId "tblUyyO5S0qtrdzZ" `
    -BotConfigs '[{"TaskName":"FeishuBridge-助手A","BotName":"助手A","OwnerOpenId":"ou_889a92edc54b64d9a22959db779c4fb8","WorkspaceDir":"C:\\Users\\瓜皮少年\\.lark-cli\\openclaw","PollIntervalMin":0.5},{"TaskName":"FeishuBridge-Hermes","BotName":"Hermes","OwnerOpenId":"ou_65c457013551208447f35f4c21530af7","WorkspaceDir":"C:\\Users\\瓜皮少年\\.lark-cli\\hermes","PollIntervalMin":0.5}]'
#>

param(
  [Parameter(Mandatory = $true)][string]$BaseToken,
  [Parameter(Mandatory = $true)][string]$TableId,
  [Parameter(Mandatory = $true)][string]$BotConfigs,
  [Parameter(Mandatory = $false)][string]$ScriptDir = ""
)

$ErrorActionPreference = "Stop"

# ============================================================
# 配置
# ============================================================
if ($ScriptDir -eq "") { $ScriptDir = $PSScriptRoot }
$PollScript = Join-Path $ScriptDir "poll-bridge.ps1"
$LogDir = "$env:USERPROFILE\feishu-bridge-logs"
if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }

# ============================================================
# 辅助函数
# ============================================================

function Write-Msg {
  param([string]$Level, [string]$Text)
  $colors = @{ INFO = "Green"; WARN = "Yellow"; ERROR = "Red"; OK = "Cyan"; STEP = "Magenta" }
  $c = if ($colors.ContainsKey($Level)) { $colors[$Level] } else { "White" }
  Write-Host "[$Level] $Text" -ForegroundColor $c
}

# ============================================================
# 解析配置
# ============================================================
Write-Msg "STEP" "========== 飞书 Base 桥 — 轮询服务安装 =========="

$configs = $BotConfigs | ConvertFrom-Json
Write-Msg "INFO" "共 $($configs.Count) 个 Bot 配置"

# ============================================================
# 创建定时任务
# ============================================================
foreach ($bot in $configs) {
  $taskName = $bot.TaskName
  $botName  = $bot.BotName
  $ownerId  = $bot.OwnerOpenId
  $wsDir    = $bot.WorkspaceDir
  $interval = if ($bot.PollIntervalMin -and $bot.PollIntervalMin -gt 0) { $bot.PollIntervalMin } else { 0.5 }

  Write-Msg "STEP" "── $taskName ($botName) ──"

  # 检查 poll 脚本
  if (-not (Test-Path $PollScript)) {
    Write-Msg "ERROR" "poll-bridge.ps1 未找到: $PollScript"
    continue
  }

  # 检查 workspace 目录
  if ($wsDir -ne "" -and -not (Test-Path "$wsDir\config.json")) {
    Write-Msg "WARN" "Workspace 目录未找到: $wsDir\config.json (将使用默认配置)"
  }

  # 构建执行命令
  $wsArg = if ($wsDir -ne "") { " -WorkspaceDir '$wsDir'" } else { "" }
  $powershellCmd = "powershell -ExecutionPolicy Bypass -File '$PollScript' -BaseToken '$BaseToken' -TableId '$TableId' -MyBotName '$botName' -MyOwnerOpenId '$ownerId'$wsArg >> '$LogDir\$taskName.log' 2>&1"

  # 每分钟间隔的秒数 (转换为每 N 分钟触发一次)
  $intervalMinutes = [int][Math]::Ceiling($interval)
  if ($intervalMinutes -lt 1) { $intervalMinutes = 1 }

  # 构建 XML 触发器 (每 $intervalMinutes 分钟重复一次)
  $taskXml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>飞书Base桥轮询 - $botName</Description>
  </RegistrationInfo>
  <Triggers>
    <CalendarTrigger>
      <Repetition>
        <Interval>PT${intervalMinutes}M</Interval>
        <StopAtDurationEnd>false</StopAtDurationEnd>
      </Repetition>
      <StartBoundary>$(Get-Date -Format "yyyy-MM-ddT00:00:00")</StartBoundary>
      <Enabled>true</Enabled>
    </CalendarTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>$env:USERNAME</UserId>
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>LeastPrivilege</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <Enabled>true</Enabled>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>powershell</Command>
      <Arguments>-ExecutionPolicy Bypass -File "$PollScript" -BaseToken "$BaseToken" -TableId "$TableId" -MyBotName "$botName" -MyOwnerOpenId "$ownerId"$wsArg</Arguments>
    </Exec>
  </Actions>
</Task>
"@

  # 写入临时 XML 文件
  $tempXml = Join-Path $env:TEMP "bridge_task_$([System.IO.Path]::GetRandomFileName()).xml"
  [System.IO.File]::WriteAllText($tempXml, $taskXml, [System.Text.UnicodeEncoding]::new($false, $true))

  # 通过 schtasks 创建任务
  try {
    $createResult = cmd /c "schtasks /Create /TN `"$taskName`" /XML `"$tempXml`" /F 2>&1"
    if ($LASTEXITCODE -eq 0) {
      Write-Msg "OK" "定时任务创建成功: $taskName (每 $intervalMinutes 分钟)"
    } else {
      Write-Msg "WARN" "任务创建结果: $createResult"
    }
  } catch {
    Write-Msg "ERROR" "创建任务失败: $_"
  }

  # 清理
  Remove-Item $tempXml -Force -ErrorAction SilentlyContinue

  # 立即运行一次测试
  try {
    Write-Msg "INFO" "立即运行一次测试..."
    $null = cmd /c "schtasks /Run /TN `"$taskName`" 2>&1"
    Write-Msg "OK" "已触发即时运行"
  } catch {
    Write-Msg "WARN" "触发即时运行失败: $_"
  }
}

Write-Msg "STEP" "========== 安装完成 =========="
Write-Msg "INFO" "日志目录: $LogDir"
Write-Msg "INFO" ""
Write-Msg "INFO" "管理命令:"
Write-Msg "INFO" "  查看任务: schtasks /Query /TN FeishuBridge-* /V"
Write-Msg "INFO" "  停止任务: schtasks /End /TN <任务名>"
Write-Msg "INFO" "  删除任务: schtasks /Delete /TN <任务名> /F"
Write-Msg "INFO" "  立即运行: schtasks /Run /TN <任务名>"
