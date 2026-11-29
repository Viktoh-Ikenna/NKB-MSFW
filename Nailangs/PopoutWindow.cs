using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;

namespace Nailangs;

/// Always-on-top floating keyboard. WS_EX_NOACTIVATE keeps typing focus in the
/// app you're using, so clicking keys inserts characters there (not here). It is
/// freely resizable — drag any edge to shrink it as small as you like — and a
/// Minimize button tucks it away to a small movable "Nailangs" pill
/// ([OverlayWindow]) that brings it back when clicked.
public sealed class PopoutWindow : Window
{
    private const int GWL_EXSTYLE = -20;
    private const int WS_EX_NOACTIVATE = 0x08000000;
    private const int WS_EX_TOOLWINDOW = 0x00000080;

    [DllImport("user32.dll")] private static extern int GetWindowLong(IntPtr hWnd, int nIndex);
    [DllImport("user32.dll")] private static extern int SetWindowLong(IntPtr hWnd, int nIndex, int dwNewLong);

    public PopoutWindow()
    {
        Title = "Nailangs Keyboard";
        Topmost = true;
        ShowActivated = false;
        ShowInTaskbar = false;
        WindowStyle = WindowStyle.ToolWindow;
        ResizeMode = ResizeMode.CanResizeWithGrip;
        // Smaller by default, and resizable down to a compact size so it never has
        // to hog the screen. The keyboard scales to whatever size it is given.
        Width = 760;
        Height = 380;
        MinWidth = 240;
        MinHeight = 150;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        Background = SystemColors.WindowBrush;
        Content = BuildContent();
        SourceInitialized += (_, _) => ApplyNoActivate();
        StateChanged += (_, _) =>
        {
            // The native chrome has no minimize box, but guard anyway: route any
            // minimize into our pill-overlay so the window never vanishes with no
            // way back.
            if (WindowState == WindowState.Minimized) MinimizeToOverlay();
        };
    }

    private UIElement BuildContent()
    {
        var dock = new DockPanel { LastChildFill = true };

        // Slim bar carrying the Minimize control (ToolWindow chrome has none).
        var bar = new DockPanel { Height = 30, Background = SystemColors.ControlBrush, LastChildFill = true };
        var minimize = new Button
        {
            Content = "",                       // Segoe Fluent "minimize" glyph
            FontFamily = new FontFamily("Segoe Fluent Icons, Segoe MDL2 Assets"),
            FontSize = 10,
            Width = 40,
            Padding = new Thickness(0),
            Background = Brushes.Transparent,
            BorderThickness = new Thickness(0),
            Cursor = Cursors.Hand,
            ToolTip = "Minimize to a small Nailangs pill you can move anywhere; click the pill to bring the keyboard back."
        };
        AutomationProperties.SetName(minimize, "Minimize");   // so UI tests can find it
        minimize.Click += (_, _) => MinimizeToOverlay();
        DockPanel.SetDock(minimize, Dock.Right);
        bar.Children.Add(minimize);
        var title = new TextBlock
        {
            Text = "Nailangs Keyboard",
            VerticalAlignment = VerticalAlignment.Center,
            Margin = new Thickness(10, 0, 0, 0),
            FontSize = 12,
            Foreground = SystemColors.GrayTextBrush
        };
        bar.Children.Add(title);
        DockPanel.SetDock(bar, Dock.Top);
        dock.Children.Add(bar);

        dock.Children.Add(new KeyboardControl(interactive: true, showsPopOutButton: false));
        return dock;
    }

    public void MinimizeToOverlay()
    {
        Hide();
        FloatingKeyboard.ShowOverlay();
    }

    private void ApplyNoActivate()
    {
        var h = new WindowInteropHelper(this).Handle;
        int ex = GetWindowLong(h, GWL_EXSTYLE);
        SetWindowLong(h, GWL_EXSTYLE, ex | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW);
    }
}

/// The small, movable "Nailangs" pill shown while the pop-out keyboard is
/// minimized. It is always on top, never takes focus, can be dragged anywhere on
/// screen, and brings the keyboard back when clicked. It has no close button —
/// while the keyboard session is open the pill is how you get back to it.
public sealed class OverlayWindow : Window
{
    public event Action? Restore;

    // Remember where the user parked it, across minimize/restore cycles.
    private static double? _lastLeft, _lastTop;

