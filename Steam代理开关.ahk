#Requires AutoHotkey v2.0
#SingleInstance Force

SetWinDelay(-1)
SetControlDelay(-1)

; ================= 初始化 GDI+ =================
pToken := InitGDIPlus()
OnExit((*) => ExitGDIPlus(pToken))

; ================= 初始化配置（注册表） =================
RegKey := "HKEY_CURRENT_USER\Software\SteamProxySwitch"
RegValueName := "VdfPath"
DefaultPath := "steam安装路径...\Steam\config\proxyconfig.vdf"

; 从注册表读取保存的路径，如果没有则使用默认路径
SavedPath := LoadSavedPath(RegKey, RegValueName, DefaultPath)

; ================= 苹果开关尺寸与轨迹参数 =================
bgW := 62, bgH := 34      ; 开关控件宽度与高度
knobR := 14               ; 滑块半径
startX := 17              ; 关闭时滑块中心 X 坐标
endX := 45                ; 开启时滑块中心 X 坐标

SwitchState := false
currentX := startX

; ================= 创建 UI 界面 =================
; 统一宽度基准：内容区总宽 392px（浏览按钮 82px + 间距 8px + 输入框 302px = 392px）
ContentW := 392
BtnBrowseW := 82
GapX := 8
EditW := ContentW - BtnBrowseW - GapX
CtrlH := 28

MyGui := Gui(, "Steam代理开关")
MyGui.BackColor := "FFFFFF"
MyGui.SetFont("s10", "Microsoft YaHei")
MyGui.MarginX := 16
MyGui.MarginY := 14

; --- 路径设置区域 ---
MyGui.Add("Text", "xm ym w" ContentW " h22", "proxyconfig.vdf 文件路径：")
EditPath := MyGui.Add("Edit", "xm y+6 w" EditW " h" CtrlH, SavedPath)
BtnBrowse := MyGui.Add("Button", "x+" GapX " yp w" BtnBrowseW " h" CtrlH, "浏览...")
BtnSavePath := MyGui.Add("Button", "xm y+10 w" ContentW " h30", "保存路径设置")

; --- 分割线 ---
MyGui.Add("Text", "xm y+14 w" ContentW " h2 0x10")

; --- 苹果开关与状态区域 ---
LeftTextW := ContentW - bgW - 12

MyGui.SetFont("s10 bold")
LblSwitchTitle := MyGui.Add("Text", "xm y+14 w" LeftTextW " h22 +0x200", "启用 Steam 代理")
MyGui.SetFont("s9 norm")
TxtStatus := MyGui.Add("Text", "xm y+4 w" LeftTextW " r2 cGray", "状态：等待初始化...")

; 右侧放置 GDI+ 苹果开关控件（垂直对齐标题与状态区）
SwitchPic := MyGui.Add("Picture", "x+12 yp-22 w" bgW " h" bgH " +0x4E")

; 绑定事件
BtnBrowse.OnEvent("Click", SelectFile)
BtnSavePath.OnEvent("Click", SavePath)
BtnSavePath.OnEvent("Focus", (*) => TxtStatus.Focus())
EditPath.OnEvent("Focus", ClearEditSelection)
SwitchPic.OnEvent("Click", ToggleProxyMode)
MyGui.OnEvent("Close", (*) => ExitApp())

; 拦截背景擦除消息，减少重绘闪烁
OnMessage(0x0014, PreventEraseBkgnd)

; 启动时同步当前文件状态到开关
SyncUIWithFile()
MyGui.Show("AutoSize")
TxtStatus.Focus()

; ================= 快捷键：手动刷新 Steam 网络 =================
^!r:: RefreshSteamNetwork(true)

; ================= 注册表读写辅助函数 =================

LoadSavedPath(keyName, valueName, fallbackPath) {
    try {
        val := RegRead(keyName, valueName, fallbackPath)
        return (Trim(val) != "") ? val : fallbackPath
    } catch {
        return fallbackPath
    }
}

; ================= 窗口消息与交互逻辑 =================

ClearEditSelection(ctrl, *) {
    len := StrLen(ctrl.Value)
    SendMessage(0x00B1, len, len, ctrl.Hwnd) ; EM_SETSEL：将选区起止都设在末尾，取消高亮选中
}

PreventEraseBkgnd(wParam, lParam, msg, hwnd) {
    global SwitchPic
    if (hwnd = SwitchPic.Hwnd)
        return 1
}

; 浏览选择文件
SelectFile(*) {
    SelectedFile := FileSelect(3, EditPath.Value, "选择 proxyconfig.vdf", "VDF 配置文件 (*.vdf)")
    if (SelectedFile != "") {
        EditPath.Value := SelectedFile
        SavePath()
    }
}

