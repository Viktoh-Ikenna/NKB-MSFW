# Takes the Microsoft Store screenshots: drives the INSTALLED Store build of
# Nailangs on a Windows desktop and captures the screen. Run by
# .github/workflows/screenshots.yml. Windows PowerShell 5.1 (needs UI Automation).
#
#   capture.ps1 -IdentityName <Package/Identity/Name> -Out <folder>

param(
    [Parameter(Mandatory)] [string] $IdentityName,
    [string] $Out = 'screenshots'
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing, System.Windows.Forms

Add-Type @"
using System;
using System.Runtime.InteropServices;

public static class Native
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DEVMODE
    {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
        public int dmFields, dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
        public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
        public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool EnumDisplaySettings(string dev, int mode, ref DEVMODE dm);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern int ChangeDisplaySettings(ref DEVMODE dm, int flags);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int hgt, uint flags);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string title);
    [DllImport("user32.dll")] static extern uint MapVirtualKey(uint code, uint type);
    [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint n, INPUT[] inputs, int size);
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern void mouse_event(uint flags, uint dx, uint dy, uint data, IntPtr extra);
    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);

    /// A real left-click at a screen point — the reliable way to give a window
    /// keyboard focus from a script (SetForegroundWindow is blocked by the
    /// foreground lock). This is what makes the injected characters actually land.
    public static void Click(int x, int y)
    {
        SetCursorPos(x, y);
        mouse_event(0x0002, 0, 0, 0, IntPtr.Zero);   // LEFTDOWN
        mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);   // LEFTUP
    }

    /// Title of the window that currently has focus — logged so a focus failure is
    /// obvious in the run output.
    public static string Foreground()
    {
        var sb = new System.Text.StringBuilder(256);
        GetWindowText(GetForegroundWindow(), sb, sb.Capacity);
        return sb.ToString();
    }

    public static string Modes()
    {
        var seen = new System.Collections.Generic.SortedSet<string>();
        var dm = new DEVMODE(); dm.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
        for (int i = 0; EnumDisplaySettings(null, i, ref dm); i++) seen.Add(dm.dmPelsWidth + "x" + dm.dmPelsHeight);
        return string.Join(", ", seen);
    }

    /// 0 on success (DISP_CHANGE_SUCCESSFUL).
    public static int SetResolution(int w, int h)
    {
        var dm = new DEVMODE(); dm.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
        if (!EnumDisplaySettings(null, -1, ref dm)) return -100;
        dm.dmPelsWidth = w; dm.dmPelsHeight = h;
        dm.dmFields = 0x80000 | 0x100000;           // DM_PELSWIDTH | DM_PELSHEIGHT
        return ChangeDisplaySettings(ref dm, 0);
    }

    [StructLayout(LayoutKind.Sequential)]
    struct MOUSEINPUT { public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Sequential)]
    struct KEYBDINPUT { public ushort wVk, wScan; public uint dwFlags, time; public IntPtr dwExtraInfo; }
    [StructLayout(LayoutKind.Explicit)]
    struct InputUnion { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
    [StructLayout(LayoutKind.Sequential)]
    struct INPUT { public int type; public InputUnion u; }

    /// A "physical" key event: Nailangs' keyboard hook only skips the input it
    /// injects itself, so it remaps these like real key presses.
    public static void Key(int vk, bool down)
    {
        var ki = new KEYBDINPUT { wVk = (ushort)vk, wScan = (ushort)MapVirtualKey((uint)vk, 0) };
        if (!down) ki.dwFlags |= 2;                                     // KEYEVENTF_KEYUP
        if (vk == 0xA5 || (vk >= 0x21 && vk <= 0x28)) ki.dwFlags |= 1;  // KEYEVENTF_EXTENDEDKEY
        var input = new INPUT { type = 1 };
        input.u.ki = ki;
        SendInput(1, new[] { input }, Marshal.SizeOf(typeof(INPUT)));
    }
}
"@

[Native]::SetProcessDPIAware() | Out-Null
New-Item -ItemType Directory -Force $Out | Out-Null
$UIA = [System.Windows.Automation.AutomationElement]
$Cond = [System.Windows.Automation.PropertyCondition]
$Scope = [System.Windows.Automation.TreeScope]

