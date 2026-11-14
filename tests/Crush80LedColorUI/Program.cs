using System;
using System.Drawing;
using System.Threading.Tasks;
using System.Windows.Forms;

internal static class Program
{
    [STAThread]
    private static void Main()
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Application.Run(new ColorTestForm());
    }
}

internal sealed class ColorTestForm : Form
{
    private readonly NumericUpDown led = Number(91, 13);
    private readonly NumericUpDown red = Number(255, 255);
    private readonly NumericUpDown green = Number(255, 0);
    private readonly NumericUpDown blue = Number(255, 0);
    private readonly TrackBar brightness = new TrackBar { Minimum = 0, Maximum = 9, Value = 9, Width = 190, TickFrequency = 1 };
    private readonly Label brightnessValue = new Label { AutoSize = true, Text = "9 / 9", Margin = new Padding(4, 10, 4, 0) };
    private readonly Panel preview = new Panel { Width = 38, Height = 26, BorderStyle = BorderStyle.FixedSingle, Margin = new Padding(6, 3, 6, 3) };
    private readonly Label colorValue = new Label { AutoSize = true, Margin = new Padding(4, 8, 4, 0) };
    private readonly Label status = new Label { AutoSize = true, MaximumSize = new Size(510, 0), Text = "尚未连接。应用后只点亮选中的灯。" };
    private readonly Button choose = new Button { Text = "选择颜色", AutoSize = true };
    private readonly Button apply = new Button { Text = "应用", AutoSize = true };
    private readonly Button close = new Button { Text = "恢复并退出", AutoSize = true };
    private LightingSession session;
    private bool busy;
    private bool closingRequested;
    private bool finishingClose;
    private bool canClose;

    internal ColorTestForm()
    {
        Text = "Crush 80 单键颜色测试";
        AutoScaleMode = AutoScaleMode.Font;
        AutoSize = true;
        AutoSizeMode = AutoSizeMode.GrowAndShrink;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;

        var layout = new TableLayoutPanel { AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, Padding = new Padding(16), ColumnCount = 2, RowCount = 6 };
        layout.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        layout.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        for (int i = 0; i < 6; i++) layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));

        AddRow(layout, 0, "灯位", Row(led, new Label { AutoSize = true, Text = "13 = AudioMute（已验证）", Margin = new Padding(8, 7, 4, 0) }));
        AddRow(layout, 1, "颜色", Row(choose, preview, colorValue));
        AddRow(layout, 2, "RGB 数值", Row(new Label { Text = "R", AutoSize = true, Margin = new Padding(4, 7, 2, 0) }, red,
            new Label { Text = "G", AutoSize = true, Margin = new Padding(8, 7, 2, 0) }, green,
            new Label { Text = "B", AutoSize = true, Margin = new Padding(8, 7, 2, 0) }, blue));
        AddRow(layout, 3, "亮度", Row(brightness, brightnessValue));
        AddRow(layout, 4, "", Row(apply, close));
        AddRow(layout, 5, "状态", status);
        Controls.Add(layout);
        AcceptButton = apply;

        red.ValueChanged += UpdateColor;
        green.ValueChanged += UpdateColor;
        blue.ValueChanged += UpdateColor;
        brightness.ValueChanged += (sender, e) => { brightnessValue.Text = brightness.Value + " / 9"; };
        choose.Click += ChooseColor;
        apply.Click += ApplyColor;
        close.Click += (sender, e) => Close();
        FormClosing += RequestClose;
        UpdateColor(null, EventArgs.Empty);
    }

    private static NumericUpDown Number(int maximum, int value)
    {
        return new NumericUpDown { Minimum = 0, Maximum = maximum, Value = value, Width = 62 };
    }

    private static FlowLayoutPanel Row(params Control[] controls)
    {
        var row = new FlowLayoutPanel { AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, WrapContents = false, Margin = new Padding(0, 3, 0, 3) };
        row.Controls.AddRange(controls);
        return row;
    }

    private static void AddRow(TableLayoutPanel layout, int row, string title, Control contents)
    {
        layout.Controls.Add(new Label { Text = title, AutoSize = true, Margin = new Padding(3, 10, 12, 3) }, 0, row);
        layout.Controls.Add(contents, 1, row);
    }

    private Color SelectedColor()
    {
        return Color.FromArgb((int)red.Value, (int)green.Value, (int)blue.Value);
    }

    private void UpdateColor(object sender, EventArgs e)
    {
        Color color = SelectedColor();
        preview.BackColor = color;
        colorValue.Text = string.Format("#{0:X2}{1:X2}{2:X2}", color.R, color.G, color.B);
    }

    private void ChooseColor(object sender, EventArgs e)
    {
        using (var dialog = new ColorDialog { Color = SelectedColor(), FullOpen = true, AnyColor = true })
        {
            if (dialog.ShowDialog(this) != DialogResult.OK) return;
            red.Value = dialog.Color.R;
            green.Value = dialog.Color.G;
            blue.Value = dialog.Color.B;
        }
    }

    private void SetControlsEnabled(bool enabled)
    {
        led.Enabled = red.Enabled = green.Enabled = blue.Enabled = enabled;
        brightness.Enabled = choose.Enabled = apply.Enabled = enabled;
    }

    private async void ApplyColor(object sender, EventArgs e)
    {
        if (busy || closingRequested) return;
        int selectedLed = (int)led.Value;
        Color color = SelectedColor();
        byte selectedBrightness = (byte)brightness.Value;
        busy = true;
        SetControlsEnabled(false);
        try
        {
            if (session == null)
            {
                status.Text = "正在连接键盘并保存原灯光……";
                string path = WindowsHid.FindPath();
                session = new LightingSession(new PkrgClient(WindowsHid.Open(path)));
                await session.Begin();
            }
            if (closingRequested) return;
            status.Text = "正在写入颜色……";
            await session.Apply(selectedLed, color.R, color.G, color.B, selectedBrightness);
            status.Text = string.Format("灯位 {0} 已应用 RGB({1}, {2}, {3})，亮度 {4}。", selectedLed, color.R, color.G, color.B, selectedBrightness);
        }
        catch (Exception error)
        {
            string message = "测试失败：" + error.Message;
            try { await ReleaseSession(); }
            catch (Exception restoreError) { message += "\n\n恢复灯光失败：" + restoreError.Message; }
            status.Text = "测试失败，请检查连接和其他灯光软件。";
            MessageBox.Show(this, message, "Crush 80", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
        finally
        {
            busy = false;
            if (closingRequested) await FinishClose();
            else SetControlsEnabled(true);
        }
    }

    private async Task ReleaseSession()
    {
        LightingSession current = session;
        session = null;
        if (current == null) return;
        try { await current.Restore(); }
        finally { current.Dispose(); }
    }

    private async void RequestClose(object sender, FormClosingEventArgs e)
    {
        if (canClose) return;
        e.Cancel = true;
        if (closingRequested) return;
        closingRequested = true;
        SetControlsEnabled(false);
        if (!busy) await FinishClose();
    }

    private async Task FinishClose()
    {
        if (finishingClose) return;
        finishingClose = true;
        close.Enabled = false;
        status.Text = "正在恢复原灯光……";
        try { await ReleaseSession(); }
        catch (Exception error)
        {
            MessageBox.Show(this, "恢复灯光失败：" + error.Message, "Crush 80", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
        finally
        {
            canClose = true;
            BeginInvoke(new Action(Close));
        }
    }
}
