--!nonstrict
-- Module: Logger (Advanced Debug Console v2.0.0)
return function(Ctx)
    local LogService, Config, Theme, MessageKinds, ResourceManager, StatusDot = Ctx.LogService, Ctx.Config, Ctx.Theme, Ctx.MessageKinds, Ctx.ResourceManager, Ctx.StatusDot
    local Toast, UpdateTabLabel, RowOrder, Matches, Refilter, ScrollToEnd = Ctx.Toast, Ctx.UpdateTabLabel, Ctx.RowOrder, Ctx.Matches, Ctx.Refilter, Ctx.ScrollToEnd
    local AddRow, ClearRows, CopyAllRows, ToolbarButton, ToolbarSearch, ToolbarAutoScroll = Ctx.AddRow, Ctx.ClearRows, Ctx.CopyAllRows, Ctx.ToolbarButton, Ctx.ToolbarSearch, Ctx.ToolbarAutoScroll
    local LogPanel = Ctx.LogPanel
local ShowKind = { Output = true, Info = true, Warning = true, Error = true }
Ctx.KindCount = { Output = 0, Info = 0, Warning = 0, Error = 0 }
local KindLabels = { Output = "Kết quả", Info = "Thông tin", Warning = "Cảnh báo", Error = "Lỗi" }
local KindButtons = {}
local LogPaused = false
local PausedQueue = {}
local DedupEnabled = true
local PinnedOnly = false
local TimeFilterOptions = {
    { Key = "ALL", Label = "TG: Tất cả", Seconds = 0 },
    { Key = "1M", Label = "TG: 1p", Seconds = 60 },
    { Key = "5M", Label = "TG: 5p", Seconds = 300 },
    { Key = "15M", Label = "TG: 15p", Seconds = 900 },
    { Key = "1H", Label = "TG: 1g", Seconds = 3600 },
}
local TimeFilterIndex = 1
Ctx.LogRecords = {}
Ctx.LogTotalReceived = 0
Ctx.LogTotalDuplicates = 0
local LogNextId = 0
local PauseButton

local function GetTimeFilterSeconds()
    local Opt = TimeFilterOptions[TimeFilterIndex]
    return Opt and Opt.Seconds or 0
end

LogPanel.Filter = function(Row)
    if not ShowKind[Row.Meta.Kind] then return false end
    if PinnedOnly and not Row.Meta.Pinned then return false end
    local WindowSec = GetTimeFilterSeconds()
    if WindowSec > 0 then
        local LastTs = Row.Meta.LastTimestamp or 0
        if (os.time() - LastTs) > WindowSec then
            return false
        end
    end
    return true
end

local function CountPinnedLogs()
    local Pinned = 0
    for _, Rec in ipairs(Ctx.LogRecords) do
        if Rec.Pinned then Pinned += 1 end
    end
    return Pinned
end

local function UpdateLogFooter()
    if not LogPanel.FooterLabel then return end
    LogPanel.FooterLabel.Text = string.format(
        "Tổng nhận: %d  •  Lưu giữ: %d/%d  •  Trùng lặp: %d  •  ★: %d  •  Lỗi: %d  •  Cảnh báo: %d",
        Ctx.LogTotalReceived,
        #Ctx.LogRecords,
        Config.MAX_LOG_RECORDS,
        Ctx.LogTotalDuplicates,
        CountPinnedLogs(),
        Ctx.KindCount.Error,
        Ctx.KindCount.Warning
    )
end

local function RefreshKindButtons()
    local Total = 0
    for Kind, Button in pairs(KindButtons) do
        local Count = Ctx.KindCount[Kind] or 0
        Total += Count
        Button.Text = KindLabels[Kind] .. " (" .. Count .. ")"
        Button.BackgroundColor3 = ShowKind[Kind] and Theme.ButtonOn or Theme.Button
    end
    UpdateTabLabel("Log", Total)
    if Ctx.KindCount.Error > 0 then
        StatusDot.BackgroundColor3 = Theme.Error
    elseif Ctx.KindCount.Warning > 0 then
        StatusDot.BackgroundColor3 = Theme.Warning
    else
        StatusDot.BackgroundColor3 = Theme.Fire
    end
    UpdateLogFooter()
end

