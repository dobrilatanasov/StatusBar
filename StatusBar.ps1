# =====================================================================
#  StatusBar v4.1 - transparent system monitor bar for Windows 11
#  Click CPU/GPU/RAM/etc -> Task Manager. Click LAN/Wi-Fi -> network settings.
#  RIGHT-CLICK the bar for all options (text size, alignment, position,
#  always on top, autostart, exit).
# =====================================================================

# Optional: path of StatusBar.exe when started through the exe launcher.
param([string]$ExePath = "", [int]$ParentPid = 0)

# ------------------------- SETTINGS (edit me) ------------------------
# These four are only FIRST-RUN defaults. After that, your choices from the
# right-click menu are remembered automatically.
$Position    = "Top"        # "Top" or "Bottom"
$FontSize    = 13           # 9 - 24
$Align       = "Left"       # "Left", "Right" or "Justified"
$AlwaysOnTop = $true

$Opacity     = 0.80         # 0.80 = 80% black. Lower = more see-through (e.g. 0.20)
$UpdateMs    = 1000         # refresh interval in milliseconds

# Logo on the far left. Put your logo image in this folder named logo.png
# (or logo.jpg). If there is no image, $LogoText is shown instead.
$ShowLogo    = $true
$LogoText    = "LEGION"     # use "" for no text

# Clock format: ddd = weekday, d = day, MMM = month, HH:mm = 24h time
# Examples: "ddd d MMM   HH:mm"   "dd.MM.yyyy  HH:mm:ss"   "hh:mm tt"
$ClockFormat = "ddd d MMM   HH:mm"

# Turn items on/off with $true / $false
$ShowCpu        = $true
$ShowGpu        = $true
$ShowRam        = $true
$ShowLan        = $true
$ShowDisk       = $true
$ShowWifi       = $true    # Wi-Fi name + signal, or "Ethernet"
$ShowTopProcess = $true    # program using the most CPU and the most RAM
$ShowProcesses  = $true
$ShowUptime     = $true
$ShowClock      = $true
# ---------------------------------------------------------------------

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml, System.Windows.Forms, System.Drawing

Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class Native {
  [StructLayout(LayoutKind.Sequential)]
  public struct RECT { public int left, top, right, bottom; }
  [StructLayout(LayoutKind.Sequential)]
  public struct APPBARDATA {
    public int cbSize; public IntPtr hWnd; public uint uCallbackMessage;
    public uint uEdge; public RECT rc; public IntPtr lParam;
  }
  [StructLayout(LayoutKind.Sequential)]
  public struct MEMORYSTATUSEX {
    public uint dwLength; public uint dwMemoryLoad;
    public ulong ullTotalPhys; public ulong ullAvailPhys;
    public ulong ullTotalPageFile; public ulong ullAvailPageFile;
    public ulong ullTotalVirtual; public ulong ullAvailVirtual;
    public ulong ullAvailExtendedVirtual;
  }
  [DllImport("shell32.dll")] public static extern UIntPtr SHAppBarMessage(uint msg, ref APPBARDATA data);
  [DllImport("kernel32.dll")] public static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX m);
  [DllImport("kernel32.dll")] public static extern ulong GetTickCount64();
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();

  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern uint GetDpiForSystem();

  // Moves/resizes the window using real screen pixels (no WPF unit conversion).
  public static bool Place(IntPtr hwnd, int x, int y, int w, int h) {
    return SetWindowPos(hwnd, IntPtr.Zero, x, y, w, h, 0x0004 | 0x0010 | 0x0040); // NOZORDER|NOACTIVATE|SHOWWINDOW
  }
  public static int[] GetRect(IntPtr hwnd) {
    RECT r; GetWindowRect(hwnd, out r);
    return new int[] { r.left, r.top, r.right, r.bottom };
  }

  // Reserves screen space for the bar so maximized windows don't cover it.
  // query=false pins the bar exactly to the screen edge (ignores other/ghost appbars).
  public static int[] Register(IntPtr hwnd, uint edge, int l, int t, int r, int b, int thickness, bool query) {
    APPBARDATA d = new APPBARDATA();
    d.cbSize = Marshal.SizeOf(d);
    d.hWnd = hwnd;
    d.uCallbackMessage = 0x0401;
    SHAppBarMessage(0, ref d);                 // ABM_NEW
    d.uEdge = edge;
    d.rc.left = l; d.rc.top = t; d.rc.right = r; d.rc.bottom = b;
    if (query) SHAppBarMessage(2, ref d);      // ABM_QUERYPOS
    if (edge == 1) d.rc.bottom = d.rc.top + thickness;
    else d.rc.top = d.rc.bottom - thickness;
    SHAppBarMessage(3, ref d);                 // ABM_SETPOS
    return new int[] { d.rc.left, d.rc.top, d.rc.right, d.rc.bottom };
  }
  public static void Unregister(IntPtr hwnd) {
    APPBARDATA d = new APPBARDATA();
    d.cbSize = Marshal.SizeOf(d);
    d.hWnd = hwnd;
    SHAppBarMessage(1, ref d);                 // ABM_REMOVE
  }
}
"@

[void][Native]::SetProcessDPIAware()

# Only allow one copy of the bar at a time
$mutex = New-Object System.Threading.Mutex($false, "Local\WinStatusBarApp")
if (-not $mutex.WaitOne(0)) { exit }

