#Requires AutoHotkey v2.0 64-bit
#SingleInstance Force

; 只读取任务栏，不需要 UIA 库修改系统的屏幕阅读器设置。
IUIAutomationActivateScreenReader := 0

#Include Lib\UIA.ahk
; 只启用当前键盘和连接方式对应的一行。
; #Include modules\alua_light.ahk
#Include modules\crush80Light_wired.ahk
; #Include modules\crush80Light_2.4G.ahk
#Include modules\imeMonitor.ahk
#Include hotkeys\keyboard_shortcuts.ahk

Persistent()
ImeTrayStatus := "状态：正在启动"
A_IconTip := "键盘状态指示灯"
A_TrayMenu.Delete()
A_TrayMenu.Add(ImeTrayStatus, (*) => 0)
A_TrayMenu.Disable(ImeTrayStatus)
A_TrayMenu.Add()
A_TrayMenu.Add("启用输入法监测", ToggleImeMonitor)
A_TrayMenu.Add("重启输入法监测", RestartImeMonitor)
A_TrayMenu.Add()
A_TrayMenu.Add("退出", (*) => ExitApp())
OnExit(CleanupImeApp)
ApplyCapsIndicator()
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
    A_IconTip := SubStr("键盘状态指示灯`n" text, 1, 127)
    if ImeMonitorState.Enabled
        A_TrayMenu.Check("启用输入法监测")
    else
        A_TrayMenu.Uncheck("启用输入法监测")
    if isError
        TrayTip(text, "键盘状态指示灯", 3)
}

ApplyCapsIndicator(*) {
    try SetCapsIndicator(GetKeyState("CapsLock", "T"))
    catch Error as err
        UpdateImeTray("大小写指示灯错误：" err.Message, true)
}

CleanupImeApp(*) {
    SetTimer(ApplyCapsIndicator, 0)
    try StopImeMonitor()
    try ShutdownKeyboardIndicators()
    catch Error as err
        MsgBox("恢复键盘灯光失败：`n" err.Message, "键盘状态指示灯", "Icon!")
    return 0
}
