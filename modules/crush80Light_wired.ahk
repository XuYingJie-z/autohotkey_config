; Crush80 单键 RGB 配置。颜色格式为 0xRRGGBB，0x000000 表示关闭。
Crush80Config := {
    HidPid: "5055",
    ImeEnglishColor: 0xFF8000,
    ImeChineseColor: 0x000000,
    ImeBrightness: 5,
    CapsOnColor: 0xFF0000,
    CapsOffColor: 0x000000,
    CapsBrightness: 6
}

Crush80State := {
    Handle: -1,
    Ready: false,
    Faulted: false,
    Changed: false,
    Original: 0,
    ImeColor: -1,
    CapsColor: -1,
    Suspended: false,
    ResumeAttempts: 0
}

; PBT_APMSUSPEND / PBT_APMRESUMESUSPEND / PBT_APMRESUMEAUTOMATIC。
; 两种唤醒通知均触发延迟重连，间隔较近时合并为一次。
OnMessage(0x218, Crush80PowerBroadcast)

Crush80PowerBroadcast(wParam, lParam, msg, hwnd) {
    global Crush80State
    if wParam = 0x4 {
        Crush80State.Suspended := true
        SetTimer(Crush80ResumeAttempt, 0)
    } else if wParam = 0x7 || wParam = 0x12 {
        Crush80State.Suspended := true
        Crush80State.ResumeAttempts := 0
        SetTimer(Crush80ResumeAttempt, -1500)
    }
}

Crush80ResumeAttempt(*) {
    global Crush80State, ImeMonitorState
    state := Crush80State
    previousCritical := A_IsCritical
    Critical("On")
    try {
        if state.Handle != -1 {
            DllCall("kernel32\CloseHandle", "Ptr", state.Handle)
            state.Handle := -1
        }
        state.Ready := false
        state.Faulted := false
        state.ImeColor := -1
        state.CapsColor := -1
        state.ResumeAttempts += 1
        try {
            Crush80EnsureReady()
            state.Suspended := false
            if ImeMonitorState.Enabled {
                ImeMonitorState.LastState := -1
                SetTimer(ApplyImeState, -200)
            }
        } catch Error as err {
            if state.ResumeAttempts < 10 {
                SetTimer(Crush80ResumeAttempt, -2000)
            } else {
                state.Suspended := false
                UpdateImeTray("睡眠恢复后重连失败，请重启脚本：" err.Message, true)
            }
        }
    } finally {
        Critical(previousCritical)
    }
}

SetImeIndicator(isEnglish) {
    global Crush80Config
    color := isEnglish ? Crush80Config.ImeEnglishColor : Crush80Config.ImeChineseColor
    Crush80SetIndicator(13, color, Crush80Config.ImeBrightness)
}

ReleaseImeIndicator() {
    ; Caps Lock 指示灯仍使用共享句柄。
}

SetCapsIndicator(isOn) {
    global Crush80Config
    color := isOn ? Crush80Config.CapsOnColor : Crush80Config.CapsOffColor
    Crush80SetIndicator(51, color, Crush80Config.CapsBrightness)
}

Crush80SetIndicator(led, color, brightness) {
    global Crush80State
    previousCritical := A_IsCritical
    Critical("On")
    try {
        if Crush80State.Suspended
            return
        scaled := Crush80ScaleColor(color, brightness)
        Crush80EnsureReady()
        if (led = 13 && Crush80State.ImeColor = scaled)
            || (led = 51 && Crush80State.CapsColor = scaled)
            return
        Crush80WriteColor(led, scaled)
        if led = 13
            Crush80State.ImeColor := scaled
        else
            Crush80State.CapsColor := scaled
    } finally {
        Critical(previousCritical)
    }
}