try {

# ------------------------- FOLDER + SAVED SETTINGS -------------------
$script:ExePath = $ExePath
if ($script:ExePath -and (Test-Path $script:ExePath)) {
    $script:AppDir = Split-Path -Parent $script:ExePath
} else {
    $script:ExePath = ""
    $script:AppDir = $PSScriptRoot
    if (-not $script:AppDir) { $script:AppDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
}

$script:settingsDir  = Join-Path $env:APPDATA "StatusBar"
$script:settingsFile = Join-Path $script:settingsDir "settings.json"

try {
    if (Test-Path $script:settingsFile) {
        $saved = Get-Content -Raw -Path $script:settingsFile | ConvertFrom-Json
        if ($saved.FontSize)  { $FontSize = [int]$saved.FontSize }
        if ($saved.Align)     { $Align = [string]$saved.Align }
        if ($saved.Position)  { $Position = [string]$saved.Position }
        if ($null -ne $saved.AlwaysOnTop) { $AlwaysOnTop = [bool]$saved.AlwaysOnTop }
    }
} catch { }
if ($FontSize -lt 9)  { $FontSize = 9 }
if ($FontSize -gt 24) { $FontSize = 24 }
if (@("Left","Right","Justified") -notcontains $Align) { $Align = "Left" }
if (@("Top","Bottom") -notcontains $Position) { $Position = "Top" }

function Save-Settings {
    try {
        [void][System.IO.Directory]::CreateDirectory($script:settingsDir)
        $obj = @{
            FontSize    = $script:FontSize
            Align       = $script:Align
            Position    = $script:Position
            AlwaysOnTop = [bool]$script:AlwaysOnTop
        }
        ($obj | ConvertTo-Json) | Set-Content -Path $script:settingsFile -Encoding UTF8
    } catch { }
}

# ----------------------------- COUNTERS ------------------------------
function New-Counter($cat, $name, $inst) {
    try {
        $c = New-Object System.Diagnostics.PerformanceCounter($cat, $name, $inst)
        [void]$c.NextValue()
        return $c
    } catch { return $null }
}

$script:cpuCounter = New-Counter "Processor Information" "% Processor Utility" "_Total"
if ($null -eq $script:cpuCounter) { $script:cpuCounter = New-Counter "Processor" "% Processor Time" "_Total" }

$script:diskIdle  = New-Counter "PhysicalDisk" "% Idle Time" "_Total"
$script:diskRead  = New-Counter "PhysicalDisk" "Disk Read Bytes/sec" "_Total"
$script:diskWrite = New-Counter "PhysicalDisk" "Disk Write Bytes/sec" "_Total"
$script:procCount = New-Counter "System" "Processes" ""
if ($null -eq $script:procCount) {
    try { $script:procCount = New-Object System.Diagnostics.PerformanceCounter("System", "Processes"); [void]$script:procCount.NextValue() } catch { $script:procCount = $null }
}

$script:gpuPrev = @{}
function Get-GpuLoad {
    try {
        $cat = New-Object System.Diagnostics.PerformanceCounterCategory("GPU Engine")
        $all = $cat.ReadCategory()
        $col = $all["Utilization Percentage"]
        if ($null -eq $col) { return $null }
        $cur = @{}
        $engines = @{}
        foreach ($key in $col.Keys) {
            $s = $col[$key].Sample
            $cur[$key] = $s
            if ($script:gpuPrev.ContainsKey($key)) {
                $v = [System.Diagnostics.CounterSample]::Calculate($script:gpuPrev[$key], $s)
                if ($key -match 'luid_(0x[0-9a-fA-F]+_0x[0-9a-fA-F]+)_phys_\d+_eng_(\d+)_engtype_(\w+)') {
                    $k = $matches[1] + "_" + $matches[2] + "_" + $matches[3]
                    if ($engines.ContainsKey($k)) { $engines[$k] += $v } else { $engines[$k] = $v }
                }
            }
        }
        $script:gpuPrev = $cur
        $max = 0.0
        foreach ($v in $engines.Values) { if ($v -gt $max) { $max = $v } }
        return [math]::Min(100, $max)
    } catch { return $null }
}

$script:netPrev = @{}
function Get-NetLoad {
    $result = @{ Pct = 0; Rx = 0; Tx = 0; Ok = $false }
    try {
        $cat = New-Object System.Diagnostics.PerformanceCounterCategory("Network Interface")
        $all = $cat.ReadCategory()
        $rx = $all["Bytes Received/sec"]
        $tx = $all["Bytes Sent/sec"]
        $bw = $all["Current Bandwidth"]
        $cur = @{}
        $totRx = 0.0; $totTx = 0.0; $maxPct = 0.0
        foreach ($name in $rx.Keys) {
            if ($name -match 'isatap|Loopback|Teredo|Pseudo|6to4|vEthernet|VMware|VirtualBox|Bluetooth|WAN Miniport|Hyper-V|Virtual|TAP-|Npcap|Filter|QoS|Scheduler|Kernel Debug') { continue }
            $bits = [double]$bw[$name].Sample.RawValue
            if ($bits -le 0) { continue }
            $r = $rx[$name].Sample
            $t = $tx[$name].Sample
            $cur[$name] = @{ rx = $r; tx = $t }
            if ($script:netPrev.ContainsKey($name)) {
                $rv = [System.Diagnostics.CounterSample]::Calculate($script:netPrev[$name].rx, $r)
                $tv = [System.Diagnostics.CounterSample]::Calculate($script:netPrev[$name].tx, $t)
                $totRx += $rv; $totTx += $tv
                $p = (($rv + $tv) * 8.0 / $bits) * 100.0
                if ($p -gt $maxPct) { $maxPct = $p }
                $result.Ok = $true
            }
        }
        $script:netPrev = $cur
        $result.Pct = [math]::Min(100, $maxPct)
        $result.Rx = $totRx
        $result.Tx = $totTx
    } catch { }
    return $result
}

function Get-RamInfo {
    $m = New-Object 'Native+MEMORYSTATUSEX'
    $m.dwLength = [System.Runtime.InteropServices.Marshal]::SizeOf($m)
    [void][Native]::GlobalMemoryStatusEx([ref]$m)
    return @{
        Pct   = [int]$m.dwMemoryLoad
        UsedG = ($m.ullTotalPhys - $m.ullAvailPhys) / 1GB
        TotG  = $m.ullTotalPhys / 1GB
    }
}

# ---- Top CPU / RAM program ----
$script:procPrev = @{}
$script:topInfo = $null
function Get-TopProcesses {
    try {
        $cat = New-Object System.Diagnostics.PerformanceCounterCategory("Process")
        $all = $cat.ReadCategory()
        $cpuCol = $all["% Processor Time"]
        $wsCol  = $all["Working Set - Private"]
        $ncpu = [Environment]::ProcessorCount
        $cpuBy = @{}; $ramBy = @{}; $cur = @{}
        $skip = '^(_Total|Idle|Memory Compression|Registry)$'

        foreach ($key in $cpuCol.Keys) {
            if ($key -match $skip) { continue }
            $name = $key -replace '#\d+$', ''
            $s = $cpuCol[$key].Sample
            $cur[$key] = $s
            if ($script:procPrev.ContainsKey($key)) {
                $v = [System.Diagnostics.CounterSample]::Calculate($script:procPrev[$key], $s)
                if ($v -lt 0) { $v = 0 }
                if ($cpuBy.ContainsKey($name)) { $cpuBy[$name] += $v } else { $cpuBy[$name] = $v }
            }
        }
        $script:procPrev = $cur

        if ($null -ne $wsCol) {
            foreach ($key in $wsCol.Keys) {
                if ($key -match $skip) { continue }
                $name = $key -replace '#\d+$', ''
                $b = [double]$wsCol[$key].Sample.RawValue
                if ($ramBy.ContainsKey($name)) { $ramBy[$name] += $b } else { $ramBy[$name] = $b }
            }
        }

        $info = @{ CpuName = $null; CpuPct = 0; RamName = $null; RamBytes = 0 }
        $best = -1.0
        foreach ($k in $cpuBy.Keys) { if ($cpuBy[$k] -gt $best) { $best = $cpuBy[$k]; $info.CpuName = $k } }
        if ($best -ge 0) { $info.CpuPct = [int][math]::Min(100, [math]::Round($best / $ncpu)) }
        $bestR = -1.0
        foreach ($k in $ramBy.Keys) { if ($ramBy[$k] -gt $bestR) { $bestR = $ramBy[$k]; $info.RamName = $k; $info.RamBytes = $bestR } }
        return $info
    } catch { return $null }
}

# ---- Wi-Fi / Ethernet detection ----
$script:linkKind  = "None"      # None / Ethernet / WiFi
$script:lastLink  = [DateTime]::MinValue
$script:wifiProc  = $null
$script:wifiSsid  = $null
$script:wifiSig   = $null
$virtualRegex = 'Virtual|VMware|VirtualBox|Hyper-V|vEthernet|TAP-|Npcap|Bluetooth|Loopback|isatap|Teredo|Pseudo|WireGuard|Tailscale|ZeroTier'

function Update-Connection {
    # Every 5 seconds: check which kind of connection is active
    if (((Get-Date) - $script:lastLink).TotalSeconds -ge 5) {
        $script:lastLink = Get-Date
        $kind = "None"
        try {
            foreach ($n in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
                if ($n.OperationalStatus -ne 'Up') { continue }
                if ($n.Name -match $virtualRegex -or $n.Description -match $virtualRegex) { continue }
                if ($n.GetIPProperties().GatewayAddresses.Count -eq 0) { continue }
                $t = [string]$n.NetworkInterfaceType
                if ($t -match '^(Ethernet|GigabitEthernet|FastEthernet)') { $kind = "Ethernet" }
                elseif ($t -eq 'Wireless80211' -and $kind -ne "Ethernet") { $kind = "WiFi" }
            }
        } catch { }
        $script:linkKind = $kind

        # Ask Windows for the Wi-Fi name/signal in the background (does not freeze the bar)
        if ($kind -eq "WiFi" -and $null -eq $script:wifiProc) {
            try {
                $psi = New-Object System.Diagnostics.ProcessStartInfo("netsh.exe", "wlan show interfaces")
                $psi.UseShellExecute = $false
                $psi.RedirectStandardOutput = $true
                $psi.CreateNoWindow = $true
                $oem = [System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage
                $psi.StandardOutputEncoding = [System.Text.Encoding]::GetEncoding($oem)
                $script:wifiProc = [System.Diagnostics.Process]::Start($psi)
            } catch { $script:wifiProc = $null }
        }
    }

    # Every tick: collect the answer from netsh when it has finished
    if ($null -ne $script:wifiProc -and $script:wifiProc.HasExited) {
        try {
            $out = $script:wifiProc.StandardOutput.ReadToEnd()
            $ssid = $null; $sig = $null
            foreach ($line in ($out -split "`r?`n")) {
                $idx = $line.IndexOf(':')
                if ($idx -lt 1) { continue }
                $k = $line.Substring(0, $idx).Trim()
                $v = $line.Substring($idx + 1).Trim()
                if ($k -eq 'SSID' -and $v) { $ssid = $v }
                elseif ($v -match '^(\d+)\s*%$') { $sig = [int]$matches[1] }
            }
            $script:wifiSsid = $ssid
            $script:wifiSig = $sig
        } catch { }
        try { $script:wifiProc.Dispose() } catch { }
        $script:wifiProc = $null
    }
}

# ---- Helpers ----
function Format-Speed($bytes) {
    if ($bytes -ge 1MB)     { return ("{0:N1} MB/s" -f ($bytes / 1MB)) }
    elseif ($bytes -ge 1KB) { return ("{0:N0} KB/s" -f ($bytes / 1KB)) }
    else                    { return ("{0:N0} B/s" -f $bytes) }
}
function Format-Size($bytes) {
    if ($bytes -ge 1GB) { return ("{0:N1} GB" -f ($bytes / 1GB)) }
    else                { return ("{0:N0} MB" -f ($bytes / 1MB)) }
}
function Format-Uptime {
    $ts = [TimeSpan]::FromMilliseconds([double][Native]::GetTickCount64())
    if ($ts.Days -gt 0)      { return ("{0}d {1}h {2}m" -f $ts.Days, $ts.Hours, $ts.Minutes) }
    elseif ($ts.Hours -gt 0) { return ("{0}h {1}m" -f $ts.Hours, $ts.Minutes) }
    else                     { return ("{0}m" -f $ts.Minutes) }
}
function Short-Name($s, $max) {
    if ($null -eq $s) { return "--" }
    if ($s.Length -gt $max) { return $s.Substring(0, $max - 1) + "~" }
    return $s
}
function Get-BarHeight { return [int][math]::Round($script:FontSize * 2.15) }

# ---- Autostart (Startup-folder shortcut) ----
$script:startupLink = Join-Path ([Environment]::GetFolderPath('Startup')) "StatusBar.lnk"
function Test-Autostart { return (Test-Path $script:startupLink) }
function Add-Autostart {
    $target = ""
    $shortcutArgs = ""
    if ($script:ExePath) {
        $target = $script:ExePath
    } else {
        $vbs = Join-Path $script:AppDir "Start_StatusBar.vbs"
        if (-not (Test-Path $vbs)) {
            [void][System.Windows.MessageBox]::Show("Could not find Start_StatusBar.vbs in:`n" + $script:AppDir, "StatusBar")
            return
        }
        $target = "wscript.exe"
        $shortcutArgs = '"' + $vbs + '"'
    }
    $ws = New-Object -ComObject WScript.Shell
    $s = $ws.CreateShortcut($script:startupLink)
    $s.TargetPath = $target
    $s.Arguments = $shortcutArgs
    $s.WorkingDirectory = $script:AppDir
    $s.Save()
    [void][System.Windows.MessageBox]::Show("The status bar will now start automatically when you sign in.`n(Keep the program in its current folder.)", "StatusBar")
}
function Remove-Autostart {
    try { Remove-Item -Path $script:startupLink -Force -ErrorAction Stop } catch { }
    [void][System.Windows.MessageBox]::Show("Autostart removed.", "StatusBar")
}

# ------------------------------- WINDOW ------------------------------
[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="StatusBar" WindowStyle="None" AllowsTransparency="True"
        Background="Transparent" ShowInTaskbar="False" Topmost="True"
        ResizeMode="NoResize" Width="800" Height="28">
  <Border x:Name="Bar">
    <DockPanel LastChildFill="True">
      <Grid x:Name="LogoHost" DockPanel.Dock="Left" Margin="14,0,8,0" VerticalAlignment="Center">
        <Image x:Name="LogoImg" Visibility="Collapsed" Stretch="Uniform" MaxWidth="170"
               RenderOptions.BitmapScalingMode="HighQuality"/>
        <TextBlock x:Name="LogoText" Visibility="Collapsed" FontFamily="Segoe UI" FontWeight="ExtraBold"
                   Foreground="#E2231A" VerticalAlignment="Center"/>
      </Grid>
      <TextBlock x:Name="ClockV" DockPanel.Dock="Right" VerticalAlignment="Center"
                 Margin="12,0,18,0" FontFamily="Segoe UI" FontWeight="SemiBold" Foreground="White"/>
      <StackPanel x:Name="Items" Orientation="Horizontal" VerticalAlignment="Center" Margin="8,0,8,0"/>
    </DockPanel>
  </Border>
</Window>
"@

$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))

$script:ui = @{}
foreach ($n in "Bar","ClockV","Items","LogoHost","LogoImg","LogoText") { $script:ui[$n] = $window.FindName($n) }

$script:FontSize = $FontSize
$script:Align = $Align
$script:Position = $Position
$script:AlwaysOnTop = $AlwaysOnTop

$alpha = [byte][math]::Round(255 * [math]::Max(0, [math]::Min(1, $Opacity)))
$script:ui.Bar.Background = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb($alpha, 0, 0, 0))
$script:ui.ClockV.Visibility = $(if ($ShowClock) { "Visible" } else { "Collapsed" })
$window.Height = Get-BarHeight
$window.Topmost = [bool]$script:AlwaysOnTop

$conv = New-Object System.Windows.Media.BrushConverter
$script:brushGreen  = $conv.ConvertFromString("#4ADE80")
$script:brushYellow = $conv.ConvertFromString("#FACC15")
$script:brushRed    = $conv.ConvertFromString("#F87171")
$script:brushGray   = $conv.ConvertFromString("#B0B0B0")
$script:brushWhite  = $conv.ConvertFromString("#FFFFFF")
$script:brushHover  = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(48, 255, 255, 255))
$script:brushClear  = [System.Windows.Media.Brushes]::Transparent

