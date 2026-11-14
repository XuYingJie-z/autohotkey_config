using System;
using System.IO;
using System.Threading.Tasks;

// Owns one lighting snapshot while the test window is active.
internal sealed class LightingSession : IDisposable
{
    private readonly PkrgClient device;
    private LightingState original;
    private bool changed;
    private int previousLed = -1;

    internal LightingSession(PkrgClient device) { this.device = device; }

    internal async Task Begin()
    {
        await device.CheckCapabilities();
        original = await device.Capture();

        // ponytail: blank the global brightness while changing effects to avoid a visible flash.
        changed = true;
        await device.SetOem(1, 0);
        await device.SetMode(0);
        await device.WriteFrame(new byte[92 * 3]);
        await device.SetOem(2, 6);
        await device.SetMode(1);
    }

    internal async Task Apply(int led, byte red, byte green, byte blue, byte brightness)
    {
        if (led < 0 || led >= 92 || brightness > 9)
            throw new ArgumentOutOfRangeException("LED index or brightness is out of range.");
        if (!changed) throw new InvalidOperationException("The lighting session has not started.");

        if (previousLed >= 0 && previousLed != led)
            await device.WriteRange(previousLed, new byte[] { 0, 0, 0 });
        byte[] color = { red, green, blue };
        await device.WriteRange(led, color);
        previousLed = led;
        await device.SetOem(1, brightness);

        byte[] actual = await device.ReadFrame();
        for (int i = 0; i < actual.Length; i++)
        {
            byte expected = i >= led * 3 && i < led * 3 + 3 ? color[i - led * 3] : (byte)0;
            if (actual[i] != expected)
                throw new InvalidDataException("键盘返回的颜色与请求不一致。");
        }
    }

    internal async Task Restore()
    {
        if (!changed) return;
        if (device.Faulted)
            throw new IOException("HID 通信已失去同步，无法安全地自动恢复灯光。");
        await device.SetOem(1, 0);
        await device.SetMode(0);
        await device.WriteFrame(original.Colors);
        await device.SetOem(2, original.Effect);
        await device.SetMode(original.Enabled);
        await device.SetOem(1, original.Brightness);
        if (!original.EqualsState(await device.Capture()))
            throw new InvalidDataException("恢复后的灯光状态与测试前不一致。");
        changed = false;
    }

    public void Dispose() { device.Dispose(); }
}