    private const int GWL_EXSTYLE = -20;
    private const int WS_EX_NOACTIVATE = 0x08000000;
    private const int WS_EX_TOOLWINDOW = 0x00000080;
    [DllImport("user32.dll")] private static extern int GetWindowLong(IntPtr hWnd, int nIndex);
    [DllImport("user32.dll")] private static extern int SetWindowLong(IntPtr hWnd, int nIndex, int dwNewLong);

    public OverlayWindow()
    {
        WindowStyle = WindowStyle.None;
        AllowsTransparency = true;
        Background = Brushes.Transparent;
        Topmost = true;
        ShowActivated = false;
        ShowInTaskbar = false;
        ResizeMode = ResizeMode.NoResize;
        SizeToContent = SizeToContent.WidthAndHeight;

        var row = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        try
        {
            row.Children.Add(new Image
            {
                Source = KeyboardControl.BrandImage("nailangs-mark.png"),
                Width = 22, Height = 22, Margin = new Thickness(0, 0, 8, 0),
                VerticalAlignment = VerticalAlignment.Center
            });
        }
        catch { /* mark missing: text alone is fine */ }
        row.Children.Add(new TextBlock
        {
            Text = "Nailangs",
            Foreground = Brushes.White,
            FontWeight = FontWeights.SemiBold,
            FontSize = 13,
            VerticalAlignment = VerticalAlignment.Center
        });

        var pill = new Border
        {
            Background = Brand.GreenGradient(),
            CornerRadius = new CornerRadius(20),
            Padding = new Thickness(14, 8, 16, 8),
            Child = row,
            Cursor = Cursors.Hand,
            Effect = new System.Windows.Media.Effects.DropShadowEffect { BlurRadius = 14, ShadowDepth = 2, Opacity = 0.35 }
        };
        AutomationProperties.SetName(pill, "Nailangs keyboard");
        Content = pill;

        SourceInitialized += (_, _) => ApplyNoActivate();
        Loaded += (_, _) => PlaceDefault();
        MouseLeftButtonDown += OnPress;
    }

    private void OnPress(object sender, MouseButtonEventArgs e)
    {
        // Tell a drag from a click: start a move, then measure how far it went.
        double startLeft = Left, startTop = Top;
        try { DragMove(); } catch { /* not draggable right now */ }
        _lastLeft = Left; _lastTop = Top;
        if (Math.Abs(Left - startLeft) + Math.Abs(Top - startTop) < 4)
            Restore?.Invoke();        // a click, not a drag → bring the keyboard back
    }

    private void PlaceDefault()
    {
        var wa = SystemParameters.WorkArea;
        Left = _lastLeft ?? (wa.Right - ActualWidth - 24);
        Top = _lastTop ?? (wa.Bottom - ActualHeight - 24);
    }

    private void ApplyNoActivate()
    {
        var h = new WindowInteropHelper(this).Handle;
        int ex = GetWindowLong(h, GWL_EXSTYLE);
        SetWindowLong(h, GWL_EXSTYLE, ex | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW);
    }
}

/// Manages the single pop-out keyboard window (and its minimized pill), so the
/// user can keep the Nailangs layout handy while typing in another app.
public static class FloatingKeyboard
{
    private static PopoutWindow? _window;
    private static OverlayWindow? _overlay;

    /// Drives button labels in the UI; stays in sync as the window opens/closes.
    public static bool IsOpen => _window != null;
    public static event Action? Changed;

    public static void Toggle()
    {
        if (IsOpen) Close(); else Show();
    }

    public static void Show()
    {
        CloseOverlay();
        if (_window != null) { _window.Show(); _window.WindowState = WindowState.Normal; return; }
        _window = new PopoutWindow();
        _window.Closed += (_, _) => { _window = null; CloseOverlay(); Changed?.Invoke(); };
        _window.Show();
        Changed?.Invoke();
    }

    /// Show the movable pill (called when the keyboard is minimized).
    public static void ShowOverlay()
    {
        if (_window == null) return;
        if (_overlay == null)
        {
            _overlay = new OverlayWindow();
            _overlay.Restore += () => Show();   // click the pill → keyboard returns
        }
        _overlay.Show();
    }

    private static void CloseOverlay()
    {
        _overlay?.Close();
        _overlay = null;
    }

    public static void Close()
    {
        CloseOverlay();
        _window?.Close();
    }
}