; 固定硬件总亮度为 9，按固件亮度表缩放各灯的 RGB 通道。
Crush80ScaleColor(color, brightness) {
    static levels := [0, 21, 42, 63, 84, 105, 126, 147, 168, 192]
    if !IsInteger(color) || color < 0 || color > 0xFFFFFF
        throw ValueError("颜色须为 0x000000 到 0xFFFFFF。")
    if !IsInteger(brightness) || brightness < 0 || brightness > 9
        throw ValueError("亮度须为 0 到 9 的整数。")
    factor := levels[brightness + 1] / 192
    red := Round(((color >> 16) & 0xFF) * factor)
    green := Round(((color >> 8) & 0xFF) * factor)
    blue := Round((color & 0xFF) * factor)
    return (red << 16) | (green << 8) | blue
}

Crush80EnsureReady() {
    global Crush80State, Crush80Config
    state := Crush80State
    if state.Faulted
        throw Error("Crush80 HID 已失去同步，请重新连接键盘并重启脚本。")
    if state.Ready
        return

    ; 在接管灯光前检查用户配置，避免配置错误时改变键盘状态。
    Crush80ScaleColor(Crush80Config.ImeEnglishColor, Crush80Config.ImeBrightness)
    Crush80ScaleColor(Crush80Config.ImeChineseColor, Crush80Config.ImeBrightness)
    Crush80ScaleColor(Crush80Config.CapsOnColor, Crush80Config.CapsBrightness)
    Crush80ScaleColor(Crush80Config.CapsOffColor, Crush80Config.CapsBrightness)
    path := Crush80FindDevicePath()
    handle := DllCall("kernel32\CreateFileW",
        "Str", path, "UInt", 0xC0000000, "UInt", 3, "Ptr", 0,
        "UInt", 3, "UInt", 0x40000000, "Ptr", 0, "Ptr")
    if handle = -1
        throw OSError(A_LastError, "打开 Crush80 HID 接口")
    state.Handle := handle
    changedThisAttempt := false
    try {
        Crush80CheckHidCaps(handle)
        Crush80CheckProtocol()
        current := Crush80CaptureState()
        ; 唤醒重连时保留第一次接管前的快照，供最终退出时恢复。
        if !IsObject(state.Original)
            state.Original := current

        ; 切换效果期间保持全局亮度为 0，避免全键闪烁。
        changedThisAttempt := true
        state.Changed := true
        Crush80SetOem(1, 0)
        Crush80SetMode(0)
        Crush80WriteFrame(Buffer(92 * 3, 0))
        Crush80SetOem(2, 6)
        Crush80SetMode(1)
        state.ImeColor := 0
        capsColor := GetKeyState("CapsLock", "T") ? Crush80Config.CapsOnColor : Crush80Config.CapsOffColor
        state.CapsColor := Crush80ScaleColor(capsColor, Crush80Config.CapsBrightness)
        Crush80WriteColor(51, state.CapsColor)
        Crush80SetOem(1, 9)
        state.Ready := true
    } catch Error as err {
        message := err.Message
        if changedThisAttempt {
            if state.Faulted {
                message .= "`nHID 已失去同步，无法安全地自动恢复灯光。"
            } else {
                try Crush80Restore()
                catch Error as restoreError
                    message .= "`n恢复灯光失败：" restoreError.Message
            }
        }
        DllCall("kernel32\CloseHandle", "Ptr", state.Handle)
        state.Handle := -1
        state.Ready := false
        ; 初始化失败且无法恢复时，禁止再次接管并覆盖原始快照。
        state.Faulted := state.Changed
        throw Error(message)
    }
}

ShutdownKeyboardIndicators() {
    global Crush80State
    state := Crush80State
    SetTimer(Crush80ResumeAttempt, 0)
    previousCritical := A_IsCritical
    Critical("On")
    failure := 0
    try {
        if state.Changed {
            if state.Faulted || state.Handle = -1
                throw Error("HID 已失去同步，未能安全恢复启动前的灯光。")
            Crush80Restore()
        }
    } catch Error as err {
        failure := err
    } finally {
        if state.Handle != -1 {
            DllCall("kernel32\CloseHandle", "Ptr", state.Handle)
            state.Handle := -1
        }
        state.Ready := false
        Critical(previousCritical)
    }
    if IsObject(failure)
        throw failure
}

