using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Automation.Peers;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using Border = System.Windows.Controls.Border;
using Brush = System.Windows.Media.Brush;
using Color = System.Windows.Media.Color;

namespace VoiceInput.UI;

/// <summary>
/// Frameless non-activating floating capsule HUD with multi-monitor target-window placement (I4-WIN-P2-01),
/// elapsed recording timer (I3-PAR-P3-08), GPU ScaleTransform waveform honoring ClientAreaAnimation (I5-MOTION-P2-03),
/// and UIA live-region announcements (I2-WIN-P2-04).
/// </summary>
public partial class FloatingHudWindow : Window
{
    private const int GWL_EXSTYLE = -20;
    private const int WS_EX_NOACTIVATE = 0x08000000;
    private const int WS_EX_TOOLWINDOW = 0x00000080;

    [DllImport("user32.dll")]
    private static extern int GetWindowLong(IntPtr hwnd, int index);

    [DllImport("user32.dll")]
    private static extern int SetWindowLong(IntPtr hwnd, int index, int newStyle);

    private static readonly double[] BarWeights = { 0.5, 0.8, 1.0, 0.75, 0.55 };
    private readonly Border[] _bars;
    private readonly ScaleTransform[] _scales;
    private readonly DispatcherTimer _waveTimer;
    private readonly Random _rng = new();

    private double _targetRms;
    private double _smoothed;
    private bool _refiningMode;
    private double _phase;
    private DateTime _recordingStartUtc;
    private long _statusGeneration;

    private static readonly Brush RedBrush = CreateFrozen(229, 72, 77);
    private static readonly Brush GreenBrush = CreateFrozen(78, 214, 138);
    private static readonly Brush OrangeBrush = CreateFrozen(242, 160, 84);
    private static readonly Brush GoldBrightBrush = CreateFrozen(231, 201, 131);
    private static readonly Brush GoldMutedBrush = CreateFrozen(198, 154, 75);
    private static readonly Brush IvoryBrush = CreateFrozen(243, 237, 224);

    private static SolidColorBrush CreateFrozen(byte r, byte g, byte b)
    {
        var brush = new SolidColorBrush(Color.FromRgb(r, g, b));
        brush.Freeze();
        return brush;
    }

