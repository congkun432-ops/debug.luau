--!nonstrict
-- Module: Perf (Advanced Debug Console v2.0.0)
return function(Ctx)
    local Config, Theme, EnvCaps, FormatIsoNow, New, AddStroke = Ctx.Config, Ctx.Theme, Ctx.EnvCaps, Ctx.FormatIsoNow, Ctx.New, Ctx.AddStroke
    local AddCorner, Toast, Copy, ToolbarButton, PerfPanel, ExportManager = Ctx.AddCorner, Ctx.Toast, Ctx.Copy, Ctx.ToolbarButton, Ctx.PerfPanel, Ctx.ExportManager
Ctx.PerfHistory = {}
Ctx.PerfPaused = false
local PerfChartMetric = "FPS" -- "FPS" | "Ping" | "Memory"
Ctx.PerfAlertCount = 0
Ctx.PerfLastAlertTime = 0
Ctx.PerfAlerts = {}
Ctx.PerfStats = {
    FpsCurrent = 0,
    FpsAvg = 0,
    FpsMin = nil,
    FpsMax = nil,
    PingMs = nil,
    MemoryMb = nil,
    FrameTimeAvgMs = 0,
    FrameTimeMaxMs = 0,
    InstanceCount = nil,
    Samples = 0,
}

-- Bố cục riêng bên trong PerfPanel (giữ UI cố định, không tạo lại mỗi giây)
PerfPanel.Scroll.Visible = false

local PerfBody = New("Frame", {
    Position = UDim2.fromOffset(0, 34),
    Size = UDim2.new(1, 0, 1, -58),
    BackgroundTransparency = 1,
}, PerfPanel.Frame)

local KpiGrid = New("Frame", {
    Size = UDim2.new(1, 0, 0, 62),
    BackgroundTransparency = 1,
}, PerfBody)
New("UIGridLayout", {
    CellSize = UDim2.new(0.25, -4, 1, 0),
    CellPadding = UDim2.fromOffset(5, 0),
    SortOrder = Enum.SortOrder.LayoutOrder,
}, KpiGrid)