Crush80Restore() {
    global Crush80State
    state := Crush80State
    if !state.Changed
        return
    if state.Faulted
        throw Error("HID 已失去同步，不能恢复灯光。")
    saved := state.Original
    Crush80SetOem(1, 0)
    Crush80SetMode(0)
    Crush80WriteFrame(saved.Colors)
    Crush80SetOem(2, saved.Effect)
    Crush80SetMode(saved.Enabled)
    Crush80SetOem(1, saved.Brightness)
    actual := Crush80CaptureState()
    if actual.Enabled != saved.Enabled || actual.Brightness != saved.Brightness
        || actual.Effect != saved.Effect || !Crush80SameBuffer(actual.Colors, saved.Colors)
        throw Error("恢复后的灯光状态与启动前不一致。")
    state.Changed := false
}

Crush80SameBuffer(a, b) {
    if a.Size != b.Size
        return false
    Loop a.Size
        if NumGet(a, A_Index - 1, "UChar") != NumGet(b, A_Index - 1, "UChar")
            return false
    return true
}

Crush80Request(command, channel, operation) {
    report := Buffer(33, 0)
    NumPut("UChar", command, report, 1)
    NumPut("UChar", channel, report, 2)
    NumPut("UChar", operation, report, 3)
    return report
}

Crush80Exchange(request) {
    global Crush80State
    state := Crush80State
    if state.Faulted
        throw Error("Crush80 HID 已失去同步。")
    reply := Buffer(33, 0)
    try {
        Crush80HidIo(state.Handle, request, true)
        Crush80HidIo(state.Handle, reply, false)
        if NumGet(reply, 0, "UChar") != 0
            || NumGet(reply, 1, "UChar") != NumGet(request, 1, "UChar")
            || NumGet(reply, 2, "UChar") != NumGet(request, 2, "UChar")
            || NumGet(reply, 3, "UChar") != NumGet(request, 3, "UChar")
            throw Error("Crush80 HID 响应报文不匹配。")
    } catch Error as err {
        state.Faulted := true
        throw err
    }
    if NumGet(request, 2, "UChar") = 0x7F && NumGet(reply, 4, "UChar") != 0
        throw Error("Crush80 固件拒绝请求，状态：" NumGet(reply, 4, "UChar"))
    return reply
}

Crush80BadReply(message) {
    global Crush80State
    Crush80State.Faulted := true
    throw Error(message)
}

Crush80CheckProtocol() {
    reply := Crush80Exchange(Crush80Request(8, 0x7F, 0))
    version := NumGet(reply, 9, "UChar")
    if NumGet(reply, 5, "UInt") != 0x47524B50 || (version != 1 && version != 2)
        || NumGet(reply, 10, "UChar") != 92 || NumGet(reply, 11, "UChar") != 8
        || NumGet(reply, 12, "UChar") > 1
        || (version = 2 && (NumGet(reply, 13, "UChar") != 9 || NumGet(reply, 14, "UChar") != 11))
        Crush80BadReply("固件没有返回兼容的 PKRG 能力。")
}

Crush80CaptureState() {
    colors := Crush80ReadFrame()
    reply := Crush80Exchange(Crush80Request(8, 0x7F, 1))
    enabled := NumGet(reply, 5, "UChar")
    brightness := Crush80GetOem(1)
    effect := Crush80GetOem(2)
    if enabled > 1 || brightness > 9 || effect > 18
        Crush80BadReply("键盘返回了无效的灯光状态。")
    return {Colors: colors, Enabled: enabled, Brightness: brightness, Effect: effect}
}

Crush80SetMode(enabled) {
    request := Crush80Request(7, 0x7F, 1)
    NumPut("UChar", enabled, request, 5)
    reply := Crush80Exchange(request)
    if NumGet(reply, 5, "UChar") != enabled
        Crush80BadReply("单键模式确认值不匹配。")
}

Crush80GetOem(setting) {
    return NumGet(Crush80Exchange(Crush80Request(8, 3, setting)), 4, "UChar")
}