    public FloatingHudWindow()
    {
        InitializeComponent();
        _bars = new[] { Bar0, Bar1, Bar2, Bar3, Bar4 };
        _scales = new[] { Scale0, Scale1, Scale2, Scale3, Scale4 };
        _waveTimer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(33) };
        _waveTimer.Tick += (_, _) => TickWave();
        SourceInitialized += (_, _) => ApplyNoActivateStyle();
    }

    private void ApplyNoActivateStyle()
    {
        var hwnd = new WindowInteropHelper(this).Handle;
        int exStyle = GetWindowLong(hwnd, GWL_EXSTYLE);
        SetWindowLong(hwnd, GWL_EXSTYLE, exStyle | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW);
    }

    public void ShowRecording(string placeholder = "Listening…", IntPtr targetWindow = default)
    {
        Dispatcher.Invoke(() =>
        {
            _statusGeneration++;
            _refiningMode = false;
            _targetRms = 0;
            _smoothed = 0;
            _recordingStartUtc = DateTime.UtcNow;
            StatusDot.Fill = RedBrush;
            StatusText.Text = placeholder;
            StatusText.Foreground = IvoryBrush;
            TimerText.Text = "00:00";
            TimerText.Visibility = Visibility.Visible;
            SetBarBrush(GoldBrightBrush);
            SetStaticBarScale(0.24);
            Show();
            PositionBottomCenter(targetWindow);
            RaiseLiveRegionChanged();
            _waveTimer.Start();
        });
    }

    public void UpdateAudioLevel(double level)
    {
        _targetRms = Math.Clamp(level, 0.0, 1.0);
    }

    public void ShowProcessing(string message, IntPtr targetWindow = default)
    {
        Dispatcher.Invoke(() =>
        {
            _statusGeneration++;
            _refiningMode = true;
            StatusDot.Fill = GoldBrightBrush;
            StatusText.Text = message;
            StatusText.Foreground = GoldBrightBrush;
            TimerText.Visibility = Visibility.Collapsed;
            SetBarBrush(GoldMutedBrush);
            PositionBottomCenter(targetWindow);
            RaiseLiveRegionChanged();
        });
    }

    public void ShowTemporaryStatus(string message, bool isSuccess, IntPtr targetWindow = default)
    {
        Dispatcher.Invoke(async () =>
        {
            long gen = ++_statusGeneration;
            _waveTimer.Stop();
            SetStaticBarScale(0.22);
            var brush = isSuccess ? GreenBrush : OrangeBrush;
            StatusDot.Fill = brush;
            StatusText.Text = message;
            StatusText.Foreground = brush;
            TimerText.Visibility = Visibility.Collapsed;
            if (!IsVisible) Show();
            PositionBottomCenter(targetWindow);
            RaiseLiveRegionChanged();
            await Task.Delay(isSuccess ? 2500 : 3200);
            if (_statusGeneration == gen) Hide();
        });
    }

    public void HideHud()
    {
        Dispatcher.Invoke(() =>
        {
            _statusGeneration++;
            _waveTimer.Stop();
            Hide();
        });
    }

    private void TickWave()
    {
        // Update elapsed mm:ss timer during recording
        if (!_refiningMode && TimerText.Visibility == Visibility.Visible)
        {
            var elapsed = DateTime.UtcNow - _recordingStartUtc;
            int totalSec = Math.Max(0, (int)elapsed.TotalSeconds);
            TimerText.Text = $"{totalSec / 60:00}:{totalSec % 60:00}";
        }

        // Respect Windows Reduce Motion / ClientAreaAnimation preference (I5-MOTION-P2-03)
        if (!SystemParameters.ClientAreaAnimation)
        {
            SetStaticBarScale(_refiningMode ? 0.45 : Math.Clamp(0.24 + _targetRms * 0.55, 0.22, 0.85));
            return;
        }

        if (_refiningMode)
        {
            _phase += 0.16;
            for (int i = 0; i < _scales.Length; i++)
            {
                double w = 0.5 + 0.5 * Math.Sin(_phase - i * 0.65);
                _scales[i].ScaleY = 0.22 + w * 0.45;
            }
            return;
        }

        double alpha = _targetRms > _smoothed ? 0.40 : 0.15;
        _smoothed += (_targetRms - _smoothed) * alpha;
        for (int i = 0; i < _scales.Length; i++)
        {
            double jitter = (_rng.NextDouble() * 0.08) - 0.04;
            double level = Math.Clamp(_smoothed * BarWeights[i] + jitter, 0.0, 1.0);
            _scales[i].ScaleY = 0.20 + level * 0.80;
        }
    }

    private void SetStaticBarScale(double scaleY)
    {
        foreach (var s in _scales) s.ScaleY = scaleY;
    }

    private void SetBarBrush(Brush brush)
    {
        foreach (var bar in _bars) bar.Background = brush;
    }

    private void RaiseLiveRegionChanged()
    {
        try
        {
            var peer = UIElementAutomationPeer.FromElement(StatusText);
            peer?.RaiseAutomationEvent(AutomationEvents.LiveRegionChanged);
        }
        catch { }
    }

    /// Positions capsule on the monitor containing the target foreground window (I4-WIN-P2-01), with DPI scaling.
    private void PositionBottomCenter(IntPtr targetWindow)
    {
        UpdateLayout();
        Rect workArea = SystemParameters.WorkArea;
        try
        {
            if (targetWindow != IntPtr.Zero)
            {
                var screen = System.Windows.Forms.Screen.FromHandle(targetWindow);
                var wa = screen.WorkingArea;
                var source = PresentationSource.FromVisual(this);
                if (source?.CompositionTarget != null)
                {
                    var m = source.CompositionTarget.TransformFromDevice;
                    var topLeft = m.Transform(new System.Windows.Point(wa.Left, wa.Top));
                    var botRight = m.Transform(new System.Windows.Point(wa.Right, wa.Bottom));
                    workArea = new Rect(topLeft, botRight);
                }
                else
                {
                    workArea = new Rect(wa.Left, wa.Top, wa.Width, wa.Height);
                }
            }
        }
        catch { }

        double width = ActualWidth > 0 ? ActualWidth : 240;
        Left = workArea.Left + (workArea.Width - width) / 2.0;
        Top = workArea.Bottom - Height - 56;
    }
}