; 保存路径到注册表
SavePath(*) {
    global RegKey, RegValueName
    CurrentPath := Trim(EditPath.Value)
    if (CurrentPath = "") {
        MsgBox("路径不能为空！", "提示", 48)
        return
    }
    try {
        RegWrite(CurrentPath, "REG_SZ", RegKey, RegValueName)
        SyncUIWithFile()
        if InStr(TxtStatus.Text, "状态：当前") {
            TxtStatus.Text := "路径已保存 | " SubStr(TxtStatus.Text, 1)
        }
    } catch as err {
        MsgBox("写入注册表失败：`n" err.Message, "错误", 16)
    }
}

; 同步开关视觉状态（无动画直接定位）
SetSwitchVisual(state) {
    global SwitchState, currentX, SwitchPic, startX, endX
    SwitchState := state
    currentX := state ? endX : startX
    RedrawSwitch(SwitchPic, currentX, SwitchState)
}

; 读取文件第三行，同步苹果开关状态
SyncUIWithFile() {
    FilePath := Trim(EditPath.Value)
    if !FileExist(FilePath) {
        TxtStatus.Opt("cRed")
        TxtStatus.Text := "状态：未找到文件，请检查路径是否正确"
        SetSwitchVisual(false)
        return
    }

    try {
        Content := FileRead(FilePath, "UTF-8")
        Lines := StrSplit(Content, "`n", "`r")
        if (Lines.Length >= 3) {
            if InStr(Lines[3], '"2"') {
                SetSwitchVisual(true)
                TxtStatus.Opt("cGreen")
                TxtStatus.Text := "状态：当前已开启代理 (proxy_mode = 2)"
            } else {
                SetSwitchVisual(false)
                TxtStatus.Opt("cBlue")
                TxtStatus.Text := "状态：当前已关闭代理 (proxy_mode = 1)"
            }
        } else {
            TxtStatus.Opt("cRed")
            TxtStatus.Text := "状态：文件行数不足 3 行，无法读取配置"
            SetSwitchVisual(false)
        }
    } catch as err {
        TxtStatus.Opt("cRed")
        TxtStatus.Text := "状态：读取文件失败 - " err.Message
        SetSwitchVisual(false)
    }
}

; 开关点击事件：动画切换 + 修改第三行并自动保存 + 刷新 Steam 网络
ToggleProxyMode(*) {
    global SwitchState, currentX, SwitchPic, startX, endX

    FilePath := Trim(EditPath.Value)
    if !FileExist(FilePath) {
        MsgBox("找不到目标文件：`n" FilePath "`n`n请先设置正确的路径！", "错误", 16)
        return
    }

    ; 切换目标状态并播放滑动动画
    SwitchState := !SwitchState
    targetX := SwitchState ? endX : startX
    AnimateKnob(SwitchPic, &currentX, targetX, () => SwitchState)

    ; 根据开关状态决定写入的值
    TargetMode := SwitchState ? "2" : "1"
    NewThirdLine := '`t"proxy_mode"`t`t"' TargetMode '"'

    try {
        ; 读取原文件并按行分割（兼容 CRLF 和 LF 换行符）
        Content := FileRead(FilePath, "UTF-8")
        LineEnding := InStr(Content, "`r`n") ? "`r`n" : "`n"
        Lines := StrSplit(Content, "`n", "`r")

        if (Lines.Length < 3) {
            MsgBox("文件行数不足 3 行，无法修改！", "格式错误", 16)
            RollbackSwitch()
            return
        }

        ; 替换第三行
        Lines[3] := NewThirdLine

        ; 重新拼接文本
        NewContent := ""
        for idx, line in Lines {
            NewContent .= (idx = 1 ? "" : LineEnding) . line
        }

        ; 覆写并保存文件
        FileObj := FileOpen(FilePath, "w", "UTF-8-RAW")
        FileObj.Write(NewContent)
        FileObj.Close()

        ; 修改成功后刷新 Steam 网络
        Refreshed := RefreshSteamNetwork(false)

        ; 更新底部状态提示
        ModeLabel := (TargetMode = "2") ? '已开启代理 -> "proxy_mode" = "2"' : '已关闭代理 -> "proxy_mode" = "1"'
        if (TargetMode = "2") {
            TxtStatus.Opt("cGreen")
        } else {
            TxtStatus.Opt("cBlue")
        }
        TxtStatus.Text := "状态：" ModeLabel (Refreshed ? "（已刷新 Steam 网络）" : "（Steam 未运行，未刷新）")
    } catch as err {
        MsgBox("保存文件失败（若在 C 盘默认目录，请尝试以管理员身份运行脚本）：`n" err.Message, "写入失败", 16)
        RollbackSwitch()
    }
}