local function RefreshPauseButton()
    if not PauseButton then return end
    if LogPaused then
        local Queued = #PausedQueue
        PauseButton.Text = Queued > 0 and ("Tiếp tục (" .. Queued .. ")") or "Tiếp tục"
        PauseButton.BackgroundColor3 = Theme.ButtonWarn
        PauseButton.TextColor3 = Color3.fromRGB(20, 20, 24)
    else
        PauseButton.Text = "Tạm dừng"
        PauseButton.BackgroundColor3 = Theme.Button
        PauseButton.TextColor3 = Theme.Text
    end
end

local function BuildLogText(Timestamp, Count, Message, Pinned)
    local Prefix = "[" .. os.date("%H:%M:%S", Timestamp) .. "] "
    if Pinned then Prefix = "★ " .. Prefix end
    if Count > 1 then Prefix = Prefix .. "[x" .. Count .. "] " end
    return Prefix .. tostring(Message)
end

local function EnforceLogRecordLimit()
    while #Ctx.LogRecords > Config.MAX_LOG_RECORDS do
        local RemoveIdx = nil
        for I, Rec in ipairs(Ctx.LogRecords) do
            if not Rec.Pinned then
                RemoveIdx = I
                break
            end
        end
        RemoveIdx = RemoveIdx or 1
        table.remove(Ctx.LogRecords, RemoveIdx)
    end
end

Ctx.AddLog = function(Message, Kind, Timestamp)
    Message = tostring(Message)
    Kind = Theme[Kind] and Kind or "Output"
    Timestamp = Timestamp or os.time()
    Ctx.LogTotalReceived += 1
    Ctx.KindCount[Kind] = (Ctx.KindCount[Kind] or 0) + 1

    local Key = Kind .. "|" .. Message
    local Existing = DedupEnabled and LogPanel.Dedup[Key]
    if Existing and Existing.Frame and Existing.Frame.Parent then
        Ctx.LogTotalDuplicates += 1
        Existing.Meta.Count += 1
        Existing.Meta.LastTimestamp = Timestamp
        local Rec = Existing.Meta.Record
        if Rec then
            Rec.Count = Existing.Meta.Count
            Rec.LastTimestamp = Timestamp
        end
        local Text = BuildLogText(Timestamp, Existing.Meta.Count, Message, Existing.Meta.Pinned)
        Existing.Copy = Text
        Existing.Lower = string.lower(Text)
        Existing.Main.Text = Text
        if Rec then Rec.Formatted = Text end
        RowOrder += 1
        Existing.Frame.LayoutOrder = RowOrder
        local Index = table.find(LogPanel.Rows, Existing)
        if Index then table.remove(LogPanel.Rows, Index) end
        table.insert(LogPanel.Rows, Existing)
        Existing.Frame.Visible = Matches(LogPanel, Existing)
        if Existing.Frame.Visible then ScrollToEnd(LogPanel) end
    else
        LogNextId += 1
        local Text = BuildLogText(Timestamp, 1, Message, false)
        local Record = {
            Id = LogNextId,
            Kind = Kind,
            Message = Message,
            FirstTimestamp = Timestamp,
            LastTimestamp = Timestamp,
            Count = 1,
            Pinned = false,
            Formatted = Text,
        }
        table.insert(Ctx.LogRecords, Record)
        EnforceLogRecordLimit()

        local Row
        Row = AddRow(LogPanel, Text, Theme[Kind], Text, {
            Kind = Kind,
            Count = 1,
            Key = Key,
            Pinned = false,
            FirstTimestamp = Timestamp,
            LastTimestamp = Timestamp,
            Record = Record,
        }, {
            {
                Key = "PinBtn",
                Text = "☆",
                Width = 24,
                Color = Theme.SurfaceAlt,
                TextColor = Theme.Muted,
                Callback = function(R, Btn)
                    R.Meta.Pinned = not R.Meta.Pinned
                    if R.Meta.Record then R.Meta.Record.Pinned = R.Meta.Pinned end
                    Btn.Text = R.Meta.Pinned and "★" or "☆"
                    Btn.TextColor3 = R.Meta.Pinned and Theme.Pin or Theme.Muted
                    R.Frame.BackgroundColor3 = R.Meta.Pinned and Theme.RowPinned or R.BaseBg
                    local NewText = BuildLogText(R.Meta.LastTimestamp, R.Meta.Count, Message, R.Meta.Pinned)
                    R.Main.Text = NewText
                    R.Copy = NewText
                    R.Lower = string.lower(NewText)
                    if R.Meta.Record then R.Meta.Record.Formatted = NewText end
                    if PinnedOnly then Refilter(LogPanel) end
                    UpdateLogFooter()
                end,
            },
        })
        LogPanel.Dedup[Key] = Row
    end
    RefreshKindButtons()
