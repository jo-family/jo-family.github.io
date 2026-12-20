# bongdabang PC helper (auto start): camera video program, follow camera address, refresh guard page
param([switch]$Now)
$D=Split-Path -Parent $MyInvocation.MyCommand.Path; $Y=Join-Path $D 'go2rtc.yaml'; $W=Join-Path $D 'www'
function Test-Port($ip,$p,$ms){ $c=New-Object Net.Sockets.TcpClient; try{ $a=$c.ConnectAsync($ip,$p); return ($a.Wait($ms) -and $c.Connected) } catch { return $false } finally { $c.Close() } }
function Find-Cam{
  $ips=@(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notmatch '^(127|169\.254)\.' } | ForEach-Object { $_.IPAddress })
  foreach($me in $ips){
    $pre=$me -replace '\.\d+$','.'; $t=@{}
    foreach($i in 1..254){ $h=$pre+$i; $c=New-Object Net.Sockets.TcpClient; try{ $t[$h]=@($c,$c.ConnectAsync($h,2020)) }catch{} }
    Start-Sleep -Milliseconds 1800
    $hit=@(); foreach($k in $t.Keys){ $c=$t[$k][0]; $a=$t[$k][1]; if($a.Status -eq 'RanToCompletion' -and $c.Connected){ $hit+=$k }; try{$c.Close()}catch{} }
    foreach($h in $hit){ if(Test-Port $h 554 1200){ return $h } }
  }
  return $null
}
function Get-Guard{ try{ $b=(New-Object Net.WebClient).DownloadData('https://jo-family.github.io/parents/pos/guard.html?t='+[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()); if([Text.Encoding]::UTF8.GetString($b) -match 'app-version'){ [IO.File]::WriteAllBytes((Join-Path $W 'guard.html'),$b) } }catch{} }
function Fix-Ip{ if(-not (Test-Path $Y)){return $false}; $y=[IO.File]::ReadAllText($Y); if($y -match '@([\d\.]+):554'){ $old=$Matches[1]; if(-not (Test-Port $old 554 1500)){ $n=Find-Cam; if($n -and $n -ne $old){ [IO.File]::WriteAllText($Y,$y.Replace('@'+$old+':554','@'+$n+':554'),(New-Object Text.UTF8Encoding $false)); return $true } } }; return $false }
function Start-G2{ Get-Process go2rtc -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 1; if(Test-Path $Y){ Start-Process (Join-Path $D 'go2rtc.exe') -ArgumentList @('-config',('"'+$Y+'"')) -WorkingDirectory $D -WindowStyle Hidden } }
$mx=New-Object Threading.Mutex($false,'Local\bongdabang_pc'); if(-not $mx.WaitOne(0)){ exit }
if(-not $Now){ Start-Sleep 20 }
Get-Guard; Fix-Ip | Out-Null; Start-G2
$n=0
while($true){ Start-Sleep 120; $n++
  if(-not (Get-Process go2rtc -ErrorAction SilentlyContinue)){ Start-G2 }
  if(Fix-Ip){ Start-G2 }
  if($n % 180 -eq 0){ Get-Guard } }
