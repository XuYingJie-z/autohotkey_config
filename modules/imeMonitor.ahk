ImeMonitorState := {
    Enabled: false,
    LastState: -1,
    WroteAnyReport: false,
    Taskbar: 0,
    PropertyHandler: 0,
    StructureHandler: 0
}

StartImeMonitor(*) {
    global ImeMonitorState
    state := ImeMonitorState
    previousCritical := A_IsCritical
    Critical("On")
    try {
        if state.Enabled
            return
        ; 上次解除监听失败时，先清理，避免重复订阅。
        if state.PropertyHandler || state.StructureHandler {
            StopImeMonitor()
            if state.PropertyHandler || state.StructureHandler
                return
        }
        state.LastState := -1
        state.Taskbar := UIA.ElementFromHandle("ahk_class Shell_TrayWnd",, false)
        propertyHandler := UIA.CreatePropertyChangedEventHandler(QueueImeRefresh)
        UIA.AddPropertyChangedEventHandler(propertyHandler, state.Taskbar, [UIA.Property.Name])
        state.PropertyHandler := propertyHandler
        structureHandler := UIA.CreateStructureChangedEventHandler(QueueImeRefresh)
        UIA.AddStructureChangedEventHandler(structureHandler, state.Taskbar)
        state.StructureHandler := structureHandler
        state.Enabled := true
        UpdateImeTray("监听中")
        ApplyImeState()
    } catch Error as err {
        StopImeMonitor()
        UpdateImeTray("启动失败：" err.Message, true)
    } finally {
        Critical(previousCritical)
    }
}

StopImeMonitor(*) {
    global ImeMonitorState
    state := ImeMonitorState
    previousCritical := A_IsCritical
    Critical("On")
    try {
        state.Enabled := false
        SetTimer(ApplyImeState, 0)
        failure := ""
        if state.PropertyHandler {
            try {
                UIA.RemovePropertyChangedEventHandler(state.PropertyHandler, state.Taskbar)
                state.PropertyHandler := 0
            } catch Error as err {
                failure .= "解除属性监听失败：" err.Message "`n"
            }
        }
        if state.StructureHandler {
            try {
                UIA.RemoveStructureChangedEventHandler(state.StructureHandler, state.Taskbar)
                state.StructureHandler := 0
            } catch Error as err {
                failure .= "解除结构监听失败：" err.Message "`n"
            }
        }
        if !state.PropertyHandler && !state.StructureHandler
            state.Taskbar := 0
        state.LastState := -1
        if state.WroteAnyReport {
            try {
                SetImeIndicator(false)
                state.WroteAnyReport := false
            } catch Error as err {
                failure .= "关闭输入法指示灯失败：" err.Message
            }
        }
        UpdateImeTray(failure ? "已停用；" Trim(failure) : "已停用", failure != "")
    } finally {
        ReleaseImeIndicator()
        Critical(previousCritical)
    }
}

RestartImeMonitor(*) {
    StopImeMonitor()
    StartImeMonitor()
}

QueueImeRefresh(*) {
    global ImeMonitorState
    ; ponytail: 只在 UIA 事件后做 200ms 单次防抖，不进行周期轮询。
    if ImeMonitorState.Enabled
        SetTimer(ApplyImeState, -200)
}

ApplyImeState() {
    global ImeMonitorState
    state := ImeMonitorState
    previousCritical := A_IsCritical
    ; 让读取、发送与启停串行，避免关闭后又被旧检测结果点亮。
    Critical("On")
    try {
        if !state.Enabled
            return
        mode := ReadTaskbarImeState()
        if mode = -1 {
            UpdateImeTray("等待任务栏中/英指示器")
            return
        }
        if mode != state.LastState {
            SetImeIndicator(mode = 1)
            state.WroteAnyReport := true
            state.LastState := mode
        }
        UpdateImeTray(mode = 1 ? "英文 · 输入法指示灯开启" : "中文 · 输入法指示灯关闭")
    } catch Error as err {
        UpdateImeTray("错误：" err.Message, true)
    } finally {
        Critical(previousCritical)
    }
}

ReadTaskbarImeState() {
    taskbar := UIA.ElementFromHandle("ahk_class Shell_TrayWnd",, false)
    for element in taskbar.FindAll() {
        try {
            if element.IsOffscreen
                continue
            mode := ParseTaskbarImeLabel(element.Name)
            if mode != -1
                return mode
        } catch OSError {
            ; 任务栏元素可能在读取期间消失，继续查看其余元素。
            continue
        }
    }
    return -1
}


; 只接受明确的中/英模式，避免把“中文(简体，中国)”布局名误判为中文模式。
; 这是在 powerdhell 中验证过的判断模式
ParseTaskbarImeLabel(value) {
    if InStr(value, "中文模式")
        return 0
    if InStr(value, "英语模式")
        return 1
    return -1
}