local function MakeKpiCard(Title, ValueColor, Order)
    local Card = New("Frame", {
        BackgroundColor3 = Theme.Surface,
        BorderSizePixel = 0,
        LayoutOrder = Order,
    }, KpiGrid)
    AddCorner(Card, 7)
    AddStroke(Card, Theme.BorderSoft, 1, 0.25)

    local TitleLbl = New("TextLabel", {
        Position = UDim2.fromOffset(8, 5),
        Size = UDim2.new(1, -16, 0, 14),
        BackgroundTransparency = 1,
        Text = Title,
        Font = Enum.Font.GothamMedium,
        TextSize = 10,
        TextColor3 = Theme.Muted,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, Card)

    local ValueLbl = New("TextLabel", {
        Position = UDim2.fromOffset(8, 19),
        Size = UDim2.new(1, -16, 0, 22),
        BackgroundTransparency = 1,
        Text = "N/A",
        Font = Enum.Font.GothamBold,
        TextSize = 17,
        TextColor3 = ValueColor,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, Card)

    local SubLbl = New("TextLabel", {
        Position = UDim2.fromOffset(8, 42),
        Size = UDim2.new(1, -16, 0, 14),
        BackgroundTransparency = 1,
        Text = "—",
        Font = Enum.Font.Code,
        TextSize = 10,
        TextColor3 = Theme.Dim,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, Card)

    return { Card = Card, Title = TitleLbl, Value = ValueLbl, Sub = SubLbl }
end

local KpiFps = MakeKpiCard("FPS HIỆN TẠI", Theme.Fire, 1)
local KpiPing = MakeKpiCard("PING MẠNG", Theme.Info, 2)
local KpiMem = MakeKpiCard("BỘ NHỚ (RAM)", Theme.Module, 3)
local KpiFrame = MakeKpiCard("FRAME TIME", Theme.Remote, 4)

-- Khung biểu đồ lịch sử (pool cố định 60 thanh để không gây churn UI)
local CHART_BARS = 60
local ChartBox = New("Frame", {
    Position = UDim2.fromOffset(0, 68),
    Size = UDim2.new(1, 0, 1, -124),
    BackgroundColor3 = Theme.Panel,
    BorderSizePixel = 0,
}, PerfBody)
AddCorner(ChartBox, 7)
AddStroke(ChartBox, Theme.BorderSoft, 1, 0.25)

local ChartTitle = New("TextLabel", {
    Position = UDim2.fromOffset(10, 5),
    Size = UDim2.new(1, -20, 0, 16),
    BackgroundTransparency = 1,
    Text = "Biểu đồ FPS theo thời gian (60 mẫu gần nhất)",
    Font = Enum.Font.GothamMedium,
    TextSize = 11,
    TextColor3 = Theme.Muted,
    TextXAlignment = Enum.TextXAlignment.Left,
}, ChartBox)

local ChartArea = New("Frame", {
    Position = UDim2.fromOffset(8, 26),
    Size = UDim2.new(1, -16, 1, -34),
    BackgroundTransparency = 1,
}, ChartBox)

local ChartBarPool = {}
for Index = 1, CHART_BARS do
    local Bar = New("Frame", {
        Size = UDim2.new(1 / CHART_BARS, -1, 0, 2),
        Position = UDim2.new((Index - 1) / CHART_BARS, 0, 1, -2),
        BackgroundColor3 = Theme.Fire,
        BorderSizePixel = 0,
        Visible = false,
    }, ChartArea)
    ChartBarPool[Index] = Bar
end

-- Khung cảnh báo hiệu năng gần nhất
local AlertBox = New("Frame", {
    Position = UDim2.new(0, 0, 1, -50),
    Size = UDim2.new(1, 0, 0, 50),
    BackgroundColor3 = Theme.Surface,
    BorderSizePixel = 0,
}, PerfBody)
AddCorner(AlertBox, 7)
AddStroke(AlertBox, Theme.BorderSoft, 1, 0.25)

local AlertLabel = New("TextLabel", {
    Position = UDim2.fromOffset(10, 4),
    Size = UDim2.new(1, -20, 1, -8),
    BackgroundTransparency = 1,
    Text = "Không có cảnh báo hiệu năng. Dữ liệu chỉ lấy từ API Roblox thực tế (hiện N/A nếu API không hỗ trợ).",
    Font = Enum.Font.Code,
    TextSize = 11,
    TextColor3 = Theme.Muted,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Center,
    TextWrapped = true,
}, AlertBox)

local function BuildPerfSummaryText()
    local Lines = {
        "=== PERFORMANCE REPORT ===",
        "Thời điểm     : " .. FormatIsoNow(),
        "Số mẫu        : " .. tostring(Ctx.PerfStats.Samples),
        string.format("FPS           : Hiện tại %d | TB %.1f | Min %s | Max %s",
            Ctx.PerfStats.FpsCurrent, Ctx.PerfStats.FpsAvg,
            Ctx.PerfStats.FpsMin and tostring(Ctx.PerfStats.FpsMin) or "N/A",
            Ctx.PerfStats.FpsMax and tostring(Ctx.PerfStats.FpsMax) or "N/A"),
        "Ping          : " .. (Ctx.PerfStats.PingMs and (tostring(Ctx.PerfStats.PingMs) .. " ms") or "N/A"),
        "RAM           : " .. (Ctx.PerfStats.MemoryMb and (tostring(Ctx.PerfStats.MemoryMb) .. " MB") or "N/A"),
        string.format("Frame Time    : TB %.2f ms | Spike Max %.2f ms", Ctx.PerfStats.FrameTimeAvgMs, Ctx.PerfStats.FrameTimeMaxMs),
        "InstanceCount : " .. (Ctx.PerfStats.InstanceCount and tostring(Ctx.PerfStats.InstanceCount) or "N/A"),
        "Cảnh báo      : " .. tostring(Ctx.PerfAlertCount),
    }
    if #Ctx.PerfAlerts > 0 then
        table.insert(Lines, "")
        table.insert(Lines, "Cảnh báo gần nhất:")
        for _, A in ipairs(Ctx.PerfAlerts) do
            table.insert(Lines, "  - [" .. os.date("%H:%M:%S", A.Time) .. "] " .. A.Message)
        end
    end
    return table.concat(Lines, "\n")
end

Ctx.RenderPerfUI = function()
    -- KPI FPS
    KpiFps.Value.Text = tostring(Ctx.PerfStats.FpsCurrent)
    KpiFps.Value.TextColor3 = Ctx.PerfStats.FpsCurrent < Config.FPS_WARN_THRESHOLD and Theme.Error
        or (Ctx.PerfStats.FpsCurrent < 45 and Theme.Warning or Theme.Fire)
    KpiFps.Sub.Text = string.format("TB %.1f | Min %s | Max %s",
        Ctx.PerfStats.FpsAvg,
        Ctx.PerfStats.FpsMin and tostring(Ctx.PerfStats.FpsMin) or "N/A",
        Ctx.PerfStats.FpsMax and tostring(Ctx.PerfStats.FpsMax) or "N/A")

    -- KPI Ping
    if Ctx.PerfStats.PingMs ~= nil then
        KpiPing.Value.Text = tostring(Ctx.PerfStats.PingMs) .. "ms"
        KpiPing.Value.TextColor3 = Ctx.PerfStats.PingMs > Config.PING_WARN_MS and Theme.Error
            or (Ctx.PerfStats.PingMs > 120 and Theme.Warning or Theme.Info)
        KpiPing.Sub.Text = "GetNetworkPing()"
    else
        KpiPing.Value.Text = "N/A"
        KpiPing.Value.TextColor3 = Theme.Dim
        KpiPing.Sub.Text = "API không hỗ trợ"
    end

    -- KPI RAM
    if Ctx.PerfStats.MemoryMb ~= nil then
        KpiMem.Value.Text = tostring(Ctx.PerfStats.MemoryMb) .. "MB"
        KpiMem.Value.TextColor3 = Ctx.PerfStats.MemoryMb > Config.MEM_WARN_MB and Theme.Warning or Theme.Module
        KpiMem.Sub.Text = Ctx.PerfStats.InstanceCount and ("Instances: " .. PerfStats.InstanceCount) or "GetTotalMemoryUsageMb"
    else
        KpiMem.Value.Text = "N/A"
        KpiMem.Value.TextColor3 = Theme.Dim
        KpiMem.Sub.Text = "API không hỗ trợ"
    end

    -- KPI Frame Time
    KpiFrame.Value.Text = string.format("%.1fms", Ctx.PerfStats.FrameTimeAvgMs)
    KpiFrame.Sub.Text = string.format("Max %.1fms", Ctx.PerfStats.FrameTimeMaxMs)

    -- Cập nhật biểu đồ
    local Count = #Ctx.PerfHistory
    local StartIdx = math.max(1, Count - CHART_BARS + 1)
    local VisibleCount = Count - StartIdx + 1

    local MaxVal = 1
    if PerfChartMetric == "FPS" then
        MaxVal = 65
        ChartTitle.Text = "Biểu đồ FPS theo thời gian (60 mẫu gần nhất)"
    elseif PerfChartMetric == "Ping" then
        MaxVal = 200
        ChartTitle.Text = "Biểu đồ Ping (ms) theo thời gian (60 mẫu gần nhất)"
    else
        MaxVal = 1000
        ChartTitle.Text = "Biểu đồ RAM (MB) theo thời gian (60 mẫu gần nhất)"
    end

    for I = StartIdx, Count do
        local S = Ctx.PerfHistory[I]
        local V = (PerfChartMetric == "FPS" and S.Fps)
            or (PerfChartMetric == "Ping" and S.PingMs)
            or S.MemoryMb
        if type(V) == "number" and V > MaxVal then
            MaxVal = V * 1.15
        end
    end

    for BarIdx = 1, CHART_BARS do
        local Bar = ChartBarPool[BarIdx]
        local SampleOffset = BarIdx - (CHART_BARS - VisibleCount)
        if SampleOffset >= 1 and SampleOffset <= VisibleCount then
            local S = Ctx.PerfHistory[StartIdx + SampleOffset - 1]
            local V = (PerfChartMetric == "FPS" and S.Fps)
                or (PerfChartMetric == "Ping" and S.PingMs)
                or S.MemoryMb
            if type(V) == "number" then
                local Ratio = math.clamp(V / MaxVal, 0.04, 1)
                Bar.Size = UDim2.new(1 / CHART_BARS, -1, Ratio, 0)
                Bar.Position = UDim2.new((BarIdx - 1) / CHART_BARS, 0, 1 - Ratio, 0)
                if PerfChartMetric == "FPS" then
                    Bar.BackgroundColor3 = V < Config.FPS_WARN_THRESHOLD and Theme.Error
                        or (V < 45 and Theme.Warning or Theme.Fire)
                elseif PerfChartMetric == "Ping" then
                    Bar.BackgroundColor3 = V > Config.PING_WARN_MS and Theme.Error
                        or (V > 120 and Theme.Warning or Theme.Info)
                else
                    Bar.BackgroundColor3 = V > Config.MEM_WARN_MB and Theme.Warning or Theme.Module
                end
                Bar.Visible = true
            else
                Bar.Visible = false
            end
        else
            Bar.Visible = false
        end
    end

    if #Ctx.PerfAlerts > 0 then
        local Latest = Ctx.PerfAlerts[#Ctx.PerfAlerts]
        AlertLabel.Text = string.format("⚠ [%s] %s  (Tổng cảnh báo: %d)",
            os.date("%H:%M:%S", Latest.Time), Latest.Message, Ctx.PerfAlertCount)
        AlertLabel.TextColor3 = Theme.Warning
    else
        AlertLabel.Text = "Không có cảnh báo hiệu năng bất thường. (Nguồn: API Roblox thực tế)"
        AlertLabel.TextColor3 = Theme.Muted
    end

    if PerfPanel.FooterLabel then
        PerfPanel.FooterLabel.Text = string.format(
            "Mẫu lịch sử: %d/%d  •  Cảnh báo: %d  •  Ping API: %s  •  RAM API: %s",
            #Ctx.PerfHistory, Config.MAX_PERF_HISTORY, Ctx.PerfAlertCount,
            EnvCaps.playerPing and "OK" or "N/A",
            EnvCaps.statsTotalMem and "OK" or "N/A"
        )
    end
end

local PerfMetricButtons = {}
for _, Item in ipairs({
    { Key = "FPS", Label = "Biểu đồ FPS", Width = 86 },
    { Key = "Ping", Label = "Biểu đồ Ping", Width = 86 },
    { Key = "Memory", Label = "Biểu đồ RAM", Width = 86 },
}) do
    local Btn = ToolbarButton(PerfPanel, Item.Label, Item.Width, function()
        PerfChartMetric = Item.Key
        for K, B in pairs(PerfMetricButtons) do
            B.BackgroundColor3 = (K == PerfChartMetric) and Theme.ButtonOn or Theme.Button
        end
        Ctx.RenderPerfUI()
    end, Item.Key == "FPS" and Theme.ButtonOn or Theme.Button)
    PerfMetricButtons[Item.Key] = Btn
end

local PerfPauseBtn
PerfPauseBtn = ToolbarButton(PerfPanel, "Tạm dừng", 76, function()
    Ctx.PerfPaused = not Ctx.PerfPaused
    PerfPauseBtn.Text = Ctx.PerfPaused and "Tiếp tục" or "Tạm dừng"
    PerfPauseBtn.BackgroundColor3 = Ctx.PerfPaused and Theme.ButtonWarn or Theme.Button
end)
ToolbarButton(PerfPanel, "Đặt lại", 62, function()
    Ctx.PerfHistory = {}
    Ctx.PerfAlerts = {}
    Ctx.PerfAlertCount = 0
    Ctx.PerfStats.FpsMin = nil
    Ctx.PerfStats.FpsMax = nil
    Ctx.PerfStats.Samples = 0
    Ctx.PerfStats.FrameTimeMaxMs = 0
    Ctx.RenderPerfUI()
    Toast("Đã đặt lại dữ liệu hiệu năng", Theme.Muted, 2)
end)
ToolbarButton(PerfPanel, "Chép", 52, function()
    Copy(BuildPerfSummaryText(), "Báo cáo hiệu năng")
end)
ToolbarButton(PerfPanel, "Xuất Perf", 74, function()
    if ExportManager.RunPreset then
        ExportManager.RunPreset("performance")
    end
end, Theme.ButtonSave)

end