; 刷新 Steam 网络会话与系统网络状态
; showNoSteamMsg: 仅在手动触发时弹窗提示 Steam 未运行
RefreshSteamNetwork(showNoSteamMsg := false) {
    if !ProcessExist("steam.exe") {
        if showNoSteamMsg {
            MsgBox("Steam 未在运行，无需刷新。", "提示", "Icon!")
        }
        return false
    }

    ; 结束 steamwebhelper 进程，由 Steam 主进程自动拉起以刷新内置网页与网络会话
    retryCount := 0
    while ProcessExist("steamwebhelper.exe") && retryCount < 50 {
        ProcessClose("steamwebhelper.exe")
        Sleep(100)
        retryCount++
    }

    ; 广播 WinINet 网络设置变更与刷新选项
    DllCall("Wininet\InternetSetOptionW", "Ptr", 0, "UInt", 39, "Ptr", 0, "UInt", 0) ; INTERNET_OPTION_SETTINGS_CHANGED
    DllCall("Wininet\InternetSetOptionW", "Ptr", 0, "UInt", 37, "Ptr", 0, "UInt", 0) ; INTERNET_OPTION_REFRESH

    ToolTip("已触发 Steam 网页组件重启与网络状态刷新")
    SetTimer(() => ToolTip(), -3000)
    return true
}

; 写入失败时平滑回弹开关状态
RollbackSwitch() {
    global SwitchState, currentX, SwitchPic, startX, endX
    SwitchState := !SwitchState
    targetX := SwitchState ? endX : startX
    AnimateKnob(SwitchPic, &currentX, targetX, () => SwitchState)
}

; ================= GDI+ 动画与绘图函数 =================

AnimateKnob(picControl, &curX, targetX, getStateFunc) {
    step := (targetX > curX) ? 3.5 : -3.5

    Loop {
        curX += step
        if ((step > 0 && curX >= targetX) || (step < 0 && curX <= targetX)) {
            curX := targetX
            RedrawSwitch(picControl, curX, getStateFunc())
            break
        }
        RedrawSwitch(picControl, curX, getStateFunc())
        Sleep(10)
    }
}

RedrawSwitch(picControl, curX, state) {
    global bgW, bgH, knobR

    DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", bgW, "Int", bgH, "Int", 0, "Int", 0x26200A, "Ptr", 0, "Ptr*", &pBitmap := 0)
    DllCall("gdiplus\GdipGetImageGraphicsContext", "Ptr", pBitmap, "Ptr*", &pGraphics := 0)

    DllCall("gdiplus\GdipSetSmoothingMode", "Ptr", pGraphics, "Int", 4)
    DllCall("gdiplus\GdipSetPixelOffsetMode", "Ptr", pGraphics, "Int", 2)

    ; 使用窗口背景色填充底层，防止透明边缘出现黑边
    DllCall("gdiplus\GdipGraphicsClear", "Ptr", pGraphics, "UInt", 0xFFFFFFFF)

    d := bgH - 1
    DllCall("gdiplus\GdipCreatePath", "Int", 0, "Ptr*", &pPath := 0)
    DllCall("gdiplus\GdipAddPathArc", "Ptr", pPath, "Float", 0, "Float", 0, "Float", d, "Float", d, "Float", 90, "Float", 180)
    DllCall("gdiplus\GdipAddPathArc", "Ptr", pPath, "Float", bgW - d - 1, "Float", 0, "Float", d, "Float", d, "Float", 270, "Float", 180)
    DllCall("gdiplus\GdipClosePathFigure", "Ptr", pPath)

    bgColor := state ? 0xFF34C759 : 0xFFE5E5EA
    DllCall("gdiplus\GdipCreateSolidFill", "UInt", bgColor, "Ptr*", &pBrushBG := 0)
    DllCall("gdiplus\GdipFillPath", "Ptr", pGraphics, "Ptr", pBrushBG, "Ptr", pPath)

    DllCall("gdiplus\GdipCreateSolidFill", "UInt", 0xFFFFFFFF, "Ptr*", &pBrushKnob := 0)
    DllCall("gdiplus\GdipFillEllipse", "Ptr", pGraphics, "Ptr", pBrushKnob, "Float", curX - knobR, "Float", (bgH / 2) - knobR, "Float", knobR * 2, "Float", knobR * 2)

    DllCall("gdiplus\GdipCreateHBITMAPFromBitmap", "Ptr", pBitmap, "Ptr*", &hBitmap := 0, "UInt", 0)
    hOldImg := DllCall("User32\SendMessage", "Ptr", picControl.Hwnd, "UInt", 0x0172, "Ptr", 0, "Ptr", hBitmap, "Ptr")

    if hOldImg
        DllCall("DeleteObject", "Ptr", hOldImg)

    DllCall("DeleteObject", "Ptr", hBitmap)
    DllCall("gdiplus\GdipDeletePath", "Ptr", pPath)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", pBrushBG)
    DllCall("gdiplus\GdipDeleteBrush", "Ptr", pBrushKnob)
    DllCall("gdiplus\GdipDeleteGraphics", "Ptr", pGraphics)
    DllCall("gdiplus\GdipDisposeImage", "Ptr", pBitmap)
}

InitGDIPlus() {
    si := Buffer(24, 0)
    NumPut("UInt", 1, si, 0)
    DllCall("Kernel32\LoadLibrary", "Str", "gdiplus.dll")
    DllCall("gdiplus\GdiplusStartup", "Ptr*", &token := 0, "Ptr", si, "Ptr", 0)
    return token
}

ExitGDIPlus(token) {
    if token
        DllCall("gdiplus\GdiplusShutdown", "Ptr", token)
}