function Get-LoadBrush($pct) {
    if ($null -eq $pct) { return $script:brushGray }
    if ($pct -lt 60) { return $script:brushGreen }
    if ($pct -lt 85) { return $script:brushYellow }
    return $script:brushRed
}
function Get-SignalBrush($pct) {
    if ($null -eq $pct) { return $script:brushWhite }
    if ($pct -ge 60) { return $script:brushGreen }
    if ($pct -ge 30) { return $script:brushYellow }
    return $script:brushRed
}

# ------------------------------ LOGO ---------------------------------
$script:ui.LogoText.Text = $LogoText
$logoLoaded = $false
function Find-LogoFile {
    foreach ($d in @($script:AppDir, $script:settingsDir)) {
        foreach ($f in "logo.png", "logo.jpg", "logo.jpeg", "logo.bmp") {
            $p = Join-Path $d $f
            if (Test-Path $p) { return $p }
        }
    }
    return $null
}
if ($ShowLogo) {
    $logoPath = Find-LogoFile
    if ($logoPath) {
        try {
            $bi = New-Object System.Windows.Media.Imaging.BitmapImage
            $bi.BeginInit()
            $bi.CacheOption = "OnLoad"
            $bi.UriSource = New-Object System.Uri($logoPath)
            $bi.EndInit()
            $bi.Freeze()
            $script:ui.LogoImg.Source = $bi
            $script:ui.LogoImg.Visibility = "Visible"
            $logoLoaded = $true
        } catch { }
    }
    if ((-not $logoLoaded) -and $LogoText) { $script:ui.LogoText.Visibility = "Visible" }
}
if ((-not $ShowLogo) -or ((-not $logoLoaded) -and (-not $LogoText))) { $script:ui.LogoHost.Visibility = "Collapsed" }