Crush80SetOem(setting, value) {
    request := Crush80Request(7, 3, setting)
    NumPut("UChar", value, request, 4)
    reply := Crush80Exchange(request)
    if NumGet(reply, 4, "UChar") != value
        Crush80BadReply("灯光设置确认值不匹配。")
}

Crush80ReadFrame() {
    colors := Buffer(92 * 3, 0)
    start := 0
    while start < 92 {
        count := Min(8, 92 - start)
        request := Crush80Request(8, 0x7F, 2)
        NumPut("UChar", start, request, 5)
        NumPut("UChar", count, request, 6)
        reply := Crush80Exchange(request)
        if NumGet(reply, 5, "UChar") != start || NumGet(reply, 6, "UChar") != count
            Crush80BadReply("读取灯位范围不匹配。")
        Loop (count * 3)
            NumPut("UChar", NumGet(reply, 6 + A_Index, "UChar"), colors, start * 3 + A_Index - 1)
        start += count
    }
    return colors
}

Crush80WriteFrame(colors) {
    if colors.Size != 92 * 3
        throw ValueError("灯光帧必须包含 92 个 RGB 值。")
    start := 0
    while start < 92 {
        count := Min(8, 92 - start)
        chunk := Buffer(count * 3, 0)
        Loop chunk.Size
            NumPut("UChar", NumGet(colors, start * 3 + A_Index - 1, "UChar"), chunk, A_Index - 1)
        Crush80WriteRange(start, chunk)
        start += count
    }
}

Crush80WriteColor(led, color) {
    rgb := Buffer(3, 0)
    NumPut("UChar", (color >> 16) & 0xFF, rgb, 0)
    NumPut("UChar", (color >> 8) & 0xFF, rgb, 1)
    NumPut("UChar", color & 0xFF, rgb, 2)
    Crush80WriteRange(led, rgb)
}

Crush80WriteRange(start, colors) {
    count := colors.Size // 3
    if Mod(colors.Size, 3) || count < 1 || count > 8 || start < 0 || start + count > 92
        throw ValueError("灯位范围无效。")
    request := Crush80Request(7, 0x7F, 2)
    NumPut("UChar", start, request, 5)
    NumPut("UChar", count, request, 6)
    Loop colors.Size
        NumPut("UChar", NumGet(colors, A_Index - 1, "UChar"), request, 6 + A_Index)
    reply := Crush80Exchange(request)
    if NumGet(reply, 5, "UChar") != start || NumGet(reply, 6, "UChar") != count
        Crush80BadReply("写入灯位范围确认值不匹配。")
    Loop colors.Size
        if NumGet(reply, 6 + A_Index, "UChar") != NumGet(colors, A_Index - 1, "UChar")
            Crush80BadReply("灯光颜色确认值不匹配。")
}

Crush80FindDevicePath() {
    global Crush80Config
    interfaceId := "VID_320F&PID_" Crush80Config.HidPid "&MI_01#"
    hidGuid := Buffer(16, 0)
    DllCall("hid\HidD_GetHidGuid", "Ptr", hidGuid)
    devices := DllCall("setupapi\SetupDiGetClassDevsW",
        "Ptr", hidGuid, "Ptr", 0, "Ptr", 0, "UInt", 0x12, "Ptr")
    if devices = -1
        throw OSError(A_LastError, "枚举 HID 设备")
    try {
        matches := []
        loop {
            interfaceData := Buffer(32, 0)
            NumPut("UInt", 32, interfaceData)
            if !DllCall("setupapi\SetupDiEnumDeviceInterfaces",
                "Ptr", devices, "Ptr", 0, "Ptr", hidGuid, "UInt", A_Index - 1,
                "Ptr", interfaceData, "Int") {
                errorCode := A_LastError
                if errorCode = 259
                    break
                throw OSError(errorCode, "枚举 HID 接口")
            }
            DllCall("setupapi\SetupDiGetDeviceInterfaceDetailW",
                "Ptr", devices, "Ptr", interfaceData, "Ptr", 0, "UInt", 0,
                "UInt*", &requiredSize := 0, "Ptr", 0, "Int")
            errorCode := A_LastError
            if errorCode != 122 || requiredSize = 0
                throw OSError(errorCode, "读取 HID 接口路径")
            detail := Buffer(requiredSize, 0)
            NumPut("UInt", 8, detail)
            if !DllCall("setupapi\SetupDiGetDeviceInterfaceDetailW",
                "Ptr", devices, "Ptr", interfaceData, "Ptr", detail, "UInt", requiredSize,
                "UInt*", &requiredSize, "Ptr", 0, "Int")
                throw OSError(A_LastError, "读取 HID 接口路径")
            path := StrGet(detail.Ptr + 4, "UTF-16")
            if InStr(path, interfaceId, false)
                matches.Push(path)
        }
        if matches.Length != 1
            throw Error("预期一个 Crush80 HID 接口（" interfaceId "），实际找到 " matches.Length " 个。")
        return matches[1]
    } finally {
        DllCall("setupapi\SetupDiDestroyDeviceInfoList", "Ptr", devices)
    }
}

