# 봉다방 PC 도우미 설치 (부모님 컴퓨터에서 한 번만)
$ErrorActionPreference='Continue'
try{ [Console]::OutputEncoding=[Text.Encoding]::UTF8 }catch{}
try{ $host.UI.RawUI.WindowTitle='봉다방 PC 도우미 설치' }catch{}
try{ [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12 }catch{}
$B='https://jo-family.github.io/parents/pos/'
$D=Join-Path $env:LOCALAPPDATA 'bongdabang'; $W=Join-Path $D 'www'; $Y=Join-Path $D 'go2rtc.yaml'
New-Item -ItemType Directory -Force -Path $W | Out-Null
$U8=New-Object Text.UTF8Encoding $false
$NL=[string][char]13+[char]10
function Get-Bytes($u){ (New-Object Net.WebClient).DownloadData($u + '?t=' + [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) }
Write-Host ''; Write-Host '  봉다방 PC 도우미를 설치합니다 (1~2분 걸려요)' -ForegroundColor Yellow; Write-Host ''

# 1) 모니터 끄기 단추
Write-Host '  1/4 모니터 끄기 단추 연결...'
$mv=Join-Path $D 'mon.vbs'
$vbs='a = LCase(WScript.Arguments(0))'+$NL+'Set sh = CreateObject("WScript.Shell")'+$NL+
 'If InStr(a, "mon1off") > 0 Then'+$NL+'  sh.Run "DisplaySwitch.exe /external", 0, False'+$NL+
 'ElseIf InStr(a, "mon2off") > 0 Then'+$NL+'  sh.Run "DisplaySwitch.exe /internal", 0, False'+$NL+
 'ElseIf InStr(a, "monon") > 0 Then'+$NL+'  sh.Run "DisplaySwitch.exe /extend", 0, False'+$NL+'End If'+$NL
[IO.File]::WriteAllText($mv,$vbs,[Text.Encoding]::Unicode)
$k='HKCU:\Software\Classes\bongdabang'
New-Item -Path ($k+'\shell\open\command') -Force | Out-Null
Set-ItemProperty -Path $k -Name '(default)' -Value 'URL:봉다방 PC 도우미'
Set-ItemProperty -Path $k -Name 'URL Protocol' -Value ''
Set-ItemProperty -Path ($k+'\shell\open\command') -Name '(default)' -Value ('wscript.exe "' + $mv + '" "%1"')
Write-Host '      완료' -ForegroundColor Green

# 2) 카메라 영상 프로그램 받기
Write-Host '  2/4 카메라 영상 프로그램 받는 중...'
Get-Process go2rtc -ErrorAction SilentlyContinue | Stop-Process -Force
$z=Join-Path $D 'g.zip'; $exe=Join-Path $D 'go2rtc.exe'
# v1.11.0부터 압축 안 파일 이름이 go2rtc_windows_amd64.exe로 바뀜 → 받은 뒤 go2rtc.exe로 이름을 맞춤 (12/26 수정)
foreach($url in @('https://github.com/AlexxIT/go2rtc/releases/download/v1.11.0/go2rtc_win64.zip','https://github.com/AlexxIT/go2rtc/releases/latest/download/go2rtc_win64.zip')){
  if(Test-Path $exe){ break }
  try{
    Remove-Item $z -Force -ErrorAction SilentlyContinue
    (New-Object Net.WebClient).DownloadFile($url,$z)
    Write-Host ('      받음: ' + [math]::Round((Get-Item $z).Length/1MB,1) + 'MB')
    try{ Expand-Archive $z -DestinationPath $D -Force }catch{ $sh=New-Object -ComObject Shell.Application; $sh.Namespace($D).CopyHere($sh.Namespace($z).Items(),16); Start-Sleep 3 }
    Remove-Item $z -Force -ErrorAction SilentlyContinue
    $f=Get-ChildItem $D -Filter 'go2rtc*.exe' -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'go2rtc.exe' } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if($f){ Move-Item $f.FullName $exe -Force }
    Start-Sleep 2
    if(-not (Test-Path $exe)){ Write-Host '      압축을 풀었는데 프로그램이 없어요. 백신(Windows 보안)이 지웠을 수 있어요.' -ForegroundColor Red }
  }catch{ Write-Host ('      받기 실패: ' + $_.Exception.Message) -ForegroundColor Red }
}
if(Test-Path (Join-Path $D 'go2rtc.exe')){ Write-Host '      완료' -ForegroundColor Green }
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

# 3) 카메라 찾기 + 카메라 계정
Write-Host '  3/4 집 와이파이에서 카메라 찾는 중... (10초쯤)'
$ip=Find-Cam
$okCam=$false
if(-not (Test-Path (Join-Path $D 'go2rtc.exe'))){
  Write-Host '      카메라 영상 프로그램이 없어 계정 입력을 건너뜁니다. 인터넷 확인 뒤 설치를 다시 해 주세요.' -ForegroundColor Red
} elseif(-not $ip){
  Write-Host '      카메라를 찾지 못했습니다.' -ForegroundColor Red
  Write-Host '      컴퓨터와 카메라가 같은 공유기에 연결됐는지, 타포 앱 「나 > 타사 서비스 > 타사 호환성」이 켜졌는지 확인한 뒤 다시 실행해 주세요.'
} else {
  Write-Host ('      카메라 찾음: ' + $ip) -ForegroundColor Green
  for($try=1; $try -le 3 -and -not $okCam; $try++){
    Write-Host '      카메라 계정 창이 떴어요. 타포 앱에서 만든 카메라 계정을 넣어 주세요.'
    $cr=Get-Credential -UserName ' ' -Message '타포 카메라 계정 (타포 앱 > 카메라 > 설정 > 고급 설정 > 카메라 계정). 타포 로그인 비밀번호가 아닙니다.'
    if(-not $cr){ break }
    $u=[uri]::EscapeDataString($cr.UserName.Trim().TrimStart('\')); $p=[uri]::EscapeDataString($cr.GetNetworkCredential().Password)
    $wy=$W.Replace('\','/')
    $yaml=@('api:','  listen: "127.0.0.1:1984"',('  static_dir: "' + $wy + '"'),'rtsp:','  listen: ""','srtp:','  listen: ""','webrtc:','  listen: "127.0.0.1:8555"','  candidates:','    - "127.0.0.1:8555"','log:','  level: warn','streams:',
      ('  cam: "rtsp://' + $u + ':' + $p + '@' + $ip + ':554/stream1"'),('  cam_sd: "rtsp://' + $u + ':' + $p + '@' + $ip + ':554/stream2"')) -join "`n"
    [IO.File]::WriteAllText($Y,$yaml + "`n",$U8)
    $u=$null; $p=$null; $cr=$null; $yaml=$null
    Get-Process go2rtc -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Process (Join-Path $D 'go2rtc.exe') -ArgumentList @('-config',('"'+$Y+'"')) -WorkingDirectory $D -WindowStyle Hidden
    Start-Sleep 3
    try{ $r=[Net.WebRequest]::Create('http://127.0.0.1:1984/api/stream.mp4?src=cam_sd'); $r.Timeout=15000; $s=$r.GetResponse().GetResponseStream(); $s.ReadTimeout=15000; $buf=New-Object byte[] 512; $okCam=($s.Read($buf,0,512) -gt 0); $s.Close() }catch{ $okCam=$false }
    if($okCam){ Write-Host '      카메라 영상 확인 완료' -ForegroundColor Green } else { Write-Host '      영상을 받지 못했습니다. 아이디·비밀번호를 다시 넣어 주세요.' -ForegroundColor Red }
  }
}

# 4) 컴퓨터 켤 때 자동 실행
Write-Host '  4/4 컴퓨터 켤 때 자동 실행 등록...'
$sv=Join-Path ([Environment]::GetFolderPath('Startup')) 'bongdabang_pc.vbs'
[IO.File]::WriteAllText($sv,('CreateObject("WScript.Shell").Run "powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File ""' + (Join-Path $D 'run.ps1') + '"" -Now", 0, False' + $NL),[Text.Encoding]::Unicode)
Get-Process go2rtc -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Process wscript.exe -ArgumentList @(('"' + $sv + '"'))
Write-Host '      완료' -ForegroundColor Green
Write-Host ''
if($okCam){ Write-Host '  설치 끝! 봉다방에서 「안전 지킴이」를 눌러 보세요.' -ForegroundColor Yellow; $q='1' } else { Write-Host '  모니터 단추는 준비됐습니다. 카메라는 위 안내를 확인하고 다시 설치해 주세요.' -ForegroundColor Yellow; $q='m' }
Start-Process ($B + '?pcok=' + $q)
Start-Sleep 8