# --------------------------- CLICK ACTIONS ---------------------------
function Invoke-ItemClick($key) {
    try {
        if ($key -eq "lan" -or $key -eq "wifi") { Start-Process "ms-settings:network-status" }
        else { Start-Process "taskmgr.exe" }
    } catch { }
}

# ---------------------------- RIGHT-CLICK MENU -----------------------
function New-MenuItem($header, $checkable) {
    $m = New-Object System.Windows.Controls.MenuItem
    $m.Header = $header
    $m.IsCheckable = $checkable
    return $m
}

$script:menu = New-Object System.Windows.Controls.ContextMenu
$script:mi = @{}
$script:mi.Inc     = New-MenuItem "Increase text size" $false
$script:mi.Dec     = New-MenuItem "Decrease text size" $false
$script:mi.Align   = New-MenuItem "Align stats" $false
$script:mi.AlLeft  = New-MenuItem "Left" $true
$script:mi.AlRight = New-MenuItem "Right" $true
$script:mi.AlJust  = New-MenuItem "Justified" $true
$script:mi.Pos     = New-MenuItem "Bar position" $false
$script:mi.PosTop  = New-MenuItem "Top of screen" $true
$script:mi.PosBot  = New-MenuItem "Bottom of screen" $true
$script:mi.OnTop   = New-MenuItem "Always on top" $true
$script:mi.AutoAdd = New-MenuItem "Add to autostart" $false
$script:mi.AutoDel = New-MenuItem "Remove from autostart" $false
$script:mi.Exit    = New-MenuItem "Exit status bar" $false