function Shot([string] $name) {
    Start-Sleep -Milliseconds 800
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
    $bmp.Save((Join-Path $Out "$name.png"), [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    Write-Host "::notice::saved $name.png ($($b.Width)x$($b.Height))"
}

# Annotations (::error::/::notice::) show on the run page without opening logs.
trap {
    Write-Host "::error::$($_.Exception.Message) (line $($_.InvocationInfo.ScriptLineNumber))"
    Shot 'zz-error'
    break
}

function WaitWindow([string] $title, [int] $seconds = 30) {
    for ($i = 0; $i -lt $seconds * 2; $i++) {
        $w = $UIA::RootElement.FindFirst($Scope::Children,
            (New-Object $Cond $UIA::NameProperty, $title))
        if ($w) { return $w }
        Start-Sleep -Milliseconds 500
    }
    throw "Window '$title' did not appear"
}

# The control whose subtree has a text element named $text (WPF buttons and tabs
# here have a StackPanel header, so the name sits on a child TextBlock).
function FindByText($root, [System.Windows.Automation.ControlType] $type, [string] $text) {
    $all = $root.FindAll($Scope::Descendants, (New-Object $Cond $UIA::ControlTypeProperty, $type))
    foreach ($e in $all) {
        if ($e.Current.Name -eq $text) { return $e }
        $hit = $e.FindFirst($Scope::Descendants, (New-Object $Cond $UIA::NameProperty, $text))
        if ($hit) { return $e }
    }
    throw "No $($type.ProgrammaticName) with text '$text'"
}

function Tap([int] $vk) { [Native]::Key($vk, $true); [Native]::Key($vk, $false); Start-Sleep -Milliseconds 120 }
function Tone([int] $vk) { [Native]::Key(0xA5, $true); Tap $vk; [Native]::Key(0xA5, $false); Start-Sleep -Milliseconds 120 }
function Shifted([int] $vk) { [Native]::Key(0xA0, $true); Tap $vk; [Native]::Key(0xA0, $false); Start-Sleep -Milliseconds 120 }
function Letters([string] $s) { foreach ($c in $s.ToUpper().ToCharArray()) { Tap ([int] $c) } }

# --- screen size: the Store recommends 1366x768 or larger --------------------
Write-Host "::notice::Available modes: $([Native]::Modes())"
foreach ($r in @(@(1366, 768), @(1920, 1080), @(1600, 900), @(1280, 1024))) {
    $rc = [Native]::SetResolution($r[0], $r[1])
    Write-Host "::notice::SetResolution $($r[0])x$($r[1]) -> $rc"
    if ($rc -eq 0) { break }
}
Start-Sleep -Seconds 2

# Big, readable text in Notepad for the typing shot.
$np = 'HKCU:\Software\Microsoft\Notepad'
New-Item $np -Force | Out-Null
Set-ItemProperty $np lfFaceName 'Segoe UI'
Set-ItemProperty $np iPointSize 280 -Type DWord
Set-ItemProperty $np fWrap 1 -Type DWord

# --- launch the installed Store build ----------------------------------------
$pkg = Get-AppxPackage -Name $IdentityName
if (-not $pkg) { throw "Package $IdentityName is not installed" }
Start-Process "shell:AppsFolder\$($pkg.PackageFamilyName)!Nailangs"
$main = WaitWindow 'Nailangs'
$mainHwnd = [IntPtr] $main.Current.NativeWindowHandle
$main.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern).SetWindowVisualState('Maximized')
[Native]::SetForegroundWindow($mainHwnd) | Out-Null
Start-Sleep -Seconds 2

# 1. Keyboard tab (the Store build opens on it)
Shot '01-keyboard'

# 2. Alt Gr layer: the tone keys
# "⌥ Alt Gr", spelled with [char] since Windows PowerShell reads this file as ANSI.
$altGr = $main.FindFirst($Scope::Descendants, (New-Object $Cond $UIA::NameProperty, "$([char]0x2325) Alt Gr"))
if ($altGr) {
    $altGr.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle()
    Shot '02-keyboard-altgr'
    $base = $main.FindFirst($Scope::Descendants, (New-Object $Cond $UIA::NameProperty, 'Base'))
    if ($base) { $base.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle() }
} else { Write-Host "::warning::Alt Gr toggle not found; skipping that shot" }

# 3. Reference tab
$ref = FindByText $main ([System.Windows.Automation.ControlType]::TabItem) 'Reference'
$ref.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
Shot '03-reference'

# 4. Pop-out keyboard typing into Notepad
$kbd = FindByText $main ([System.Windows.Automation.ControlType]::TabItem) 'Keyboard'
$kbd.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
Start-Sleep -Seconds 1
$pop = FindByText $main ([System.Windows.Automation.ControlType]::Button) 'Pop Out'
$pop.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
$popout = WaitWindow 'Nailangs Keyboard'
[Native]::ShowWindow($mainHwnd, 6) | Out-Null          # SW_MINIMIZE

$notepad = Start-Process notepad -PassThru
$npWin = WaitWindow 'Untitled - Notepad'
$npHwnd = [IntPtr] $npWin.Current.NativeWindowHandle
[Native]::ShowWindow($npHwnd, 3) | Out-Null            # SW_MAXIMIZE
[Native]::SetForegroundWindow($npHwnd) | Out-Null
Start-Sleep -Milliseconds 700
$script:TypingFailed = $false

# Pop-out along the bottom of the screen, leaving the typed text visible.
$scr = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$pw = [Math]::Min(820, $scr.Width - 40); $ph = [Math]::Min(360, [int]($scr.Height * 0.5))
[Native]::SetWindowPos([IntPtr] $popout.Current.NativeWindowHandle, [IntPtr]::Zero,
    [int](($scr.Width - $pw) / 2), $scr.Bottom - $ph - 10, $pw, $ph, 0x0010) | Out-Null   # SWP_NOACTIVATE
Start-Sleep -Milliseconds 500

# Give Notepad REAL keyboard focus with a physical click in its text area — the
# step the keyboard needs to actually insert characters. A scripted
# SetForegroundWindow is silently blocked by the foreground lock, which is why
# an earlier run captured an empty Notepad. Click high, clear of the pop-out.
[Native]::Click([int]($scr.Width / 2), [int]($scr.Height * 0.22))
Start-Sleep -Milliseconds 400
Write-Host "::notice::Foreground before typing: '$([Native]::Foreground())'"

# Typed through Nailangs: number-row keys are the special letters
# (6 ị, 8 ọ, 9 ụ, 0 ẹ, 4 ƙ); Alt Gr+O / Alt Gr+I add an acute / grave tone.
Tap 0x30; Tap 0x20                                     # ẹ
Letters 'ka'; Tone 0x4F                                # ká
Letters 'a'; Tone 0x49                                 # à
Letters 'b'; Tap 0x38; Tone 0x49                       # bọ̀
Tap 0x0D
Tap 0x39; Letters 'b'; Tap 0x38; Letters 'ch'; Tap 0x36; Tap 0x20   # ụbọchị
Tap 0x38; Letters 'ma'                                 # ọma
Tap 0x0D
Tap 0x34; Letters 'asar najeriya'                     # ƙasar najeriya (Shift+n is ';' on this layout)
Start-Sleep -Milliseconds 400
Shot '04-popout-typing'

# --- Read the text back and ASSERT it actually typed -------------------------
# Select-all + copy. Ctrl held = a real shortcut, so Nailangs passes it through.
[Native]::Key(0xA2, $true); Tap 0x41; [Native]::Key(0xA2, $false)   # Ctrl+A
Start-Sleep -Milliseconds 150
[Native]::Key(0xA2, $true); Tap 0x43; [Native]::Key(0xA2, $false)   # Ctrl+C
Start-Sleep -Milliseconds 400
$typed = ''
try { $typed = (Get-Clipboard -Raw) } catch { }
if ($null -eq $typed) { $typed = '' }
$typed = $typed.Trim()
$codes = -join ($typed.ToCharArray() | ForEach-Object { 'U+{0:X4} ' -f [int]$_ })
Write-Host "::notice::Notepad received ($($typed.Length) chars): $typed"
Write-Host "::notice::Code points: $codes"

# Dump the app's own input trace. A packaged app redirects LocalAppData to its
# own LocalCache/LocalState, so search the whole package folder for it.
Write-Host "::group::nailangs-trace.log"
$pkgRoot = "$env:LOCALAPPDATA\Packages\$($pkg.PackageFamilyName)"
$traceFile = Get-ChildItem -Path $pkgRoot -Recurse -Filter 'nailangs-trace.log' -ErrorAction SilentlyContinue |
    Select-Object -First 1
if ($traceFile) {
    Write-Host "trace: $($traceFile.FullName)"
    Get-Content $traceFile.FullName | ForEach-Object { Write-Host $_ }
} else {
    Write-Host "no nailangs-trace.log under $pkgRoot"
    Get-ChildItem -Path $pkgRoot -Recurse -ErrorAction SilentlyContinue |
        Where-Object { -not $_.PSIsContainer } | Select-Object -First 40 |
        ForEach-Object { Write-Host "  file: $($_.FullName)" }
}
Write-Host "::endgroup::"

# ẹ ọ ụ ị ƙ — the special letters the sequence must produce (built by code point
# so this file stays plain ASCII).
$expect = @([char]0x1EB9, [char]0x1ECD, [char]0x1EE5, [char]0x1ECB, [char]0x0199)
$hits = ($expect | Where-Object { $typed.Contains([string]$_) }).Count
if ($typed.Length -eq 0) {
    Write-Host "::error::TYPING FAILED - nothing was inserted into Notepad. The keyboard is not typing."
    Shot 'zz-typing-empty'
    $script:TypingFailed = $true
} elseif ($hits -lt 3) {
    Write-Host "::error::TYPING WRONG - only $hits/5 Nailangs special letters present."
    $script:TypingFailed = $true
} else {
    Write-Host "::notice::TYPING OK - $hits/5 Nailangs special letters present."
}

# Tones must actually compose: Alt Gr + a tone key after a letter (ka + acute ->
# ka, a + grave -> a). Check the precomposed accented vowels are present, so a
# tone regression fails CI instead of slipping through.
$tones = @([char]0x00E1, [char]0x00E0)   # a-acute, a-grave
$thit = ($tones | Where-Object { $typed.Contains([string]$_) }).Count
if ($typed.Length -gt 0 -and $thit -lt 2) {
    Write-Host "::error::TONES FAILED - accented vowels missing ($thit/2); Alt Gr tone compose is broken."
    $script:TypingFailed = $true
} elseif ($thit -ge 2) {
    Write-Host "::notice::TONES OK - accented vowels present."
}

# --- Minimize to the movable pill, then click it to restore ------------------
try {
    $minBtn = $popout.FindFirst($Scope::Descendants, (New-Object $Cond $UIA::NameProperty, 'Minimize'))
    if ($minBtn) {
        $minBtn.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
        Start-Sleep -Milliseconds 900
        Shot '05-minimized-overlay'        # the small movable "Nailangs" pill
        $pill = $UIA::RootElement.FindFirst($Scope::Descendants,
            (New-Object $Cond $UIA::NameProperty, 'Nailangs keyboard'))
        if ($pill) {
            $r = $pill.Current.BoundingRectangle
            [Native]::Click([int]($r.X + $r.Width / 2), [int]($r.Y + $r.Height / 2))
        } else {
            Write-Host "::warning::overlay pill not found in UIA; clicking its default corner"
            [Native]::Click($scr.Right - 86, $scr.Bottom - 46)
        }
        Start-Sleep -Milliseconds 900
        Shot '06-restored-keyboard'        # click the pill -> keyboard is back
    } else {
        Write-Host "::warning::Minimize button not found; skipping overlay shots"
    }
} catch {
    Write-Host "::warning::overlay flow error: $($_.Exception.Message)"
}

Get-Process Nailangs -ErrorAction SilentlyContinue | Stop-Process -Force
$notepad | Stop-Process -Force -ErrorAction SilentlyContinue

if ($script:TypingFailed) {
    Write-Host "::error::Keyboard typing test did not pass."
    exit 1
}
Write-Host "::notice::All checks passed."
