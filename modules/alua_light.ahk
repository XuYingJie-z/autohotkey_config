EscLightHandle := -1

SetEscLight(isEnglish) {
    global EscLightHandle
    if EscLightHandle = -1
        EscLightHandle := OpenEscDevice(FindEscDevicePath())
    ; ponytail: 写入失败后的重连由托盘的重启输入法监测触发。
    WriteEscLight(EscLightHandle, isEnglish)
}

OpenEscDevice(path) {
    handle := DllCall("kernel32\CreateFileW",
        "Str", path, "UInt", 0xC0000000, "UInt", 3,
        "Ptr", 0, "UInt", 3, "UInt", 0, "Ptr", 0, "Ptr")
    if handle = -1
        throw OSError(A_LastError, "CreateFileW")
    return handle
}

WriteEscLight(handle, isEnglish) {
    static orange := [
        0x13, 0x88, 0x01, 0x00, 0x15, 0xFF, 0x80, 0x00, 0x01, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x31
    ]
    static off := [
        0x13, 0x88, 0x01, 0x00, 0x15, 0x00, 0x00, 0x00, 0x01, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xB2
    ]
    ; ponytail: 固定报文原样复制到缓冲区，不计算颜色或校验和。
    report := Buffer(20)
    for index, value in (isEnglish ? orange : off)
        NumPut("UChar", value, report, index - 1)

    if !DllCall("kernel32\WriteFile", "Ptr", handle, "Ptr", report,
        "UInt", report.Size, "UInt*", &written := 0, "Ptr", 0, "Int")
        throw OSError(A_LastError, "WriteFile")
    if written != report.Size
        throw Error("HID 短写：预期 20 字节，实际 " written " 字节。")
}

; 与 Crush80 模块使用相同的调用接口。
SetImeIndicator(isEnglish) => SetEscLight(isEnglish)
SetCapsIndicator(isOn) {
}

ReleaseImeIndicator() {
    global EscLightHandle
    if EscLightHandle = -1
        return
    DllCall("kernel32\CloseHandle", "Ptr", EscLightHandle)
    EscLightHandle := -1
}

ShutdownKeyboardIndicators() => ReleaseImeIndicator()

FindEscDevicePath() {
    hidGuid := Buffer(16)
    DllCall("hid\HidD_GetHidGuid", "Ptr", hidGuid)
    devices := DllCall("setupapi\SetupDiGetClassDevsW",
        "Ptr", hidGuid, "Ptr", 0, "Ptr", 0, "UInt", 0x12, "Ptr")
    if devices = -1
        throw OSError(A_LastError, "SetupDiGetClassDevsW")
    try {
        matches := []
        loop {
            ; 入口限定 64 位：SP_DEVICE_INTERFACE_DATA 为 32 字节。
            interfaceData := Buffer(32, 0)
            NumPut("UInt", 32, interfaceData)
            if !DllCall("setupapi\SetupDiEnumDeviceInterfaces",
                "Ptr", devices, "Ptr", 0, "Ptr", hidGuid,
                "UInt", A_Index - 1, "Ptr", interfaceData, "Int") {
                win32Error := A_LastError
                if win32Error = 259
                    break
                throw OSError(win32Error, "SetupDiEnumDeviceInterfaces")
            }
            DllCall("setupapi\SetupDiGetDeviceInterfaceDetailW",
                "Ptr", devices, "Ptr", interfaceData, "Ptr", 0, "UInt", 0,
                "UInt*", &requiredSize := 0, "Ptr", 0, "Int")
            win32Error := A_LastError
            if win32Error != 122 || requiredSize = 0
                throw OSError(win32Error, "SetupDiGetDeviceInterfaceDetailW")
            detail := Buffer(requiredSize, 0)
            NumPut("UInt", 8, detail)
            if !DllCall("setupapi\SetupDiGetDeviceInterfaceDetailW",
                "Ptr", devices, "Ptr", interfaceData, "Ptr", detail,
                "UInt", requiredSize, "UInt*", &requiredSize,
                "Ptr", 0, "Int")
                throw OSError(A_LastError, "SetupDiGetDeviceInterfaceDetailW")
            path := StrGet(detail.Ptr + 4, "UTF-16")
            if InStr(path, "VID_3554&PID_FA09&MI_01&COL01", false)
                matches.Push(path)
        }
        if matches.Length != 1
            throw Error("预期一个 MI_01/Col01 接口，实际找到 " matches.Length " 个。")
        return matches[1]
    } finally {
        DllCall("setupapi\SetupDiDestroyDeviceInfoList", "Ptr", devices)
    }
}