[void]$script:mi.Align.Items.Add($script:mi.AlLeft)
[void]$script:mi.Align.Items.Add($script:mi.AlRight)
[void]$script:mi.Align.Items.Add($script:mi.AlJust)
[void]$script:mi.Pos.Items.Add($script:mi.PosTop)
[void]$script:mi.Pos.Items.Add($script:mi.PosBot)

[void]$script:menu.Items.Add($script:mi.Inc)
[void]$script:menu.Items.Add($script:mi.Dec)
[void]$script:menu.Items.Add((New-Object System.Windows.Controls.Separator))
[void]$script:menu.Items.Add($script:mi.Align)
[void]$script:menu.Items.Add($script:mi.Pos)
[void]$script:menu.Items.Add($script:mi.OnTop)
[void]$script:menu.Items.Add((New-Object System.Windows.Controls.Separator))
[void]$script:menu.Items.Add($script:mi.AutoAdd)
[void]$script:menu.Items.Add($script:mi.AutoDel)
[void]$script:menu.Items.Add((New-Object System.Windows.Controls.Separator))
[void]$script:menu.Items.Add($script:mi.Exit)

$window.ContextMenu = $script:menu
$script:ui.Bar.ContextMenu = $script:menu
$script:ui.ClockV.ContextMenu = $script:menu
$script:ui.LogoHost.ContextMenu = $script:menu
$script:ui.Items.ContextMenu = $script:menu

function Sync-Menu {
    $script:mi.AlLeft.IsChecked  = ($script:Align -eq "Left")
    $script:mi.AlRight.IsChecked = ($script:Align -eq "Right")
    $script:mi.AlJust.IsChecked  = ($script:Align -eq "Justified")
    $script:mi.PosTop.IsChecked  = ($script:Position -eq "Top")
    $script:mi.PosBot.IsChecked  = ($script:Position -eq "Bottom")
    $script:mi.OnTop.IsChecked   = [bool]$script:AlwaysOnTop
}