Crush80CheckHidCaps(handle) {
    if !DllCall("hid\HidD_GetPreparsedData", "Ptr", handle, "Ptr*", &preparsed := 0, "Int")
        throw OSError(A_LastError, "读取 HID 描述")
    try {
        caps := Buffer(64, 0)
        if DllCall("hid\HidP_GetCaps", "Ptr", preparsed, "Ptr", caps, "UInt") != 0x00110000
            || NumGet(caps, 0, "UShort") != 0x0061 || NumGet(caps, 2, "UShort") != 0xFF60
            || NumGet(caps, 4, "UShort") != 33 || NumGet(caps, 6, "UShort") != 33
            throw Error("Crush80 HID 用途或报文长度不匹配。")
    } finally {
        DllCall("hid\HidD_FreePreparsedData", "Ptr", preparsed)
    }
}

Crush80HidIo(handle, report, isWrite) {
    ; 取消超时 I/O 后若驱动迟迟未完成，保留缓冲区与事件直到进程退出。
    static pendingTransfers := []
    event := DllCall("kernel32\CreateEventW",
        "Ptr", 0, "Int", 1, "Int", 0, "Ptr", 0, "Ptr")
    if !event
        throw OSError(A_LastError, "创建 HID I/O 事件")
    overlapped := Buffer(32, 0)
    NumPut("Ptr", event, overlapped, 24)
    pending := false
    try {
        ioFunction := isWrite ? "kernel32\WriteFile" : "kernel32\ReadFile"
        ok := DllCall(ioFunction, "Ptr", handle, "Ptr", report, "UInt", report.Size,
            "UInt*", &transferred := 0, "Ptr", overlapped, "Int")
        if !ok {
            errorCode := A_LastError
            if errorCode != 997
                throw OSError(errorCode, "HID 读写")
            pending := true
            waitResult := DllCall("kernel32\WaitForSingleObject", "Ptr", event, "UInt", 2000, "UInt")
            if waitResult = 0x102
                throw Error("Crush80 HID 响应超时。")
            if waitResult != 0
                throw OSError(A_LastError, "等待 HID 读写")
            pending := false
            if !DllCall("kernel32\GetOverlappedResult", "Ptr", handle, "Ptr", overlapped,
                "UInt*", &transferred, "Int", 0, "Int")
                throw OSError(A_LastError, "完成 HID 读写")
        }
        if transferred != report.Size
            throw Error("HID 报文长度错误：预期 " report.Size "，实际 " transferred "。")
    } finally {
        if pending {
            DllCall("kernel32\CancelIoEx", "Ptr", handle, "Ptr", overlapped, "Int")
            if DllCall("kernel32\WaitForSingleObject", "Ptr", event, "UInt", 1000, "UInt") != 0 {
                pendingTransfers.Push({Event: event, Overlapped: overlapped, Report: report})
                event := 0
            }
        }
        if event
            DllCall("kernel32\CloseHandle", "Ptr", event)
    }
}
