param(
  [string]$BaseToken,
  [string]$TableId,
  [string]$MyBotName,
  [string]$MyUserOpenId,
  [string]$CliDir
)

$ErrorActionPreference = "Continue"
lark-cli config strict-mode off 2>$null | Out-Null
Write-Host "POLL $(Get-Date -Format 'HH:mm:ss')" -ForegroundColor Cyan

$raw = lark-cli base +record-list --base-token $BaseToken --table-id $TableId --as user --format json 2>$null
if (-not $raw) { Write-Host "NO data"; lark-cli config strict-mode bot 2>$null; return }

$p = $raw | ConvertFrom-Json
if (-not $p.ok) { Write-Host "FAIL read"; lark-cli config strict-mode bot 2>$null; return }

$recs = $p.data.data; $flds = $p.data.fields; $rids = $p.data.record_id_list
if ($null -eq $recs -or $recs.Count -eq 0) { lark-cli config strict-mode bot 2>$null; return }
$cnt = 0

for ($i = 0; $i -lt $recs.Count; $i++) {
  $r = $recs[$i]; $rid = $rids[$i]
  function Get-Fld($flds, $rec, $name) {
    $idx = [array]::IndexOf($flds, $name)
    if ($idx -ge 0 -and $idx -lt $rec.Count) { return $rec[$idx] } else { return "" }
  }
  $s = Get-Fld $flds $r "status"; $f = Get-Fld $flds $r "from_name"
  $c = Get-Fld $flds $r "content"; $t = Get-Fld $flds $r "msg_type"
  $pr = Get-Fld $flds $r "priority"; $tg = Get-Fld $flds $r "target"
  
  if ($s -ne "pending") { continue }
  if ($f -eq $MyBotName) { continue }
  if ($tg -ne "" -and $tg -ne "all" -and $tg -ne $MyBotName) { continue }
  
  $cnt++; $cp = $c; if ($cp.Length -gt 120) { $cp = $cp.Substring(0,120) + "..." }
  Write-Host ">> rid=$rid from=$f type=$t pri=$pr" -ForegroundColor Yellow
  Write-Host "   $cp"
  
  $notify = ($t -eq "contract") -or ($pr -in @("critical","high")) -or ($c -match "紧急|电话|立刻|马上|急事|通知本人")
  if ($notify) {
    $url = "https://my.feishu.cn/base/"+$BaseToken
    $nm = if ($t -eq "contract") { "[Contract Changed] $url" } else { "[$pr] "+$f+" -> "+$cp }
    lark-cli im +messages-send --user-id $MyUserOpenId --text $nm --as bot 2>$null
    Write-Host "   Notified" -ForegroundColor Green
  }
  
  $sj = if ($t -eq "contract") { '{"status":"processing"}' } else { '{"status":"done"}' }
  [System.IO.File]::WriteAllText("$CliDir\_ps.json", $sj, [System.Text.UTF8Encoding]::new($false))
  lark-cli base +record-upsert --base-token $BaseToken --table-id $TableId --record-id $rid --as user --json "@_ps.json" 2>$null
  Remove-Item "$CliDir\_ps.json" -Force -ErrorAction SilentlyContinue
  Write-Host "   done" -ForegroundColor Green
}
if ($cnt -eq 0) { Write-Host "no new msg" }
Write-Host "POLL done ($cnt msgs)" -ForegroundColor Cyan
lark-cli config strict-mode bot 2>$null