# ------------------------------ BAR ITEMS ----------------------------
$script:items = @{}
function Add-BarItem($key, $label, $minWidth, $show, $two) {
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.FontFamily = New-Object System.Windows.Media.FontFamily("Segoe UI")
    $tb.FontSize = $script:FontSize
    $tb.VerticalAlignment = "Center"
    $tb.MinWidth = $minWidth
    $tb.Padding = New-Object System.Windows.Thickness(5, 2, 5, 2)
    $tb.Background = $script:brushClear
    $tb.Cursor = [System.Windows.Input.Cursors]::Hand
    $tb.Tag = $key
    $tb.ContextMenu = $script:menu
    $l = New-Object System.Windows.Documents.Run($label)
    $l.Foreground = $script:brushGray
    $v = New-Object System.Windows.Documents.Run("--")
    $v.FontWeight = [System.Windows.FontWeights]::SemiBold
    $v.Foreground = $script:brushWhite
    [void]$tb.Inlines.Add($l)
    [void]$tb.Inlines.Add($v)
    $v2 = $null
    if ($two) {
        $sep = New-Object System.Windows.Documents.Run("  |  ")
        $sep.Foreground = $script:brushGray
        $v2 = New-Object System.Windows.Documents.Run("--")
        $v2.FontWeight = [System.Windows.FontWeights]::SemiBold
        $v2.Foreground = $script:brushWhite
        [void]$tb.Inlines.Add($sep)
        [void]$tb.Inlines.Add($v2)
    }
    $tb.Add_MouseLeftButtonUp({ Invoke-ItemClick $this.Tag })
    $tb.Add_MouseEnter({ $this.Background = $script:brushHover })
    $tb.Add_MouseLeave({ $this.Background = $script:brushClear })
    [void]$script:ui.Items.Children.Add($tb)
    $script:items[$key] = @{ Block = $tb; Label = $l; V = $v; V2 = $v2; Show = $show }
}

Add-BarItem "cpu"    "CPU "   62  $ShowCpu        $false
Add-BarItem "gpu"    "GPU "   62  $ShowGpu        $false
Add-BarItem "ram"    "RAM "  165  $ShowRam        $false
Add-BarItem "lan"    "LAN "  225  $ShowLan        $false
Add-BarItem "disk"   "DISK " 215  $ShowDisk       $false
Add-BarItem "wifi"   "NET "  150  $ShowWifi       $false
Add-BarItem "top"    "TOP "  250  $ShowTopProcess $true
Add-BarItem "proc"   "PROC "  75  $ShowProcesses  $false
Add-BarItem "uptime" "UP "    90  $ShowUptime     $false

$priority     = "cpu","ram","lan","gpu","disk","wifi","top","uptime","proc"   # hidden last-first when space runs out
$displayOrder = "cpu","gpu","ram","lan","disk","wifi","top","proc","uptime"

function Apply-FontSize {
    foreach ($k in $script:items.Keys) { $script:items[$k].Block.FontSize = $script:FontSize }
    $script:ui.ClockV.FontSize = $script:FontSize
    $script:ui.LogoText.FontSize = $script:FontSize + 2
    $script:ui.LogoImg.Height = [math]::Round((Get-BarHeight) * 0.6)
}

# Fits items to the available width and applies Left / Right / Justified
function Fit-Bar {
    $inf = New-Object System.Windows.Size([double]::PositiveInfinity, [double]::PositiveInfinity)
    $logoW = 0
    if ($script:ui.LogoHost.Visibility -eq "Visible") {
        $script:ui.LogoHost.Measure($inf)
        $logoW = $script:ui.LogoHost.DesiredSize.Width
    }
    $clockW = 0
    if ($ShowClock) {
        $script:ui.ClockV.Measure($inf)
        $clockW = $script:ui.ClockV.DesiredSize.Width
    }
    $total = $script:barW
    if (-not $total) { $total = $window.ActualWidth }
    $avail = $total - $logoW - $clockW - 16
    $gapMin = 22
    $zero = New-Object System.Windows.Thickness(0)

    $shown = @{}
    $used = 0.0
    $full = $false
    foreach ($k in $priority) {
        $it = $script:items[$k]
        if (-not $it.Show) { $it.Block.Visibility = "Collapsed"; continue }
        $it.Block.Margin = $zero
        $it.Block.Visibility = "Visible"
        $it.Block.Measure($inf)
        $w = $it.Block.DesiredSize.Width
        $add = $w
        if ($shown.Count -gt 0) { $add += $gapMin }
        if ((-not $full) -and (($used + $add) -le $avail)) {
            $used += $add
            $shown[$k] = $w
        } else {
            $full = $true
            $it.Block.Visibility = "Collapsed"
        }
    }

    $order = @()
    $sumW = 0.0
    foreach ($k in $displayOrder) { if ($shown.ContainsKey($k)) { $order += $k; $sumW += $shown[$k] } }
    $n = $order.Count
    $gap = 0.0
    if ($n -gt 1) {
        $free = ($avail - $sumW - 1) / ($n - 1)
        if ($script:Align -eq "Justified") { $gap = [math]::Max($gapMin, $free) }
        else { $gap = [math]::Max($gapMin, [math]::Min(26, $free)) }
    }
    for ($i = 0; $i -lt $n; $i++) {
        $m = $gap
        if ($i -eq $n - 1) { $m = 0 }
        $script:items[$order[$i]].Block.Margin = New-Object System.Windows.Thickness(0, 0, $m, 0)
    }

    if ($script:Align -eq "Right") { $script:ui.Items.HorizontalAlignment = "Right" }
    elseif ($script:Align -eq "Justified") { $script:ui.Items.HorizontalAlignment = "Stretch" }
    else { $script:ui.Items.HorizontalAlignment = "Left" }
}

# ------------------------------ UPDATE LOOP --------------------------
$down = [string][char]0x2193
$up   = [string][char]0x2191
$script:tick = 0

