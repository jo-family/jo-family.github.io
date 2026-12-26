# jojo audio auto switch v001 (2026-12-26)
# TV(HDMI) on  -> sound to TV
# TV off       -> sound to USB speaker
# Files: C:\Users\Public\jojo_audio\  (config.json, log.txt)
# Diag:  powershell -ExecutionPolicy Bypass -File audio_auto.ps1 -Diag
param([switch]$Diag, [switch]$Once)

$ErrorActionPreference = 'Continue'
$base = 'C:\Users\Public\jojo_audio'
if (-not (Test-Path $base)) { New-Item -ItemType Directory -Path $base | Out-Null }
$logf = Join-Path $base 'log.txt'
function Log($m) {
  $line = "[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m
  Add-Content -Path $logf -Value $line -Encoding UTF8
  if ($Diag -or $Once) { Write-Output $line }
  try { if ((Get-Item $logf).Length -gt 300KB) { $t = Get-Content $logf -Tail 400; Set-Content $logf $t -Encoding UTF8 } } catch {}
}

$cs = @'
using System;
using System.Runtime.InteropServices;
namespace JojoAudio {
  [StructLayout(LayoutKind.Sequential)] public struct PROPERTYKEY { public Guid fmtid; public int pid; }
  [StructLayout(LayoutKind.Sequential)] public struct PROPVARIANT { public short vt; public short r1, r2, r3; public IntPtr p; public int p2; }
  [Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  public interface IPropertyStore {
    int GetCount(out int c); int GetAt(int i, out PROPERTYKEY k);
    int GetValue(ref PROPERTYKEY k, out PROPVARIANT v); int SetValue(ref PROPERTYKEY k, ref PROPVARIANT v); int Commit();
  }
  [Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  public interface IMMDevice {
    int Activate(ref Guid iid, int ctx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o);
    int OpenPropertyStore(int access, out IPropertyStore ps);
    int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
    int GetState(out int st);
  }
  [Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  public interface IMMDeviceCollection { int GetCount(out int c); int Item(int i, out IMMDevice d); }
  [Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  public interface IMMDeviceEnumerator {
    int EnumAudioEndpoints(int flow, int mask, out IMMDeviceCollection c);
    int GetDefaultAudioEndpoint(int flow, int role, out IMMDevice d);
    int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string id, out IMMDevice d);
    int RegisterEndpointNotificationCallback(IntPtr c); int UnregisterEndpointNotificationCallback(IntPtr c);
  }
  [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] public class MMDeviceEnumeratorCom { }
  [Guid("f8679f50-850a-41cf-9c72-430f290290c8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  public interface IPolicyConfig {
    int GetMixFormat(); int GetDeviceFormat(); int ResetDeviceFormat(); int SetDeviceFormat();
    int GetProcessingPeriod(); int SetProcessingPeriod(); int GetShareMode(); int SetShareMode();
    int GetPropertyValue(); int SetPropertyValue();
    int SetDefaultEndpoint([MarshalAs(UnmanagedType.LPWStr)] string id, int role);
    int SetEndpointVisibility();
  }
  [ComImport, Guid("870af99c-171d-4f9e-af0d-e63df40c2bc9")] public class PolicyConfigCom { }
  public class Dev { public string Id; public string Name; public int State; }
  public static class Audio {
    static IMMDeviceEnumerator E() { return (IMMDeviceEnumerator)(new MMDeviceEnumeratorCom()); }
    public static Dev[] List() {
      IMMDeviceCollection c; E().EnumAudioEndpoints(0, 0xF, out c);
      int n; c.GetCount(out n); var r = new Dev[n];
      PROPERTYKEY k = new PROPERTYKEY(); k.fmtid = new Guid("a45c254e-df1c-4efd-8020-67d146a850e0"); k.pid = 14;
      for (int i = 0; i < n; i++) {
        IMMDevice d; c.Item(i, out d); var x = new Dev(); d.GetId(out x.Id); d.GetState(out x.State);
        try { IPropertyStore ps; d.OpenPropertyStore(0, out ps); PROPVARIANT v; ps.GetValue(ref k, out v);
              x.Name = (v.vt == 31) ? Marshal.PtrToStringUni(v.p) : ""; } catch { x.Name = ""; }
        r[i] = x;
      }
      return r;
    }
    public static string DefaultId() {
      try { IMMDevice d; int hr = E().GetDefaultAudioEndpoint(0, 1, out d); if (hr != 0 || d == null) return ""; string id; d.GetId(out id); return id; } catch { return ""; }
    }
    public static void SetDefault(string id) {
      var p = (IPolicyConfig)(new PolicyConfigCom());
      p.SetDefaultEndpoint(id, 0); p.SetDefaultEndpoint(id, 1); p.SetDefaultEndpoint(id, 2);
    }
  }
}
'@
if (-not ('JojoAudio.Audio' -as [type])) { Add-Type -TypeDefinition $cs -Language CSharp }

# settings (edit config.json to change)
$cfgf = Join-Path $base 'config.json'
$cfg = [ordered]@{
  tvPattern  = 'HDMI|NVIDIA|AMD High Definition|Display Audio|Intel\(R\) Display|TV|LG|SAMSUNG|SONY|DisplayPort'
  usbPattern = 'USB'
  monPattern = ''      # TV monitor name (empty = do not use monitor check)
  everySec   = 3
}
if (Test-Path $cfgf) { try { $j = Get-Content $cfgf -Raw | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $cfg[$p.Name] = $p.Value } } catch {} }
else { $cfg | ConvertTo-Json | Set-Content $cfgf -Encoding UTF8 }

function StateName($s) { switch ($s) { 1 {'켜짐'} 2 {'사용안함'} 4 {'없음'} 8 {'뽑힘(꺼짐)'} default {"$s"} } }
function Monitors {
  $out = @()
  try {
    $act = @{}; Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorBasicDisplayParams -ErrorAction Stop | % { $act[$_.InstanceName] = $_.Active }
    Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -ErrorAction Stop | % {
      $nm = ($_.UserFriendlyName | ? { $_ -ne 0 } | % { [char]$_ }) -join ''
      $out += [pscustomobject]@{ Name = $nm; Active = [bool]$act[$_.InstanceName]; Inst = $_.InstanceName }
    }
  } catch {}
  return $out
}
function TvOn($tv) {
  if (-not $tv -or $tv.State -ne 1) { return $false }
  if ($cfg.monPattern) { return [bool](Monitors | ? { $_.Active -and $_.Name -match $cfg.monPattern }) }
  return $true
}

if ($Diag) {
  "== 소리 장치 =="
  [JojoAudio.Audio]::List() | % { "{0,-12} {1}" -f (StateName $_.State), $_.Name }
  "기본 장치 ID: " + [JojoAudio.Audio]::DefaultId()
  "== 모니터 =="
  Monitors | % { "{0,-6} {1}" -f ($(if ($_.Active) {'켜짐'} else {'꺼짐'})), $_.Name }
  return
}

Log "시작 v001"
$last = ''
while ($true) {
  try {
    $all = [JojoAudio.Audio]::List()
    $tv  = $all | ? { $_.Name -match $cfg.tvPattern -and $_.Name -notmatch $cfg.usbPattern } | Sort-Object State, @{e={ if ($_.Name -match 'TV') {0} elseif ($_.Name -match 'HDMI') {1} else {2} }} | Select-Object -First 1
    $usb = $all | ? { $_.Name -match $cfg.usbPattern -and $_.State -eq 1 } | Select-Object -First 1
    $on = TvOn $tv
    $want = if ($on) { $tv } elseif ($usb) { $usb } else { $null }
    $cur = [JojoAudio.Audio]::DefaultId()
    $sig = "$on|$($want.Id)"
    if ($want -and $cur -ne $want.Id) {
      [JojoAudio.Audio]::SetDefault($want.Id)
      Log ("TV {0} -> 소리를 「{1}」(으)로 바꿈" -f $(if ($on) {'켜짐'} else {'꺼짐'}), $want.Name)
    } elseif ($sig -ne $last) {
      Log ("TV {0}, 지금 소리 장치 그대로 (TV:{1}={2}, USB:{3})" -f $(if ($on) {'켜짐'} else {'꺼짐'}), $tv.Name, (StateName $tv.State), $usb.Name)
    }
    $last = $sig
  } catch { Log ("오류: " + $_.Exception.Message) }
  if ($Once) { break }
  Start-Sleep -Seconds ([int]$cfg.everySec)
}