end

for _, Kind in ipairs({ "Output", "Info", "Warning", "Error" }) do
    local Button = ToolbarButton(LogPanel, KindLabels[Kind], 96, function()
        ShowKind[Kind] = not ShowKind[Kind]
        RefreshKindButtons()
        Refilter(LogPanel)
    end)
    Button.TextColor3 = Theme[Kind]
    KindButtons[Kind] = Button
end

local DedupButton
DedupButton = ToolbarButton(LogPanel, "Gộp trùng: BẬT", 98, function()
    DedupEnabled = not DedupEnabled
    DedupButton.Text = DedupEnabled and "Gộp trùng: BẬT" or "Gộp trùng: TẮT"
    DedupButton.BackgroundColor3 = DedupEnabled and Theme.ButtonOn or Theme.Button
end, Theme.ButtonOn)

local PinFilterBtn
PinFilterBtn = ToolbarButton(LogPanel, "Chỉ ★", 52, function()
    PinnedOnly = not PinnedOnly
    PinFilterBtn.BackgroundColor3 = PinnedOnly and Theme.ButtonWarn or Theme.Button
    PinFilterBtn.TextColor3 = PinnedOnly and Color3.fromRGB(20, 20, 24) or Theme.Pin
    Refilter(LogPanel)
end)
PinFilterBtn.TextColor3 = Theme.Pin

local TimeFilterBtn
TimeFilterBtn = ToolbarButton(LogPanel, TimeFilterOptions[1].Label, 78, function()
    TimeFilterIndex = (TimeFilterIndex % #TimeFilterOptions) + 1
    TimeFilterBtn.Text = TimeFilterOptions[TimeFilterIndex].Label
    TimeFilterBtn.BackgroundColor3 = (TimeFilterIndex == 1) and Theme.Button or Theme.ButtonOn
    Refilter(LogPanel)
end)

PauseButton = ToolbarButton(LogPanel, "Tạm dừng", 82, function()
    LogPaused = not LogPaused
    if not LogPaused then
        for _, Entry in ipairs(PausedQueue) do
            Ctx.AddLog(Entry.Message, Entry.Kind, Entry.Timestamp)
        end
        PausedQueue = {}
    end
    RefreshPauseButton()
end)

ToolbarAutoScroll(LogPanel)
ToolbarButton(LogPanel, "Chép hết", 68, function() CopyAllRows(LogPanel, "Nhật ký") end)
ToolbarButton(LogPanel, "Xóa", 46, function()
    ClearRows(LogPanel)
    Ctx.LogRecords = {}
    Ctx.LogTotalReceived = 0
    Ctx.LogTotalDuplicates = 0
    for Kind in pairs(Ctx.KindCount) do Ctx.KindCount[Kind] = 0 end
    PausedQueue = {}
    RefreshKindButtons()
    RefreshPauseButton()
    Toast("Đã xóa nhật ký", Theme.Muted, 2)
end, Theme.ButtonDanger)
ToolbarSearch(LogPanel)
RefreshKindButtons()

if LogService then
    local OkHist, History = pcall(function() return LogService:GetLogHistory() end)
    if OkHist and type(History) == "table" then
        for _, Entry in ipairs(History) do
            local Kind = (Entry.messageType and MessageKinds[Entry.messageType]) or "Output"
            Ctx.AddLog(Entry.message or "", Kind, Entry.timestamp)
        end
    end
    ResourceManager.Connect(LogService.MessageOut, function(Message, MessageType)
        local Kind = (MessageType and MessageKinds[MessageType]) or "Output"
        if LogPaused then
            if #PausedQueue < Config.MAX_LOG_RECORDS then
                table.insert(PausedQueue, { Message = tostring(Message), Kind = Kind, Timestamp = os.time() })
                RefreshPauseButton()
            end
        else
            Ctx.AddLog(Message, Kind)
        end
    end)
end

end
