#Requires AutoHotkey v2.0 64-bit
#SingleInstance Force

; 只读取任务栏，不需要 UIA 库修改系统的屏幕阅读器设置。
IUIAutomationActivateScreenReader := 0

#Include Lib\UIA.ahk
#Include modules\escLight.ahk
#Include modules\imeMonitor.ahk
#Include hotkeys\keyboard_shortcuts.ahk

Persistent()
ImeTrayStatus := "状态：正在启动"
A_IconTip := "输入法 ESC 灯光"
A_TrayMenu.Delete()
A_TrayMenu.Add(ImeTrayStatus, (*) => 0)
A_TrayMenu.Disable(ImeTrayStatus)
A_TrayMenu.Add()
A_TrayMenu.Add("启用输入法监测", ToggleImeMonitor)
A_TrayMenu.Add("重启输入法监测", RestartImeMonitor)
A_TrayMenu.Add()
A_TrayMenu.Add("退出", (*) => ExitApp())
OnExit(CleanupImeApp)
StartImeMonitor()

ToggleImeMonitor(*) {
    global ImeMonitorState
    if ImeMonitorState.Enabled
        StopImeMonitor()
    else
        StartImeMonitor()
}

UpdateImeTray(text, isError := false) {
    global ImeMonitorState, ImeTrayStatus
    label := "状态：" text
    if label = ImeTrayStatus
        return
    A_TrayMenu.Rename(ImeTrayStatus, label)
    ImeTrayStatus := label
    A_IconTip := SubStr("输入法 ESC 灯光`n" text, 1, 127)
    if ImeMonitorState.Enabled
        A_TrayMenu.Check("启用输入法监测")
    else
        A_TrayMenu.Uncheck("启用输入法监测")
    if isError
        TrayTip(text, "输入法 ESC 灯光", 3)
}

CleanupImeApp(*) {
    try StopImeMonitor()
    return 0
}
