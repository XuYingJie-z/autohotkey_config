# 键盘指示灯与快捷键

使用 AutoHotkey v2 的 64 位解释器，统一从 `main.ahk` 启动，提供两项功能：

- **输入法灯光提示**：启动后立即启用监测，英文模式点亮所选键盘的指示灯，中文模式熄灭。
- **键盘快捷键**：按住 Caps Lock 使用方向键、Home、End、Page Down、Page Up 和跳词。

两项功能共用一个脚本和托盘图标；托盘中的监测开关只控制输入法灯光提示。

## 运行

当前项目位于 `D:\software\ALUA_ench_RGB\AutoHotkey`，解释器安装在 `C:\Program Files\AutoHotkey`。项目无需放入解释器的安装目录，保持下方所列的项目目录结构即可。

安装了 AutoHotkey 后可以双击 `main.ahk`。也可以在 PowerShell 中明确指定现有解释器：

```powershell
& 'C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe' 'D:\software\ALUA_ench_RGB\AutoHotkey\main.ahk'
```

运行前退出其他键盘灯光控制程序，避免同时控制同一个 HID 接口。

## 选择键盘与 Crush80 配置

在 `main.ahk` 中只启用当前键盘对应的一行，另一行加 `;` 注释：

```autohotkey
; #Include modules\escLight.ahk      ; 狼蛛键盘
#Include modules\crush80Light.ahk  ; Crush80
```

Crush80 使用有线连接。AudioMute（灯位 13）在英文模式亮橙色、中文模式熄灭；Caps Lock（灯位 51）在大写锁定开启时亮红色、关闭时熄灭，其他灯保持关闭。可在 `modules/crush80Light.ahk` 顶部修改颜色和亮度；默认中英文指示亮度为 5，大小写指示亮度为 6。两个灯的亮度通过缩放 RGB 近似实现。

正常退出脚本时会尝试恢复启动前的灯光状态。电脑睡眠唤醒后会自动尝试重新连接并同步指示灯；如果重连失败，或重新插拔键盘后，请重启脚本。

## 托盘菜单

运行时保留 AutoHotkey 托盘图标，鼠标悬停可查看当前状态，右键可打开菜单。

- **启用输入法监测**：勾选表示启用；取消勾选会停止监听并尝试熄灭输入法指示灯。Crush80 的大小写指示仍会工作。
- **重启输入法监测**：解除旧监听、清空状态，重新获取任务栏元素并同步一次灯光。
- **退出**：清理监听；狼蛛键盘尝试熄灭 ESC，Crush80 尝试恢复启动前的灯光。

找不到中/英指示器时暂不发送报文。读取或写入失败会显示在托盘状态中；相同错误不会反复弹出提示。程序仍响应时可使用重启菜单恢复；进程完全卡住时需要从外部重新启动。

## 快捷键

快捷键始终启用，取消托盘中的输入法监测勾选不会关闭快捷键。

| 按键 | 输出 |
| --- | --- |
| Caps Lock 单独按下并松开 | 切换大小写锁定 |
| Caps Lock + J | ←（Left） |
| Caps Lock + K | ↓（Down） |
| Caps Lock + L | →（Right） |
| Caps Lock + I | ↑（Up） |
| Caps Lock + U | Home |
| Caps Lock + O | End |
| Caps Lock + `.`（句号键） | Page Down（向下翻页） |
| Caps Lock + `,`（逗号键） | Page Up（向上翻页） |
| 左 Alt + Caps Lock + J | Ctrl + ←（向左跳词） |
| 左 Alt + Caps Lock + L | Ctrl + →（向右跳词） |

方向移动、翻页和跳词支持叠加 Shift 选择文本，例如：

| 按键 | 输出 |
| --- | --- |
| Shift + Caps Lock + J | Shift + ←（向左扩展选区） |
| Shift + Caps Lock + O | Shift + End（选择到行尾） |
| Shift + Caps Lock + `,` | Shift + Page Down（向下按页扩展选区） |
| Shift + 左 Alt + Caps Lock + L | Ctrl + Shift + →（向右按词扩展选区） |

这些操作发送对应按键，具体移动位置、词语边界和选区效果由当前应用决定。

### 按键行为

