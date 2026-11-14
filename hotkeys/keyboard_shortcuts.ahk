; 快捷键始终启用，不依赖输入法监测的托盘开关。
KeyboardCapsDown := false
KeyboardCapsUsed := false

; 拦截原生 CapsLock，用明确的按下/松开状态区分单击和组合。
*CapsLock:: {
    global KeyboardCapsDown, KeyboardCapsUsed
    ; 重复按下不重置标记；其他按键之后若 Caps 恢复重复，也不能误判为单击。
    if KeyboardCapsDown {
        if A_PriorKey != "CapsLock"
            KeyboardCapsUsed := true
        return
    }
    KeyboardCapsDown := true
    KeyboardCapsUsed := GetKeyState("Ctrl", "P") || GetKeyState("Alt", "P")
        || GetKeyState("Shift", "P") || GetKeyState("LWin", "P") || GetKeyState("RWin", "P")
}

*CapsLock Up:: {
    global KeyboardCapsDown, KeyboardCapsUsed
    ; 组合设置 Used；PriorKey 也排除按住 Caps 时输入其他未映射字符的情况。
    wasTap := KeyboardCapsDown && !KeyboardCapsUsed && A_PriorKey = "CapsLock"
    KeyboardCapsDown := false
    if wasTap {
        SetCapsLockState(!GetKeyState("CapsLock", "T"))
        ; 延迟一次读取系统状态，避免与按键松开和状态切换的时序竞争。
        SetTimer(ApplyCapsIndicator, -30)
    }
}

; 只看物理按住状态，大写锁定开启本身不会把字母变成导航键。
; * 允许 Shift 等修饰键，导航键的系统自动重复会自然重复触发。
#HotIf GetKeyState("CapsLock", "P")
*j::SendCapsNavigation("Left")
*k::SendCapsNavigation("Down")
*l::SendCapsNavigation("Right")
*i::SendCapsNavigation("Up")
*u::SendCapsNavigation("Home")
*o::SendCapsNavigation("End")
; 逗号向上翻页，句号向下翻页；复用导航处理，支持 Shift 选区。
*.::SendCapsNavigation("PgDn")
*,::SendCapsNavigation("PgUp") 
#HotIf

SendCapsNavigation(key) {
    global KeyboardCapsUsed
    KeyboardCapsUsed := true
    ; 导航键不需要改变大写状态，禁止 Send 临时切换 CapsLock。
    SetStoreCapsLockMode(false)
    ; 显式保留物理 Shift；仅左 Alt + 左/右方向转换为 Ctrl 跳词。
    shift := GetKeyState("Shift", "P") ? "+" : ""
    word := GetKeyState("LAlt", "P") && (key = "Left" || key = "Right") ? "^" : ""
    ; 不用 Blind：让 Send 消费 Alt 和其余无关修饰键，并自动阻止 Alt 松开激活菜单。
    Send(shift word "{" key "}")
}