function Update-Bar {
    $script:tick++

    # Clock
    if ($ShowClock) { $script:ui.ClockV.Text = (Get-Date).ToString($ClockFormat) }

    # CPU
    if ($ShowCpu) {
        $cpu = 0
        if ($script:cpuCounter) {
            try { $cpu = [int][math]::Min(100, [math]::Round($script:cpuCounter.NextValue())) } catch { }
        }
        $script:items.cpu.V.Text = "$cpu%"
        $script:items.cpu.V.Foreground = Get-LoadBrush $cpu
    }

    # GPU
    if ($ShowGpu) {
        $gpu = Get-GpuLoad
        if ($null -eq $gpu) {
            $script:items.gpu.V.Text = "N/A"
            $script:items.gpu.V.Foreground = $script:brushGray
        } else {
            $g = [int][math]::Round($gpu)
            $script:items.gpu.V.Text = "$g%"
            $script:items.gpu.V.Foreground = Get-LoadBrush $g
        }
    }

    # RAM
    if ($ShowRam) {
        $ram = Get-RamInfo
        $script:items.ram.V.Text = ("{0}%  ({1:N1}/{2:N1} GB)" -f $ram.Pct, $ram.UsedG, $ram.TotG)
        $script:items.ram.V.Foreground = Get-LoadBrush $ram.Pct
    }

    # LAN
    if ($ShowLan) {
        $net = Get-NetLoad
        if ($net.Ok) {
            $np = $net.Pct
            $pctText = if ($np -lt 10) { "{0:N1}" -f $np } else { "{0:N0}" -f $np }
            $script:items.lan.V.Text = ("{0}%  {1} {2}  {3} {4}" -f $pctText, $down, (Format-Speed $net.Rx), $up, (Format-Speed $net.Tx))
            $script:items.lan.V.Foreground = Get-LoadBrush $np
        } else {
            $script:items.lan.V.Text = "--"
            $script:items.lan.V.Foreground = $script:brushGray
        }
    }

    # Disk
    if ($ShowDisk) {
        if ($script:diskIdle) {
            try {
                $busy = 100 - $script:diskIdle.NextValue()
                $busy = [int][math]::Max(0, [math]::Min(100, [math]::Round($busy)))
                $rd = 0; $wr = 0
                if ($script:diskRead)  { $rd = $script:diskRead.NextValue() }
                if ($script:diskWrite) { $wr = $script:diskWrite.NextValue() }
                $script:items.disk.V.Text = ("{0}%  R {1}  W {2}" -f $busy, (Format-Speed $rd), (Format-Speed $wr))
                $script:items.disk.V.Foreground = Get-LoadBrush $busy
            } catch { $script:items.disk.V.Text = "--" }
        } else {
            $script:items.disk.V.Text = "N/A"
            $script:items.disk.V.Foreground = $script:brushGray
        }
    }

    # Wi-Fi / Ethernet
    if ($ShowWifi) {
        Update-Connection
        $it = $script:items.wifi
        if ($script:linkKind -eq "Ethernet") {
            $it.V.Text = "Ethernet"
            $it.V.Foreground = $script:brushGreen
        } elseif ($script:linkKind -eq "WiFi") {
            if ($script:wifiSsid) {
                $txt = "Wi-Fi " + (Short-Name $script:wifiSsid 18)
                if ($null -ne $script:wifiSig) { $txt += "  " + $script:wifiSig + "%" }
                $it.V.Text = $txt
                $it.V.Foreground = Get-SignalBrush $script:wifiSig
            } else {
                $it.V.Text = "Wi-Fi"
                $it.V.Foreground = $script:brushWhite
            }
        } else {
            $it.V.Text = "Offline"
            $it.V.Foreground = $script:brushRed
        }
    }

    # Top CPU / RAM program (refreshed every 2 seconds)
    if ($ShowTopProcess) {
        if (($script:tick % 2) -eq 0 -or $null -eq $script:topInfo) {
            $ti = Get-TopProcesses
            if ($null -ne $ti) { $script:topInfo = $ti }
        }
        $ti = $script:topInfo
        $it = $script:items.top
        if ($null -ne $ti -and $null -ne $ti.CpuName) {
            $it.V.Text  = ("{0} {1}%" -f (Short-Name $ti.CpuName 14), $ti.CpuPct)
            $it.V.Foreground = Get-LoadBrush $ti.CpuPct
            $it.V2.Text = ("{0} {1}" -f (Short-Name $ti.RamName 14), (Format-Size $ti.RamBytes))
            $it.V2.Foreground = $script:brushWhite
        } else {
            $it.V.Text = "--"
            $it.V2.Text = "--"
        }
    }

    # Process count
    if ($ShowProcesses) {
        $pc = "--"
        if ($script:procCount) { try { $pc = [int]$script:procCount.NextValue() } catch { } }
        $script:items.proc.V.Text = "$pc"
    }

    # Uptime
    if ($ShowUptime) { $script:items.uptime.V.Text = Format-Uptime }

    Fit-Bar
}

# --------------------- POSITION / SIZE (appbar) ----------------------
$script:hwnd = [IntPtr]::Zero
$script:scale = 1.0

$script:barRect = $null
$script:barW = 0
$script:screenKey = ""
$script:lastRepair = [DateTime]::MinValue

function Get-Scale {
    $dpi = 0
    try { $dpi = [Native]::GetDpiForSystem() } catch { }
    if ($dpi -gt 0) { return ($dpi / 96.0) }
    try {
        $src = [System.Windows.PresentationSource]::FromVisual($window)
        return $src.CompositionTarget.TransformToDevice.M11
    } catch { }
    return 1.0
}