- **Caps Lock 单击**：在松开时切换大小写，按下时不立即切换；长按后松开也只切换一次。
- **Caps Lock 组合**：保持按住 Caps Lock，再按上表中的字母键或逗号、句号键；使用组合后松开 Caps Lock 不切换大小写。只有物理按住 Caps Lock 才启用导航，大写锁定开启本身不影响字母和标点正常输入。
- **连续移动**：保持 Caps Lock 和对应导航键按下，按系统的按键重复设置连续移动或翻页；无需反复单击。
- **左 Alt 跳词**：Caps Lock 和左 Alt 可按任意先后顺序，再按 J/L。发送的是 Ctrl + 方向键，左 Alt 不传给这次导航操作。

## 项目结构

```text
AutoHotkey/
├── main.ahk                       # 入口、模块加载、托盘和退出处理
├── hotkeys/
│   └── keyboard_shortcuts.ahk      # 导航、翻页、跳词和选区快捷键
├── modules/
│   ├── imeMonitor.ahk             # 输入法状态监听
│   ├── escLight.ahk               # 狼蛛键盘接口和灯光报文发送
│   └── crush80Light.ahk           # Crush80 指示灯配置和 HID 通信
├── Lib/
│   ├── UIA.ahk                    # UIA-v2 库
│   └── UIA.LICENSE                # 第三方库许可证
└── README.md
```

`imeMonitor.ahk` 监听任务栏 UIA 属性和结构事件，使用 200ms 单次防抖，状态变化后更新灯光。`escLight.ahk` 只匹配固定的 `VID_3554&PID_FA09&MI_01&COL01` 接口，发送原 C# 程序的两份固定 20 字节报文。

## 修改与维护

新增快捷键优先写在 `hotkeys/keyboard_shortcuts.ahk`。当前导航映射位于 `#HotIf GetKeyState("CapsLock", "P")` 条件内，单独一行 `#HotIf` 结束该条件；与 Caps Lock 无关的快捷键应放在条件结束之后。若以后拆成新的快捷键文件，在 `main.ahk` 中添加对应的 `#Include`。

Caps Lock 的按下和松开处理负责区分单击与组合；已有导航统一通过 `SendCapsNavigation` 处理 Shift 选区和左 Alt 跳词。维护这些映射时保留此调用关系，避免组合后意外切换大小写。

保存 `.ahk` 修改后，通过托盘菜单选择“退出”，再重新运行 `main.ahk`，使代码修改生效。托盘中的“重启输入法监测”只重新建立输入法监听，不会重新读取脚本文件或加载快捷键修改。

## 第三方依赖

`Lib/UIA.ahk` 随项目保存，运行时不下载依赖。上游为 [UIA-v2](https://github.com/Descolada/UIA-v2)。

固定版本：`2846a9b10518a95cf26a6c43671a9512b231ccb7`。许可证保留在 `Lib/UIA.LICENSE`，第三方库未修改。


## 狼蛛键盘报文参考


## 已验证设备

- VID：`3554`
- PID：`FA09`
- HID collection：`MI_01/Col01`
- Usage Page / Usage：`FF02 / 0002`
- Output Report：20 字节，Report ID `13`

程序只发送已经通过厂商实时音乐灯效抓包和实机重放确认的 volatile RGB Output Report，不发送 Feature、Save、Profile、Flash、固件或复位命令。

## 修改亮灯按键和颜色

修改 `modules/escLight.ahk` 顶部的 `orange` 和 `off` 两个 20 字节数组。单键 RGB 报告格式是：

```text
13 88 01 00 15 RR GG BB 01 KEY 00 00 00 00 00 00 00 00 00 CHECKSUM
```

| 字节位置 | 含义 |
|---:|---|
| 5 | 红色 R，范围 `00–FF` |
| 6 | 绿色 G，范围 `00–FF` |
| 7 | 蓝色 B，范围 `00–FF` |
| 9 | 按键 LED index |
| 19 | 前19字节之和的低8位 |

常用颜色：

| 颜色 | R | G | B |
|---|---:|---:|---:|
| 红 | `FF` | `00` | `00` |
| 绿 | `00` | `FF` | `00` |
| 蓝 | `00` | `00` | `FF` |
| 高亮橙 | `FF` | `80` | `00` |
| 熄灭 | `00` | `00` | `00` |

目前经过实机重放确认的按键 index：

```text
ESC = 0x00
U   = 0x2C
```

这种单键包的校验和可以直接计算：

```text
CHECKSUM = (0xB2 + KEY + R + G + B) & 0xFF
```

例如 U 键高亮橙色：

```text
亮灯：13 88 01 00 15 FF 80 00 01 2C 00 00 00 00 00 00 00 00 00 5D
熄灭：13 88 01 00 15 00 00 00 01 2C 00 00 00 00 00 00 00 00 00 DE
```
