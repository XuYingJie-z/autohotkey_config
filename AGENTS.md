# AutoHotkey 键盘指示灯

本仓库使用 Windows 上的 AutoHotkey v2 64 位，为 Crush80 和狼蛛键盘提供状态指示灯和快捷键。运行方式见 [README.md](README.md)。

## 代码入口

- `main.ahk` 加载当前键盘的灯光模块，启动指示灯和输入法监测。
- `modules/crush80Light.ahk` 负责 Crush80 的输入法和 Caps Lock 指示灯、HID 通信及睡眠唤醒后的重连。
- `modules/alua_light.ahk` 负责狼蛛键盘的指示灯。
- `modules/imeMonitor.ahk` 通过任务栏 UIA 监测输入法状态。
- `hotkeys/keyboard_shortcuts.ahk` 定义键盘快捷键。

## 阅读与验证

- 从任务对应的文件开始，用 `rg` 查找函数和调用者，沿调用关系按需扩大阅读范围。复用本会话已读且未变更的内容。涉及 UIA 库内部行为时再查看第三方文件 `Lib/UIA.ahk`。
- 按改动范围验证。HID 通信、灯光和睡眠唤醒行为需要 Windows 实机验证。排查 HID 时先枚举接口，再用只读查询核对回包。现有诊断和测试见 `sleep_probe.ahk` 和 `tests/`。
