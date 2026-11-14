using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;

internal sealed class LightingState
{
    internal byte[] Colors;
    internal byte Enabled;
    internal byte Brightness;
    internal byte Effect;

    internal bool EqualsState(LightingState other)
    {
        return Enabled == other.Enabled && Brightness == other.Brightness &&
               Effect == other.Effect && Colors.SequenceEqual(other.Colors);
    }
}

// PKRG v1/v2 common operations; each 32-byte VIA payload has a zero report ID.
internal sealed class PkrgClient : IDisposable
{
    private readonly Stream stream;
    internal bool Faulted { get; private set; }

    internal PkrgClient(Stream stream) { this.stream = stream; }
    public void Dispose() { stream.Dispose(); }

    private InvalidDataException BadResponse(string message)
    {
        Faulted = true;
        return new InvalidDataException(message);
    }

    private async Task<byte[]> Exchange(byte[] payload)
    {
        if (Faulted) throw new IOException("The HID connection is out of sync.");
        byte[] output = new byte[33];
        byte[] input = new byte[33];
        Buffer.BlockCopy(payload, 0, output, 1, 32);
        try
        {
            using (var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(3)))
            {
                await stream.WriteAsync(output, 0, output.Length, timeout.Token);
                int count = await stream.ReadAsync(input, 0, input.Length, timeout.Token);
                if (count != input.Length || input[0] != 0 || input[1] != payload[0] ||
                    input[2] != payload[1] || input[3] != payload[2])
                    throw new InvalidDataException("Unexpected HID report or response header.");
            }
        }
        catch (Exception)
        {
            Faulted = true;
            throw;
        }
        byte[] response = new byte[32];
        Buffer.BlockCopy(input, 1, response, 0, 32);
        if (payload[1] == 0x7F && response[3] != 0)
            throw new InvalidOperationException("Firmware rejected the PKRG request: status " + response[3]);
        return response;
    }

    private static byte[] Request(byte command, byte channel, byte operation)
    {
        byte[] payload = new byte[32];
        payload[0] = command;
        payload[1] = channel;
        payload[2] = operation;
        return payload;
    }

    internal async Task CheckCapabilities()
    {
        byte[] r = await Exchange(Request(8, 0x7F, 0));
        if (r[4] != 'P' || r[5] != 'K' || r[6] != 'R' || r[7] != 'G' ||
            (r[8] != 1 && r[8] != 2) || r[9] != 92 || r[10] != 8 || r[11] > 1 ||
            (r[8] == 2 && (r[12] != 9 || r[13] != 11)))
            throw BadResponse("The device does not report compatible PKRG capabilities.");
        Console.WriteLine("PKRG v" + r[8] + ", 92 LED slots.");
    }

    internal async Task<LightingState> Capture()
    {
        var state = new LightingState();
        state.Colors = await ReadFrame();
        byte[] mode = await Exchange(Request(8, 0x7F, 1));
        byte[] brightness = await Exchange(Request(8, 3, 1));
        byte[] effect = await Exchange(Request(8, 3, 2));
        if (mode[4] > 1 || brightness[3] > 9 || effect[3] > 18)
            throw BadResponse("The keyboard returned an invalid lighting state.");
        state.Enabled = mode[4];
        state.Brightness = brightness[3];
        state.Effect = effect[3];
        return state;
    }

    internal async Task SetMode(byte enabled)
    {
        byte[] request = Request(7, 0x7F, 1);
        request[4] = enabled;
        byte[] response = await Exchange(request);
        if (response[4] != enabled) throw BadResponse("Mode acknowledgement did not match.");
    }

    internal async Task SetOem(byte setting, byte value)
    {
        byte[] request = Request(7, 3, setting);
        request[3] = value;
        byte[] response = await Exchange(request);
        if (response[3] != value) throw BadResponse("Lighting acknowledgement did not match.");
    }

    internal async Task<byte[]> ReadFrame()
    {
        byte[] colors = new byte[92 * 3];
        for (int start = 0; start < 92; start += 8)
        {
            int count = Math.Min(8, 92 - start);
            byte[] request = Request(8, 0x7F, 2);
            request[4] = (byte)start;
            request[5] = (byte)count;
            byte[] response = await Exchange(request);
            if (response[4] != start || response[5] != count)
                throw BadResponse("LED read response range did not match.");
            Buffer.BlockCopy(response, 6, colors, start * 3, count * 3);
        }
        return colors;
    }

    internal async Task WriteFrame(byte[] colors)
    {
        if (colors.Length != 92 * 3) throw new ArgumentException("Expected 92 RGB colors.");
        for (int start = 0; start < 92; start += 8)
        {
            int count = Math.Min(8, 92 - start);
            byte[] chunk = new byte[count * 3];
            Buffer.BlockCopy(colors, start * 3, chunk, 0, chunk.Length);
            await WriteRange(start, chunk);
        }
    }

    internal async Task WriteRange(int start, byte[] colors)
    {
        int count = colors.Length / 3;
        if (colors.Length % 3 != 0 || count < 1 || count > 8 || start < 0 || start + count > 92)
            throw new ArgumentException("Invalid LED range.");
        byte[] request = Request(7, 0x7F, 2);
        request[4] = (byte)start;
        request[5] = (byte)count;
        Buffer.BlockCopy(colors, 0, request, 6, colors.Length);
        byte[] response = await Exchange(request);
        if (response[4] != start || response[5] != count ||
            !response.Skip(6).Take(colors.Length).SequenceEqual(colors))
            throw BadResponse("LED write acknowledgement did not match.");
    }
}