function Apply-Layout {
    if ($script:hwnd -eq [IntPtr]::Zero) { return }
    $script:scale = Get-Scale
    $thick = [int][math]::Round((Get-BarHeight) * $script:scale)
    $scr = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    [Native]::Unregister($script:hwnd)
    if ($script:Position -eq "Bottom") {
        $rc = [Native]::Register($script:hwnd, [uint32]3, $scr.Left, $scr.Top, $scr.Right, $scr.Bottom, $thick, $true)
    } else {
        $rc = [Native]::Register($script:hwnd, [uint32]1, $scr.Left, $scr.Top, $scr.Right, $scr.Bottom, $thick, $false)
    }
    $script:barRect = $rc
    $script:barW = ($rc[2] - $rc[0]) / $script:scale
    [void][Native]::Place($script:hwnd, $rc[0], $rc[1], ($rc[2] - $rc[0]), ($rc[3] - $rc[1]))
    $script:screenKey = "{0}x{1}@{2}" -f $scr.Width, $scr.Height, $script:scale
}

# Runs every tick: puts the bar back if Windows (or a display/DPI change) moved it
function Check-Position {
    if ($script:hwnd -eq [IntPtr]::Zero -or $null -eq $script:barRect) { return }
    $scr = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $key = "{0}x{1}@{2}" -f $scr.Width, $scr.Height, (Get-Scale)
    if ($key -ne $script:screenKey) { Apply-Layout; return }

    $e = $script:barRect
    $r = [Native]::GetRect($script:hwnd)
    if (([math]::Abs($r[0] - $e[0]) -gt 1) -or ([math]::Abs($r[1] - $e[1]) -gt 1) -or
        ([math]::Abs($r[2] - $e[2]) -gt 1) -or ([math]::Abs($r[3] - $e[3]) -gt 1)) {
        [void][Native]::Place($script:hwnd, $e[0], $e[1], ($e[2] - $e[0]), ($e[3] - $e[1]))
    }

    # Is the screen space really reserved? If not, register again (at most every 10 s)
    $wa = [System.Windows.Forms.SystemInformation]::WorkingArea
    $bad = $false
    if ($script:Position -eq "Top") { if ($wa.Top -lt ($e[3] - 2)) { $bad = $true } }
    else { if ($wa.Bottom -gt ($e[1] + 2)) { $bad = $true } }
    if ($bad -and (((Get-Date) - $script:lastRepair).TotalSeconds -ge 10)) {
        $script:lastRepair = Get-Date
        Apply-Layout
    }
}

function Change-FontSize($delta) {
    $n = [int]$script:FontSize + $delta
    if ($n -lt 9) { $n = 9 }
    if ($n -gt 24) { $n = 24 }
    if ($n -eq $script:FontSize) { return }
    $script:FontSize = $n
    Apply-FontSize
    Apply-Layout
    Fit-Bar
    Save-Settings
}

Apply-FontSize
Sync-Menu

# ---- menu actions ----
$script:mi.Inc.Add_Click({ Change-FontSize 1 })
$script:mi.Dec.Add_Click({ Change-FontSize -1 })
$script:mi.AlLeft.Add_Click({  $script:Align = "Left";      Sync-Menu; Fit-Bar; Save-Settings })
$script:mi.AlRight.Add_Click({ $script:Align = "Right";     Sync-Menu; Fit-Bar; Save-Settings })
$script:mi.AlJust.Add_Click({  $script:Align = "Justified"; Sync-Menu; Fit-Bar; Save-Settings })
$script:mi.PosTop.Add_Click({  $script:Position = "Top";    Sync-Menu; Apply-Layout; Fit-Bar; Save-Settings })
$script:mi.PosBot.Add_Click({  $script:Position = "Bottom"; Sync-Menu; Apply-Layout; Fit-Bar; Save-Settings })
$script:mi.OnTop.Add_Click({
    $script:AlwaysOnTop = -not [bool]$script:AlwaysOnTop
    $window.Topmost = [bool]$script:AlwaysOnTop
    Sync-Menu
    Save-Settings
})
$script:mi.AutoAdd.Add_Click({ try { Add-Autostart } catch { } })
$script:mi.AutoDel.Add_Click({ try { Remove-Autostart } catch { } })
$script:mi.Exit.Add_Click({ $window.Close() })

$script:menu.Add_Opened({
    $has = Test-Autostart
    $script:mi.AutoAdd.IsEnabled = -not $has
    $script:mi.AutoDel.IsEnabled = $has
    Sync-Menu
})

# ---- window events ----
$window.Add_Loaded({
    $script:hwnd = (New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle
    Apply-Layout
    try { Update-Bar } catch { }
})

$window.Add_Closing({
    if ($script:hwnd -ne [IntPtr]::Zero) { [Native]::Unregister($script:hwnd) }
})

$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds($UpdateMs)
$timer.Add_Tick({
    try { Check-Position } catch { }
    try { Update-Bar } catch { }
    if ($ParentPid -gt 0) {
        $alive = $true
        try { [void][System.Diagnostics.Process]::GetProcessById($ParentPid) } catch { $alive = $false }
        if (-not $alive) { $window.Close() }
    }
})
$timer.Start()

[void]$window.ShowDialog()

} catch {
    [System.Windows.Forms.MessageBox]::Show($_.Exception.ToString(), "StatusBar error") | Out-Null
} finally {
    try { if ($script:hwnd -ne [IntPtr]::Zero) { [Native]::Unregister($script:hwnd) } } catch { }
    try { $mutex.ReleaseMutex() } catch { }
}
