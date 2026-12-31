--!nonstrict
--[[
    ============================================================================
    ADVANCED DEBUG CONSOLE (debug.luau) - v2.0.0
    ============================================================================
    Tác giả kiến trúc : Upgraded from user-provided debug.luau (v1.x -> v2.0.0)
    Môi trường đích   : Roblox Luau (Client / LocalScript / Executor tương thích)
    Mục tiêu          :
      - Giữ nguyên 100% tính năng hoạt động của bản gốc.
      - Bổ sung Instance Inspector, Performance Monitor (biểu đồ + cảnh báo),
        Export Manager tập trung (cấu trúc DebugConsole/ chuẩn AI-readable).
      - Quản lý tài nguyên RBXScriptConnection, task, tránh memory leak.
      - Chỉ thực hiện giám sát/kiểm tra/xuất dữ liệu an toàn; KHÔNG tự ý gọi
        Remote hoặc require Module lạ.
    ============================================================================
]]

local VERSION = "2.0.0"
local DATA_SCHEMA_VERSION = "2.0.0"
local PROJECT_NAME = "Advanced Debug Console"
local EXPORT_ROOT = "DebugConsole"

-- ============================================================================
-- 1. SERVICES & CẤU HÌNH HỆ THỐNG
-- ============================================================================
local function SafeGetService(Name)
    local Ok, Service = pcall(game.GetService, game, Name)
    if Ok then return Service end
    return nil
end

local Players = SafeGetService("Players")
local LogService = SafeGetService("LogService")
local RunService = SafeGetService("RunService")
local UserInputService = SafeGetService("UserInputService")
local StatsService = SafeGetService("Stats")
local GuiService = SafeGetService("GuiService")
local TweenService = SafeGetService("TweenService")
local HttpService = SafeGetService("HttpService")

local LocalPlayer = Players and Players.LocalPlayer or nil
if Players and not LocalPlayer then
    pcall(function()
        LocalPlayer = Players.LocalPlayer
    end)
end

local Config = {
    MAX_ROWS = 1500,
    MAX_LOG_RECORDS = 1500,
    MAX_PERF_HISTORY = 120,
    FPS_WARN_THRESHOLD = 30,
    FPS_DROP_RATIO = 0.45,
    PING_WARN_MS = 250,
    MEM_WARN_MB = 1500,
    ALERT_COOLDOWN_SEC = 10,
    SEARCH_DEBOUNCE_SEC = 0.16,
    YIELD_EVERY_NODES = 400,
    TREE_EXPORT_LIMIT = 1500,
    MAX_EXPORT_FILE_BYTES = 500 * 1024, -- 500 KB: tự động tách file nếu vượt ngưỡng
    WINDOW_WIDTH = 780,
    WINDOW_HEIGHT = 500,
    MIN_WIDTH = 360,
    MIN_HEIGHT = 280,
    EXPORT_BACKUP = true,
    EXPORT_TEMP_WRITE = true,
    EXPORT_SKIP_UNCHANGED = true,
    LOG_PERF_ALERTS = false,
}

local Theme = {
    -- Nền & bề mặt (Dark Slate Developer Console)
    Window = Color3.fromRGB(16, 18, 24),
    Title = Color3.fromRGB(23, 26, 35),
    Panel = Color3.fromRGB(12, 14, 19),
    Surface = Color3.fromRGB(22, 25, 34),
    SurfaceAlt = Color3.fromRGB(28, 32, 44),
    RowAlt = Color3.fromRGB(19, 21, 29),
    RowHover = Color3.fromRGB(33, 38, 52),
    RowSelected = Color3.fromRGB(26, 52, 88),
    RowPinned = Color3.fromRGB(48, 42, 22),
    Border = Color3.fromRGB(48, 54, 72),
    BorderSoft = Color3.fromRGB(34, 38, 52),

    -- Nút & điểm nhấn
    Button = Color3.fromRGB(37, 42, 56),
    ButtonHover = Color3.fromRGB(50, 57, 76),
    ButtonOn = Color3.fromRGB(44, 130, 238),
    ButtonSave = Color3.fromRGB(28, 148, 106),
    ButtonSaveAll = Color3.fromRGB(16, 128, 162),
    ButtonWarn = Color3.fromRGB(204, 146, 28),
    ButtonDanger = Color3.fromRGB(196, 58, 68),
    ButtonPurple = Color3.fromRGB(122, 86, 204),

    -- Chữ
    Text = Color3.fromRGB(234, 238, 246),
    Muted = Color3.fromRGB(144, 152, 172),
    Dim = Color3.fromRGB(98, 106, 128),

    -- Ngữ nghĩa màu
    Output = Color3.fromRGB(232, 236, 245),
    Info = Color3.fromRGB(92, 184, 255),
    Warning = Color3.fromRGB(255, 200, 66),
    Error = Color3.fromRGB(255, 96, 106),
    Fire = Color3.fromRGB(90, 224, 156),
    Remote = Color3.fromRGB(186, 150, 255),
    Module = Color3.fromRGB(255, 168, 102),
    Folder = Color3.fromRGB(255, 212, 112),
    Script = Color3.fromRGB(116, 224, 210),
    Highlight = Color3.fromRGB(0, 172, 255),
    Pin = Color3.fromRGB(255, 210, 74),
}

local MessageKinds = {}
if Enum and Enum.MessageType then
    MessageKinds[Enum.MessageType.MessageOutput] = "Output"
    MessageKinds[Enum.MessageType.MessageInfo] = "Info"
    MessageKinds[Enum.MessageType.MessageWarning] = "Warning"
    MessageKinds[Enum.MessageType.MessageError] = "Error"
end

-- ============================================================================
-- 2. KIỂM TRA KHẢ NĂNG MÔI TRƯỜNG (ENV CAPS) - KHÔNG GIẢ ĐỊNH API
-- ============================================================================
local function GetClipboardFn()
    if typeof(setclipboard) == "function" then return setclipboard end
    if typeof(toclipboard) == "function" then return toclipboard end
    if typeof(Clipboard) == "table" and typeof(Clipboard.set) == "function" then return Clipboard.set end
    return nil
end

local EnvCaps = {
    writefile = typeof(writefile) == "function",
    readfile = typeof(readfile) == "function",
    isfile = typeof(isfile) == "function",
    isfolder = typeof(isfolder) == "function",
    makefolder = typeof(makefolder) == "function",
    delfile = typeof(delfile) == "function",
    appendfile = typeof(appendfile) == "function",
    listfiles = typeof(listfiles) == "function",
    setclipboard = GetClipboardFn() ~= nil,
    gethui = typeof(gethui) == "function",
    getloadedmodules = typeof(getloadedmodules) == "function",
    hookmetamethod = typeof(hookmetamethod) == "function",
    getnamecallmethod = typeof(getnamecallmethod) == "function",
    newcclosure = typeof(newcclosure) == "function",
    getproperties = typeof(getproperties) == "function",
    httpJson = HttpService ~= nil and typeof(HttpService.JSONEncode) == "function",
    statsTotalMem = StatsService ~= nil and pcall(function() return StatsService:GetTotalMemoryUsageMb() end),
    statsTagMem = StatsService ~= nil and pcall(function() return StatsService:GetMemoryUsageMbForTag(Enum.DeveloperMemoryTag.Script) end),
    statsInstanceCount = StatsService ~= nil and pcall(function() return StatsService.InstanceCount end),
    playerPing = LocalPlayer ~= nil and pcall(function() return LocalPlayer:GetNetworkPing() end),
}

-- ============================================================================
-- 3. QUẢN LÝ TÀI NGUYÊN (RESOURCE MANAGER / JANITOR)
-- ============================================================================
local ResourceManager = {
    Connections = {},
    Cleanups = {},
    Alive = true,
}

function ResourceManager.TrackConn(Conn)
    if not Conn then return nil end
    if not ResourceManager.Alive then
        pcall(function() Conn:Disconnect() end)
        return nil
    end
    table.insert(ResourceManager.Connections, Conn)
    return Conn
end

function ResourceManager.Connect(Signal, Callback)
    if not Signal or not Callback then return nil end
    local Ok, Conn = pcall(function()
        return Signal:Connect(Callback)
    end)
    if Ok and Conn then
        return ResourceManager.TrackConn(Conn)
    end
    return nil
end

function ResourceManager.AddCleanup(Fn)
    if typeof(Fn) == "function" then
        table.insert(ResourceManager.Cleanups, Fn)
    end
end

function ResourceManager.DestroyAll()
    if not ResourceManager.Alive then return end
    ResourceManager.Alive = false
    for Index = #ResourceManager.Connections, 1, -1 do
        local Conn = ResourceManager.Connections[Index]
        if Conn then
            pcall(function() Conn:Disconnect() end)
        end
        ResourceManager.Connections[Index] = nil
    end
    for Index = #ResourceManager.Cleanups, 1, -1 do
        local Fn = ResourceManager.Cleanups[Index]
        if Fn then pcall(Fn) end
        ResourceManager.Cleanups[Index] = nil
    end
end

-- ============================================================================
-- 4. HÀM TIỆN ÍCH AN TOÀN, SERIALIZE, JSON & HASH
-- ============================================================================
local function SafeName(Object)
    if Object == nil then return "nil" end
    local Ok, Val = pcall(function() return Object.Name end)
    if Ok and type(Val) == "string" then return Val end
    return "<destroyed>"
end

local function SafeClassName(Object)
    if Object == nil then return "nil" end
    local Ok, Val = pcall(function() return Object.ClassName end)
    if Ok and type(Val) == "string" then return Val end
    return "Unknown"
end

local function SafeParent(Object)
    if Object == nil then return nil end
    local Ok, Val = pcall(function() return Object.Parent end)
    if Ok then return Val end
    return nil
end

local function IsAlive(Object)
    if typeof(Object) ~= "Instance" then return false end
    if Object == game then return true end
    local Ok, Parent = pcall(function() return Object.Parent end)
    return Ok and Parent ~= nil
end

local function SafeFullName(Object)
    if typeof(Object) ~= "Instance" then return tostring(Object) end
    local Ok, FullName = pcall(function() return Object:GetFullName() end)
    if Ok and type(FullName) == "string" and FullName ~= "" then
        return FullName
    end
    local Parts = {}
    local Current = Object
    local Guard = 0
    while Current and Current ~= game and Guard < 64 do
        Guard += 1
        table.insert(Parts, 1, SafeName(Current))
        Current = SafeParent(Current)
    end
    if #Parts == 0 then return SafeName(Object) end
    return table.concat(Parts, ".")
end

local function DottedPathOf(Object)
    return SafeFullName(Object)
end

local function PathOf(Instance_)
    if typeof(Instance_) ~= "Instance" then return "nil" end
    if Instance_ == game then return "game" end
    if Instance_ == workspace then return "workspace" end

    local Chain = {}
    local Current = Instance_
    local Guard = 0
    while Current and Guard < 64 do
        Guard += 1
        local Parent = SafeParent(Current)
        if not Parent or Parent == game then
            break
        end
        table.insert(Chain, 1, SafeName(Current))
        Current = Parent
    end

    if not Current or SafeParent(Current) ~= game then
        return "nil --[[detached: " .. SafeName(Instance_) .. "]]"
    end

    local Root
    if Current == workspace then
        Root = "workspace"
    else
        local ClassName = SafeClassName(Current)
        local Ok, Service = pcall(game.GetService, game, ClassName)
        if Ok and Service == Current then
            Root = string.format("game:GetService(%q)", ClassName)
        else
            Root = string.format("game:WaitForChild(%q)", SafeName(Current))
        end
    end
    for _, Name in ipairs(Chain) do
        Root = Root .. string.format(":WaitForChild(%q)", Name)
    end
    return Root
end

local function EscapeBytes(Text)
    local Parts = {}
    for Index = 1, #Text do
        local Byte = string.byte(Text, Index)
        if Byte >= 32 and Byte <= 126 and Byte ~= 34 and Byte ~= 92 then
            Parts[Index] = string.char(Byte)
        else
            Parts[Index] = string.format("\\%03d", Byte)
        end
    end
    return table.concat(Parts)
end

local function NumberCode(Value)
    if Value ~= Value then return "0/0" end
    if Value == math.huge then return "math.huge" end
    if Value == -math.huge then return "-math.huge" end
    return string.format("%.14g", Value)
end

local function ToCode(Value, Indent, Seen)
    local Kind = typeof(Value)
    if Kind == "string" then
        return string.format("%q", Value)
    elseif Kind == "number" then
        return NumberCode(Value)
    elseif Kind == "boolean" or Kind == "nil" then
        return tostring(Value)
    elseif Kind == "buffer" and typeof(buffer) == "table" and typeof(buffer.tostring) == "function" then
        local Ok, Str = pcall(buffer.tostring, Value)
        if Ok then
            return 'buffer.fromstring("' .. EscapeBytes(Str) .. '")'
        end
        return "nil --[[buffer]]"
    elseif Kind == "Instance" then
        return PathOf(Value)
    elseif Kind == "Vector3" then
        return string.format("Vector3.new(%s, %s, %s)", NumberCode(Value.X), NumberCode(Value.Y), NumberCode(Value.Z))
    elseif Kind == "Vector2" then
        return string.format("Vector2.new(%s, %s)", NumberCode(Value.X), NumberCode(Value.Y))
    elseif Kind == "Color3" then
        return string.format("Color3.new(%s, %s, %s)", NumberCode(Value.R), NumberCode(Value.G), NumberCode(Value.B))
    elseif Kind == "CFrame" then
        local Ok, Components = pcall(function() return { Value:GetComponents() } end)
        if Ok then
            for Index, Number in ipairs(Components) do
                Components[Index] = NumberCode(Number)
            end
            return "CFrame.new(" .. table.concat(Components, ", ") .. ")"
        end
    elseif Kind == "UDim" then
        return string.format("UDim.new(%s, %s)", NumberCode(Value.Scale), NumberCode(Value.Offset))
    elseif Kind == "UDim2" then
        return string.format("UDim2.new(%s, %s, %s, %s)",
            NumberCode(Value.X.Scale), NumberCode(Value.X.Offset),
            NumberCode(Value.Y.Scale), NumberCode(Value.Y.Offset))
    elseif Kind == "EnumItem" then
        return tostring(Value)
    elseif Kind == "table" then
        Seen = Seen or {}
        if Seen[Value] then return "nil --[[cyclic]]" end
        Seen[Value] = true
        local Parts = {}
        local ArrayLength = #Value
        local Total = 0
        for _ in pairs(Value) do Total += 1 end
        local Inner = Indent and (Indent .. "\t") or nil
        local Separator = Indent and (",\n" .. Inner) or ", "
        if Total == ArrayLength then
            for Index = 1, ArrayLength do
                Parts[Index] = ToCode(Value[Index], Inner, Seen)
            end
        else
            for Key, Item in pairs(Value) do
                local KeyCode = type(Key) == "string" and string.format("[%q]", Key) or ("[" .. ToCode(Key, nil, Seen) .. "]")
                table.insert(Parts, KeyCode .. " = " .. ToCode(Item, Inner, Seen))
            end
        end
        Seen[Value] = nil
        if #Parts == 0 then return "{}" end
        if Indent then
            return "{\n" .. Inner .. table.concat(Parts, Separator) .. "\n" .. Indent .. "}"
        end
        return "{" .. table.concat(Parts, Separator) .. "}"
    end
    return "nil --[[" .. Kind .. ": " .. tostring(Value) .. "]]"
end

local function BuildFireSnippet(Remote, Method, Args)
    local Lines = { "local args = {" }
    local Count = Args.n or #Args
    for Index = 1, Count do
        table.insert(Lines, "\t" .. ToCode(Args[Index], "\t") .. ",")
    end
    table.insert(Lines, "}")
    local Unpack = Count > 0 and ("unpack(args, 1, " .. Count .. ")") or ""
    table.insert(Lines, PathOf(Remote) .. ":" .. Method .. "(" .. Unpack .. ")")
    return table.concat(Lines, "\n")
end

-- Hàm hash nhanh DJB2 32-bit bằng số nguyên Luau để so sánh file thay đổi/không đổi
local function SimpleHash(Str)
    if type(Str) ~= "string" then return "00000000" end
    local Hash = 5381
    for Index = 1, #Str do
        Hash = ((Hash * 33) + string.byte(Str, Index)) % 4294967296
    end
    return string.format("%08x", Hash)
end

-- JSON Encoder an toàn có định dạng pretty (tự xử lý NaN/Inf/cyclic/Instance/non-string key)
local function JsonEscapeString(Str)
    Str = tostring(Str)
    Str = string.gsub(Str, "\\", "\\\\")
    Str = string.gsub(Str, '"', '\\"')
    Str = string.gsub(Str, "\b", "\\b")
    Str = string.gsub(Str, "\f", "\\f")
    Str = string.gsub(Str, "\n", "\\n")
    Str = string.gsub(Str, "\r", "\\r")
    Str = string.gsub(Str, "\t", "\\t")
    Str = string.gsub(Str, "[%z\1-\31]", function(Ch)
        return string.format("\\u%04x", string.byte(Ch))
    end)
    return '"' .. Str .. '"'
end

local function JsonEncodeValue(Value, Pretty, Depth, Seen)
    local Kind = typeof(Value)
    if Value == nil then
        return "null"
    elseif Kind == "boolean" then
        return Value and "true" or "false"
    elseif Kind == "number" then
        if Value ~= Value or Value == math.huge or Value == -math.huge then
            return "null"
        end
        return string.format("%.10g", Value)
    elseif Kind == "string" then
        return JsonEscapeString(Value)
    elseif Kind == "Instance" then
        return JsonEscapeString(SafeFullName(Value))
    elseif Kind == "table" then
        Seen = Seen or {}
        if Seen[Value] then return JsonEscapeString("[cyclic]") end
        Seen[Value] = true

        local Keys = {}
        local IsArray = true
        local MaxIdx = 0
        local Count = 0
        for K in pairs(Value) do
            Count += 1
            table.insert(Keys, K)
            if type(K) ~= "number" or K < 1 or math.floor(K) ~= K then
                IsArray = false
            elseif K > MaxIdx then
                MaxIdx = K
            end
        end
        if Count == 0 then
            Seen[Value] = nil
            return "[]"
        end
        if IsArray and MaxIdx ~= Count then
            IsArray = false
        end

        local Pad = Pretty and string.rep("  ", Depth) or ""
        local ChildPad = Pretty and string.rep("  ", Depth + 1) or ""
        local Sep = Pretty and ",\n" or ","
        local Parts = {}

        if IsArray then
            for Index = 1, MaxIdx do
                table.insert(Parts, ChildPad .. JsonEncodeValue(Value[Index], Pretty, Depth + 1, Seen))
            end
            Seen[Value] = nil
            if Pretty then
                return "[\n" .. table.concat(Parts, Sep) .. "\n" .. Pad .. "]"
            end
            return "[" .. table.concat(Parts, Sep) .. "]"
        else
            table.sort(Keys, function(A, B) return tostring(A) < tostring(B) end)
            for _, K in ipairs(Keys) do
                local EncKey = JsonEscapeString(tostring(K))
                local EncVal = JsonEncodeValue(Value[K], Pretty, Depth + 1, Seen)
                local Colon = Pretty and ": " or ":"
                table.insert(Parts, ChildPad .. EncKey .. Colon .. EncVal)
            end
            Seen[Value] = nil
            if Pretty then
                return "{\n" .. table.concat(Parts, Sep) .. "\n" .. Pad .. "}"
            end
            return "{" .. table.concat(Parts, Sep) .. "}"
        end
    else
        return JsonEscapeString(tostring(Value))
    end
end

local function SafeJsonEncode(Data, Pretty)
    if Pretty == false and EnvCaps.httpJson then
        local Ok, Encoded = pcall(function()
            return HttpService:JSONEncode(Data)
        end)
        if Ok and type(Encoded) == "string" then
            return Encoded
        end
    end
    return JsonEncodeValue(Data, Pretty ~= false, 0, {})
end

local function MakeDebounced(DelaySec, Callback)
    local Token = 0
    return function(...)
        Token += 1
        local MyToken = Token
        local Args = table.pack(...)
        task.delay(DelaySec, function()
            if ResourceManager.Alive and MyToken == Token then
                Callback(table.unpack(Args, 1, Args.n))
            end
        end)
    end
end

local function FormatIsoNow(UnixTime)
    local T = UnixTime or os.time()
    local Ok, Str = pcall(os.date, "%Y-%m-%dT%H:%M:%S", T)
    return Ok and Str or tostring(T)
end

local function FormatBytes(Bytes)
    if type(Bytes) ~= "number" then return "0 B" end
    if Bytes < 1024 then return string.format("%d B", Bytes) end
    if Bytes < 1024 * 1024 then return string.format("%.1f KB", Bytes / 1024) end
    return string.format("%.2f MB", Bytes / (1024 * 1024))
end

local function CopyToClipboard(Text)
    local CopyFn = GetClipboardFn()
    if not CopyFn then return false end
    return pcall(CopyFn, Text)
end

-- ============================================================================
-- 5. UI HELPERS & ANIMATION
-- ============================================================================
local function New(Class, Properties, Parent)
    local Object = Instance.new(Class)
    if Properties then
        for Key, Value in pairs(Properties) do
            Object[Key] = Value
        end
    end
    Object.Parent = Parent
    return Object
end

local function AddStroke(Parent, Color, Thickness, Transparency)
    return New("UIStroke", {
        Color = Color or Theme.Border,
        Thickness = Thickness or 1,
        Transparency = Transparency or 0,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
    }, Parent)
end

local function AddCorner(Parent, Radius)
    return New("UICorner", { CornerRadius = UDim.new(0, Radius or 6) }, Parent)
end

local function Tween(Object, Props, Duration, Style)
    if not TweenService or not Object then return end
    local Ok, Tw = pcall(function()
        return TweenService:Create(
            Object,
            TweenInfo.new(Duration or 0.16, Style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
            Props
        )
    end)
    if Ok and Tw then
        pcall(function() Tw:Play() end)
    end
end

local function MakeButton(Parent, Text, ButtonWidth, Callback, CustomColor, ButtonHeight)
    local BgColor = CustomColor or Theme.Button
    local Button = New("TextButton", {
        Size = UDim2.fromOffset(ButtonWidth, ButtonHeight or 24),
        BackgroundColor3 = BgColor,
        BorderSizePixel = 0,
        Text = Text,
        Font = Enum.Font.GothamMedium,
        TextSize = 11,
        TextColor3 = Theme.Text,
        AutoButtonColor = true,
    }, Parent)
    AddCorner(Button, 6)
    AddStroke(Button, Theme.Border, 1, 0.45)
    if Callback then
        ResourceManager.Connect(Button.Activated, Callback)
    end
    return Button
end

-- ============================================================================
-- 6. KHỞI TẠO SCREENGUI & CỬA SỔ CHÍNH (RESPONSIVE + ANIMATED)
-- ============================================================================
local Gui = New("ScreenGui", {
    Name = "DebugConsole",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    DisplayOrder = 1000,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, nil)

local ParentOk = pcall(function()
    if EnvCaps.gethui then
        Gui.Parent = gethui()
    else
        Gui.Parent = game:GetService("CoreGui")
    end
end)
if not ParentOk or not Gui.Parent then
    if LocalPlayer then
        local OkPg, Pg = pcall(function() return LocalPlayer:WaitForChild("PlayerGui", 5) end)
        if OkPg and Pg then Gui.Parent = Pg end
    end
end

local function GetViewportSize()
    local Cam = workspace.CurrentCamera
    if Cam then
        local Ok, Sz = pcall(function() return Cam.ViewportSize end)
        if Ok and Sz.X > 0 and Sz.Y > 0 then
            return Sz
        end
    end
    return Vector2.new(1280, 720)
end

local Viewport = GetViewportSize()
local CurrentWidth = math.min(Config.WINDOW_WIDTH, math.max(Config.MIN_WIDTH, Viewport.X - 20))
local CurrentHeight = math.min(Config.WINDOW_HEIGHT, math.max(Config.MIN_HEIGHT, Viewport.Y - 60))

local Window = New("Frame", {
    Name = "MainWindow",
    Size = UDim2.fromOffset(CurrentWidth, CurrentHeight),
    Position = UDim2.fromOffset(math.max(8, math.floor((Viewport.X - CurrentWidth) / 2)), 40),
    BackgroundColor3 = Theme.Window,
    BorderSizePixel = 0,
    Active = true,
    ClipsDescendants = true,
}, Gui)
AddCorner(Window, 10)
AddStroke(Window, Theme.Border, 1.2, 0.1)

-- Thanh tiêu đề
local TitleBar = New("Frame", {
    Name = "TitleBar",
    Size = UDim2.new(1, 0, 0, 36),
    BackgroundColor3 = Theme.Title,
    BorderSizePixel = 0,
}, Window)
AddCorner(TitleBar, 10)

New("Frame", {
    Position = UDim2.new(0, 0, 1, -10),
    Size = UDim2.new(1, 0, 0, 10),
    BackgroundColor3 = Theme.Title,
    BorderSizePixel = 0,
}, TitleBar)

New("Frame", {
    Position = UDim2.new(0, 0, 1, -1),
    Size = UDim2.new(1, 0, 0, 1),
    BackgroundColor3 = Theme.Border,
    BorderSizePixel = 0,
    ZIndex = 2,
}, TitleBar)

local StatusDot = New("Frame", {
    Position = UDim2.fromOffset(12, 13),
    Size = UDim2.fromOffset(10, 10),
    BackgroundColor3 = Theme.Fire,
    BorderSizePixel = 0,
}, TitleBar)
AddCorner(StatusDot, 5)

local TitleLabel = New("TextLabel", {
    Size = UDim2.new(0, 150, 1, 0),
    Position = UDim2.fromOffset(28, 0),
    BackgroundTransparency = 1,
    Text = "Debug Console",
    Font = Enum.Font.GothamBold,
    TextSize = 13,
    TextColor3 = Theme.Text,
    TextXAlignment = Enum.TextXAlignment.Left,
}, TitleBar)

New("TextLabel", {
    Size = UDim2.new(0, 38, 0, 16),
    Position = UDim2.fromOffset(124, 10),
    BackgroundColor3 = Theme.ButtonOn,
    BackgroundTransparency = 0.72,
    Text = "v" .. VERSION,
    Font = Enum.Font.Code,
    TextSize = 10,
    TextColor3 = Theme.Info,
}, TitleBar)
do
    local Badge = TitleBar:GetChildren()[#TitleBar:GetChildren()]
    if Badge then AddCorner(Badge, 4) end
end

local StatsBadge = New("Frame", {
    Position = UDim2.fromOffset(168, 7),
    Size = UDim2.new(1, -278, 0, 22),
    BackgroundColor3 = Theme.Panel,
    BorderSizePixel = 0,
}, TitleBar)
AddCorner(StatsBadge, 5)
AddStroke(StatsBadge, Theme.BorderSoft, 1, 0.2)

local StatsLabel = New("TextLabel", {
    Size = UDim2.new(1, -12, 1, 0),
    Position = UDim2.fromOffset(6, 0),
    BackgroundTransparency = 1,
    Text = "Đang khởi tạo thông số...",
    Font = Enum.Font.Code,
    TextSize = 11,
    TextColor3 = Theme.Muted,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
}, StatsBadge)

local DestroyAllConsole -- forward decl

local UnloadButton = MakeButton(TitleBar, "⏻", 26, function()
    if DestroyAllConsole then DestroyAllConsole() end
end, Theme.SurfaceAlt, 24)
UnloadButton.Position = UDim2.new(1, -98, 0, 6)
UnloadButton.TextSize = 13
UnloadButton.TextColor3 = Theme.Error

local MinimizeButton = MakeButton(TitleBar, "—", 26, nil, Theme.Button, 24)
MinimizeButton.Position = UDim2.new(1, -66, 0, 6)
MinimizeButton.TextSize = 13

local CloseButton = MakeButton(TitleBar, "×", 26, function()
    Window.Visible = false
end, Theme.ButtonDanger, 24)
CloseButton.Position = UDim2.new(1, -34, 0, 6)
CloseButton.TextSize = 15
CloseButton.Font = Enum.Font.GothamBold

-- Vùng thân chính
local Body = New("Frame", {
    Position = UDim2.fromOffset(8, 42),
    Size = UDim2.new(1, -16, 1, -72),
    BackgroundTransparency = 1,
}, Window)

local TabBar = New("ScrollingFrame", {
    Size = UDim2.new(1, 0, 0, 30),
    BackgroundColor3 = Theme.Panel,
    BorderSizePixel = 0,
    ScrollBarThickness = 0,
    ScrollingDirection = Enum.ScrollingDirection.X,
    AutomaticCanvasSize = Enum.AutomaticSize.X,
    CanvasSize = UDim2.new(),
}, Body)
AddCorner(TabBar, 7)
AddStroke(TabBar, Theme.BorderSoft, 1, 0.2)
New("UIPadding", {
    PaddingLeft = UDim.new(0, 4),
    PaddingRight = UDim.new(0, 4),
    PaddingTop = UDim.new(0, 3),
    PaddingBottom = UDim.new(0, 3),
}, TabBar)
New("UIListLayout", {
    FillDirection = Enum.FillDirection.Horizontal,
    Padding = UDim.new(0, 4),
    SortOrder = Enum.SortOrder.LayoutOrder,
    VerticalAlignment = Enum.VerticalAlignment.Center,
}, TabBar)

local Content = New("Frame", {
    Position = UDim2.fromOffset(0, 36),
    Size = UDim2.new(1, 0, 1, -36),
    BackgroundTransparency = 1,
}, Body)

-- Thanh trạng thái / Toast phía dưới
local StatusBar = New("Frame", {
    Position = UDim2.new(0, 8, 1, -26),
    Size = UDim2.new(1, -32, 0, 20),
    BackgroundColor3 = Theme.Panel,
    BorderSizePixel = 0,
}, Window)
AddCorner(StatusBar, 5)
AddStroke(StatusBar, Theme.BorderSoft, 1, 0.35)

local ToastDot = New("Frame", {
    Position = UDim2.fromOffset(7, 7),
    Size = UDim2.fromOffset(6, 6),
    BackgroundColor3 = Theme.Muted,
    BorderSizePixel = 0,
}, StatusBar)
AddCorner(ToastDot, 3)

local ToastLabel = New("TextLabel", {
    Position = UDim2.fromOffset(19, 0),
    Size = UDim2.new(1, -26, 1, 0),
    BackgroundTransparency = 1,
    Text = "Sẵn sàng • Advanced Debug Console v" .. VERSION,
    Font = Enum.Font.Gotham,
    TextSize = 11,
    TextColor3 = Theme.Muted,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
}, StatusBar)

local ResizeHandle = New("TextButton", {
    Position = UDim2.new(1, -20, 1, -22),
    Size = UDim2.fromOffset(16, 16),
    BackgroundTransparency = 1,
    Text = "◢",
    Font = Enum.Font.SourceSans,
    TextSize = 13,
    TextColor3 = Theme.Dim,
    AutoButtonColor = false,
}, Window)

local ToastId = 0
local function Toast(Text, Color, Duration)
    if not ResourceManager.Alive then return end
    ToastId += 1
    local Id = ToastId
    local Accent = Color or Theme.Fire
    ToastLabel.TextColor3 = Accent
    ToastDot.BackgroundColor3 = Accent
    ToastLabel.Text = tostring(Text)
    if Duration ~= 0 then
        task.delay(Duration or 2.8, function()
            if ResourceManager.Alive and ToastId == Id then
                ToastLabel.Text = "Sẵn sàng • Nhấn dòng để sao chép • ⏻ để gỡ console"
                ToastLabel.TextColor3 = Theme.Muted
                ToastDot.BackgroundColor3 = Theme.Muted
            end
        end)
    end
end

local function Copy(Text, Label)
    if CopyToClipboard(Text) then
        Toast("Đã chép: " .. tostring(Label or "nội dung"), Theme.Fire, 2.2)
        return true
    else
        Toast("Môi trường không hỗ trợ setclipboard", Theme.Error, 3)
        return false
    end
end

-- ============================================================================
-- 7. KÉO THẢ, KÉO GIÃN, THU NHỎ & RESPONSIVE (CÓ QUẢN LÝ CONNECTION)
-- ============================================================================
local function ClampWindowPosition(Pos, WinSize)
    local Vp = GetViewportSize()
    local MaxX = math.max(0, Vp.X - 60)
    local MaxY = math.max(0, Vp.Y - 36)
    local X = math.clamp(Pos.X.Offset, -WinSize.X + 80, MaxX)
    local Y = math.clamp(Pos.Y.Offset, 0, MaxY)
    return UDim2.fromOffset(X, Y)
end

local function MakeDraggable(Handle, Target, ClampSizeFn)
    local Dragging = false
    local StartInput, StartPosition
    local EndConn = nil

    ResourceManager.Connect(Handle.InputBegan, function(Input)
        if Input.UserInputType == Enum.UserInputType.MouseButton1 or Input.UserInputType == Enum.UserInputType.Touch then
            Dragging = true
            StartInput = Input.Position
            StartPosition = Target.Position
            if EndConn then
                pcall(function() EndConn:Disconnect() end)
                EndConn = nil
            end
            EndConn = Input.Changed:Connect(function()
                if Input.UserInputState == Enum.UserInputState.End then
                    Dragging = false
                    if EndConn then
                        pcall(function() EndConn:Disconnect() end)
                        EndConn = nil
                    end
                end
            end)
        end
    end)

    ResourceManager.AddCleanup(function()
        if EndConn then
            pcall(function() EndConn:Disconnect() end)
            EndConn = nil
        end
    end)

    ResourceManager.Connect(UserInputService.InputChanged, function(Input)
        if Dragging and (Input.UserInputType == Enum.UserInputType.MouseMovement or Input.UserInputType == Enum.UserInputType.Touch) then
            local Delta = Input.Position - StartInput
            local NewPos = UDim2.new(
                StartPosition.X.Scale, StartPosition.X.Offset + Delta.X,
                StartPosition.Y.Scale, StartPosition.Y.Offset + Delta.Y
            )
            if ClampSizeFn then
                NewPos = ClampWindowPosition(NewPos, ClampSizeFn())
            end
            Target.Position = NewPos
        end
    end)
end

MakeDraggable(TitleBar, Window, function()
    return Vector2.new(CurrentWidth, CurrentHeight)
end)

do
    local Resizing = false
    local StartInput, StartW, StartH
    local EndConn = nil
    ResourceManager.Connect(ResizeHandle.InputBegan, function(Input)
        if Input.UserInputType == Enum.UserInputType.MouseButton1 or Input.UserInputType == Enum.UserInputType.Touch then
            Resizing = true
            StartInput = Input.Position
            StartW = CurrentWidth
            StartH = CurrentHeight
            if EndConn then
                pcall(function() EndConn:Disconnect() end)
                EndConn = nil
            end
            EndConn = Input.Changed:Connect(function()
                if Input.UserInputState == Enum.UserInputState.End then
                    Resizing = false
                    if EndConn then
                        pcall(function() EndConn:Disconnect() end)
                        EndConn = nil
                    end
                end
            end)
        end
    end)
    ResourceManager.AddCleanup(function()
        if EndConn then
            pcall(function() EndConn:Disconnect() end)
            EndConn = nil
        end
    end)
    ResourceManager.Connect(UserInputService.InputChanged, function(Input)
        if Resizing and (Input.UserInputType == Enum.UserInputType.MouseMovement or Input.UserInputType == Enum.UserInputType.Touch) then
            local Delta = Input.Position - StartInput
            local Vp = GetViewportSize()
            CurrentWidth = math.clamp(StartW + Delta.X, Config.MIN_WIDTH, math.max(Config.MIN_WIDTH, Vp.X - 16))
            CurrentHeight = math.clamp(StartH + Delta.Y, Config.MIN_HEIGHT, math.max(Config.MIN_HEIGHT, Vp.Y - 24))
            Window.Size = UDim2.fromOffset(CurrentWidth, CurrentHeight)
        end
    end)
end

local Minimized = false
ResourceManager.Connect(MinimizeButton.Activated, function()
    Minimized = not Minimized
    MinimizeButton.Text = Minimized and "□" or "—"
    if Minimized then
        Body.Visible = false
        StatusBar.Visible = false
        ResizeHandle.Visible = false
        Tween(Window, { Size = UDim2.fromOffset(CurrentWidth, 36) }, 0.16)
    else
        Tween(Window, { Size = UDim2.fromOffset(CurrentWidth, CurrentHeight) }, 0.18)
        task.delay(0.06, function()
            if ResourceManager.Alive and not Minimized then
                Body.Visible = true
                StatusBar.Visible = true
                ResizeHandle.Visible = true
            end
        end)
    end
end)

-- Tự co giãn khi xoay màn hình / đổi ViewportSize (hỗ trợ điện thoại)
local function BindResponsiveCamera()
    local Cam = workspace.CurrentCamera
    if not Cam then return end
    ResourceManager.Connect(Cam:GetPropertyChangedSignal("ViewportSize"), function()
        local Vp = GetViewportSize()
        local Narrow = Vp.X < 620
        StatsBadge.Visible = not Narrow
        TitleLabel.Size = Narrow and UDim2.new(1, -180, 1, 0) or UDim2.new(0, 150, 1, 0)
        CurrentWidth = math.clamp(CurrentWidth, Config.MIN_WIDTH, math.max(Config.MIN_WIDTH, Vp.X - 12))
        CurrentHeight = math.clamp(CurrentHeight, Config.MIN_HEIGHT, math.max(Config.MIN_HEIGHT, Vp.Y - 28))
        Window.Size = Minimized and UDim2.fromOffset(CurrentWidth, 36) or UDim2.fromOffset(CurrentWidth, CurrentHeight)
        Window.Position = ClampWindowPosition(Window.Position, Vector2.new(CurrentWidth, CurrentHeight))
    end)
end
BindResponsiveCamera()

-- Nút nổi mở nhanh (Launcher)
local Launcher = New("TextButton", {
    Name = "DebugLauncher",
    Size = UDim2.fromOffset(62, 30),
    Position = UDim2.fromOffset(12, 8),
    BackgroundColor3 = Theme.Title,
    BorderSizePixel = 0,
    Text = "  DBG",
    Font = Enum.Font.GothamBold,
    TextSize = 12,
    TextColor3 = Theme.Text,
    Active = true,
}, Gui)
AddCorner(Launcher, 8)
AddStroke(Launcher, Theme.ButtonOn, 1.3, 0.15)
local LauncherDot = New("Frame", {
    Position = UDim2.fromOffset(9, 11),
    Size = UDim2.fromOffset(8, 8),
    BackgroundColor3 = Theme.ButtonOn,
    BorderSizePixel = 0,
}, Launcher)
AddCorner(LauncherDot, 4)

ResourceManager.Connect(Launcher.Activated, function()
    Window.Visible = not Window.Visible
    if Window.Visible then
        Window.Position = ClampWindowPosition(Window.Position, Vector2.new(CurrentWidth, CurrentHeight))
    end
end)
MakeDraggable(Launcher, Launcher, function()
    return Vector2.new(62, 30)
end)

-- ============================================================================
-- 8. HỆ THỐNG TAB, PANEL, TOOLBAR & ROW CHUNG
-- ============================================================================
local Panels = {}
local TabButtons = {}
local TabLabels = {}
local ActiveTab = nil
local TabSwitchCallbacks = {}

local function UpdateTabLabel(Name, Count)
    local Button = TabButtons[Name]
    local Base = TabLabels[Name] or Name
    if not Button then return end
    if Count and Count > 0 then
        Button.Text = string.format("%s (%d)", Base, Count)
    else
        Button.Text = Base
    end
end

local function SelectTab(Name)
    ActiveTab = Name
    for PanelName, Panel in pairs(Panels) do
        local IsActive = PanelName == Name
        Panel.Frame.Visible = IsActive
        local Btn = TabButtons[PanelName]
        if Btn then
            Tween(Btn, {
                BackgroundColor3 = IsActive and Theme.ButtonOn or Theme.Button,
                TextColor3 = IsActive and Color3.new(1, 1, 1) or Theme.Text,
            }, 0.14)
            local Indicator = Btn:FindFirstChild("ActiveBar")
            if Indicator then Indicator.Visible = IsActive end
        end
    end
    local Cb = TabSwitchCallbacks[Name]
    if Cb then pcall(Cb) end
end

local RowOrder = 0

local function Matches(Panel, Row)
    if Panel.Query ~= "" and not string.find(Row.Lower, Panel.Query, 1, true) then
        return false
    end
    if Panel.Filter and not Panel.Filter(Row) then
        return false
    end
    return true
end

local function Refilter(Panel)
    local Shown = 0
    for _, Row in ipairs(Panel.Rows) do
        local Visible = Matches(Panel, Row)
        Row.Frame.Visible = Visible
        if Visible then Shown += 1 end
    end
    return Shown
end

local function ScrollToEnd(Panel)
    if not Panel.AutoScroll then return end
    task.defer(function()
        if ResourceManager.Alive and Panel.Scroll and Panel.Scroll.Parent then
            Panel.Scroll.CanvasPosition = Vector2.new(0, Panel.Scroll.AbsoluteCanvasSize.Y)
        end
    end)
end

local function AddRow(Panel, Text, Color, CopyText, Meta, Actions)
    RowOrder += 1
    local IsAlt = (#Panel.Rows % 2) == 1
    local BaseBg = IsAlt and Theme.RowAlt or Theme.Panel

    local Frame = New("Frame", {
        Size = UDim2.new(1, -6, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = BaseBg,
        BorderSizePixel = 0,
        LayoutOrder = RowOrder,
    }, Panel.Scroll)
    AddCorner(Frame, 4)

    local AccentBar = New("Frame", {
        Position = UDim2.fromOffset(0, 2),
        Size = UDim2.new(0, 3, 1, -4),
        BackgroundColor3 = Color,
        BorderSizePixel = 0,
    }, Frame)

    local ActionList = {}
    if Actions then
        if Actions.Text then
            ActionList = { Actions }
        else
            ActionList = Actions
        end
    end

    local RightPad = 0
    for _, Act in ipairs(ActionList) do
        RightPad += (Act.Width or 46) + 4
    end

    local Main = New("TextButton", {
        Position = UDim2.fromOffset(5, 0),
        Size = UDim2.new(1, -(8 + RightPad), 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = Text,
        Font = Enum.Font.Code,
        TextSize = 11,
        TextColor3 = Color,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        TextWrapped = true,
        AutoButtonColor = false,
    }, Frame)
    New("UIPadding", {
        PaddingLeft = UDim.new(0, 4),
        PaddingRight = UDim.new(0, 4),
        PaddingTop = UDim.new(0, 3),
        PaddingBottom = UDim.new(0, 3),
    }, Main)

    local Row = {
        Frame = Frame,
        Main = Main,
        AccentBar = AccentBar,
        Lower = string.lower(Text),
        Copy = CopyText or Text,
        Meta = Meta or {},
        BaseBg = BaseBg,
    }

    Main.MouseEnter:Connect(function()
        if Frame.Parent then
            Frame.BackgroundColor3 = Theme.RowHover
        end
    end)
    Main.MouseLeave:Connect(function()
        if Frame.Parent then
            Frame.BackgroundColor3 = Row.Meta.Pinned and Theme.RowPinned or Row.BaseBg
        end
    end)
    Main.Activated:Connect(function()
        local Preview = string.sub(string.gsub(Row.Copy, "%s+", " "), 1, 42)
        Copy(Row.Copy, Preview)
    end)

    local OffsetRight = 4
    for Index = #ActionList, 1, -1 do
        local Act = ActionList[Index]
        local W = Act.Width or 46
        local Btn = MakeButton(Frame, Act.Text, W, function()
            if Act.Callback then Act.Callback(Row, Btn) end
        end, Act.Color or Theme.Button, 20)
        Btn.Position = UDim2.new(1, -(OffsetRight + W), 0, 2)
        Btn.TextSize = 10
        if Act.TextColor then Btn.TextColor3 = Act.TextColor end
        OffsetRight += W + 4
        if Act.Key then Row[Act.Key] = Btn end
    end

    table.insert(Panel.Rows, Row)
    if #Panel.Rows > Config.MAX_ROWS then
        local EvictIdx = nil
        for I, Candidate in ipairs(Panel.Rows) do
            if not Candidate.Meta.Pinned then
                EvictIdx = I
                break
            end
        end
        EvictIdx = EvictIdx or 1
        local Oldest = table.remove(Panel.Rows, EvictIdx)
        local OldestKey = Oldest.Meta.Key
        if OldestKey and Panel.Dedup[OldestKey] == Oldest then
            Panel.Dedup[OldestKey] = nil
        end
        if Oldest.Frame then Oldest.Frame:Destroy() end
    end
    Frame.Visible = Matches(Panel, Row)
    if Frame.Visible then ScrollToEnd(Panel) end
    return Row
end

local function ClearRows(Panel)
    for _, Row in ipairs(Panel.Rows) do
        if Row.Frame then Row.Frame:Destroy() end
    end
    Panel.Rows = {}
    Panel.Dedup = {}
end

local function VisibleLines(Panel)
    local Lines = {}
    for _, Row in ipairs(Panel.Rows) do
        if Row.Frame and Row.Frame.Visible then
            table.insert(Lines, Row.Copy)
        end
    end
    return Lines
end

local function CopyAllRows(Panel, Label)
    local Lines = VisibleLines(Panel)
    if #Lines == 0 then
        Toast("Không có dòng nào để chép", Theme.Warning)
        return
    end
    Copy(table.concat(Lines, "\n"), Label .. " (" .. #Lines .. " dòng)")
end

local function BuildPanel(Name, Label, TabWidth, ToolbarHeight, FooterHeight)
    local Frame = New("Frame", {
        Name = Name .. "Panel",
        Size = UDim2.fromScale(1, 1),
        BackgroundTransparency = 1,
        Visible = false,
    }, Content)

    local BarHeight = ToolbarHeight or 30
    local FootH = FooterHeight or 0

    local Toolbar = New("ScrollingFrame", {
        Size = UDim2.new(1, 0, 0, BarHeight),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 0,
        ScrollingDirection = Enum.ScrollingDirection.X,
        AutomaticCanvasSize = Enum.AutomaticSize.X,
        CanvasSize = UDim2.new(),
    }, Frame)
    New("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        Padding = UDim.new(0, 4),
        SortOrder = Enum.SortOrder.LayoutOrder,
        VerticalAlignment = Enum.VerticalAlignment.Center,
    }, Toolbar)

    local ScrollHeightOffset = BarHeight + 4 + (FootH > 0 and (FootH + 4) or 0)
    local Scroll = New("ScrollingFrame", {
        Position = UDim2.fromOffset(0, BarHeight + 4),
        Size = UDim2.new(1, 0, 1, -ScrollHeightOffset),
        BackgroundColor3 = Theme.Panel,
        BorderSizePixel = 0,
        ScrollBarThickness = 6,
        ScrollBarImageColor3 = Theme.Border,
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        CanvasSize = UDim2.new(),
    }, Frame)
    AddCorner(Scroll, 7)
    AddStroke(Scroll, Theme.BorderSoft, 1, 0.25)
    New("UIPadding", {
        PaddingLeft = UDim.new(0, 4),
        PaddingRight = UDim.new(0, 4),
        PaddingTop = UDim.new(0, 4),
        PaddingBottom = UDim.new(0, 4),
    }, Scroll)
    New("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 2),
    }, Scroll)

    local Footer, FooterLabel
    if FootH > 0 then
        Footer = New("Frame", {
            Position = UDim2.new(0, 0, 1, -FootH),
            Size = UDim2.new(1, 0, 0, FootH),
            BackgroundColor3 = Theme.Surface,
            BorderSizePixel = 0,
        }, Frame)
        AddCorner(Footer, 5)
        AddStroke(Footer, Theme.BorderSoft, 1, 0.35)
        FooterLabel = New("TextLabel", {
            Position = UDim2.fromOffset(8, 0),
            Size = UDim2.new(1, -16, 1, 0),
            BackgroundTransparency = 1,
            Text = "",
            Font = Enum.Font.Code,
            TextSize = 11,
            TextColor3 = Theme.Muted,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
        }, Footer)
    end

    local Panel = {
        Name = Name,
        Label = Label or Name,
        Frame = Frame,
        Toolbar = Toolbar,
        Scroll = Scroll,
        Footer = Footer,
        FooterLabel = FooterLabel,
        Rows = {},
        Dedup = {},
        AutoScroll = true,
        Query = "",
        Filter = nil,
    }
    Panels[Name] = Panel
    TabLabels[Name] = Label or Name

    local Tab = MakeButton(TabBar, Label or Name, TabWidth or 106, function()
        SelectTab(Name)
    end, Theme.Button, 24)
    Tab.LayoutOrder = #TabBar:GetChildren()
    local ActiveBar = New("Frame", {
        Name = "ActiveBar",
        Position = UDim2.new(0, 8, 1, -2),
        Size = UDim2.new(1, -16, 0, 2),
        BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0,
        Visible = false,
    }, Tab)
    AddCorner(ActiveBar, 1)
    TabButtons[Name] = Tab
    return Panel
end

local function ToolbarButton(Parent, Text, ButtonWidth, Callback, CustomColor, Order)
    local Target = (typeof(Parent) == "table" and Parent.Toolbar) or Parent
    local Button = MakeButton(Target, Text, ButtonWidth, Callback, CustomColor, 24)
    Button.LayoutOrder = Order or #Target:GetChildren()
    return Button
end

local function MakeSearchBox(Parent, Placeholder, Width, OnChanged, Order)
    local Holder = New("Frame", {
        Size = UDim2.fromOffset(Width or 165, 24),
        BackgroundColor3 = Theme.Panel,
        BorderSizePixel = 0,
        LayoutOrder = Order or 1000,
    }, Parent)
    AddCorner(Holder, 6)
    AddStroke(Holder, Theme.Border, 1, 0.25)

    local Box = New("TextBox", {
        Position = UDim2.fromOffset(7, 0),
        Size = UDim2.new(1, -28, 1, 0),
        BackgroundTransparency = 1,
        Text = "",
        PlaceholderText = Placeholder or "Tìm kiếm...",
        PlaceholderColor3 = Theme.Dim,
        ClearTextOnFocus = false,
        Font = Enum.Font.Gotham,
        TextSize = 11,
        TextColor3 = Theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, Holder)

    local ClearBtn = New("TextButton", {
        Position = UDim2.new(1, -20, 0, 2),
        Size = UDim2.fromOffset(18, 20),
        BackgroundTransparency = 1,
        Text = "×",
        Font = Enum.Font.GothamBold,
        TextSize = 14,
        TextColor3 = Theme.Muted,
        Visible = false,
    }, Holder)

    local DebouncedChanged = OnChanged and MakeDebounced(Config.SEARCH_DEBOUNCE_SEC, OnChanged) or nil

    ResourceManager.Connect(ClearBtn.Activated, function()
        Box.Text = ""
    end)

    ResourceManager.Connect(Box:GetPropertyChangedSignal("Text"), function()
        ClearBtn.Visible = Box.Text ~= ""
        if DebouncedChanged then
            DebouncedChanged(Box.Text)
        end
    end)

    return Box
end

local function ToolbarSearch(Panel, Width)
    return MakeSearchBox(Panel.Toolbar, "Tìm kiếm...", Width or 152, function(Text)
        Panel.Query = string.lower(Text)
        Refilter(Panel)
    end, 1000)
end

local function ToolbarAutoScroll(Panel)
    local Button
    Button = ToolbarButton(Panel, "Tự cuộn: BẬT", 94, function()
        Panel.AutoScroll = not Panel.AutoScroll
        Button.Text = Panel.AutoScroll and "Tự cuộn: BẬT" or "Tự cuộn: TẮT"
        Button.BackgroundColor3 = Panel.AutoScroll and Theme.ButtonOn or Theme.Button
    end, Theme.ButtonOn)
    return Button
end

-- Khởi tạo 8 Panel theo đúng thứ tự chuyên nghiệp
local LogPanel = BuildPanel("Log", "Nhật ký", 104, 30, 20)
local InspectorPanel = BuildPanel("Inspector", "Kiểm tra", 92, 30, 20)
local PerfPanel = BuildPanel("Perf", "Hiệu năng", 96, 30, 20)
local TreePanel = BuildPanel("Tree", "Thư mục", 100, 60, 20)
local ModulesPanel = BuildPanel("Modules", "Module", 94, 30, 20)
local RemotesPanel = BuildPanel("Remotes", "Remote", 92, 30, 20)
local FirePanel = BuildPanel("Fire", "Lệnh gửi", 98, 30, 20)
local ExportPanel = BuildPanel("Export", "Xuất file", 92, 30, 20)

-- Chuyển tiếp hàm Export Manager (sẽ định nghĩa đầy đủ ở phần cuối)
local ExportManager = {}
local InspectInstance -- forward decl
local RevealInTree -- forward decl
local SafeGetChildren -- forward decl

local function SaveRowsSimple(Panel, Name, Label)
    local Lines = VisibleLines(Panel)
    if #Lines == 0 then
        Toast("Không có dòng nào để lưu", Theme.Warning)
        return
    end
    local Stamp = os.date("%Y%m%d_%H%M%S")
    local FileName = string.format("DebugConsole_%s_%s.txt", Name, Stamp)
    local Header = table.concat({
        "========================================================",
        "  ADVANCED DEBUG CONSOLE v" .. VERSION .. " - XUẤT " .. string.upper(Label or Name),
        "  Thời gian : " .. os.date("%d/%m/%Y %H:%M:%S"),
        "  Số dòng   : " .. tostring(#Lines),
        "========================================================",
        "",
    }, "\n")
    if ExportManager.WriteSingleLegacy then
        ExportManager.WriteSingleLegacy(FileName, Header .. table.concat(Lines, "\n") .. "\n",
            string.format("Đã lưu %s (%d dòng)", FileName, #Lines))
    end
end

for Name, Panel in pairs(Panels) do
    if Name ~= "Tree" and Name ~= "Inspector" and Name ~= "Perf" and Name ~= "Export" then
        ToolbarButton(Panel, "Lưu .txt", 68, function()
            SaveRowsSimple(Panel, Name, Panel.Label)
        end, Theme.ButtonSave, 0)
    end
end




local function SanitizeFileName(Name)
    local Str = tostring(Name or "")
    Str = string.gsub(Str, '[\\/:*?"<>|%c]', "_")
    Str = string.gsub(Str, "%s+", " ")
    Str = string.gsub(Str, "^[%s._]+", "")
    Str = string.gsub(Str, "[%s._]+$", "")
    if #Str == 0 then return "Unnamed" end
    if #Str > 80 then Str = string.sub(Str, 1, 80) end
    return Str
end

local CachedGameFolderName = nil
local function GetGameFolderName()
    if CachedGameFolderName then return CachedGameFolderName end
    local RawName = nil
    local PlaceId = nil
    pcall(function() PlaceId = game.PlaceId end)
    if PlaceId and PlaceId > 0 then
        local Marketplace = SafeGetService("MarketplaceService")
        if Marketplace then
            local Ok, Info = pcall(function()
                return Marketplace:GetProductInfo(PlaceId)
            end)
            if Ok and type(Info) == "table" and type(Info.Name) == "string" and #Info.Name > 0 then
                RawName = Info.Name
            end
        end
    end
    if not RawName then
        local OkN, Gn = pcall(function() return game.Name end)
        if OkN and type(Gn) == "string" and #Gn > 0 and Gn ~= "Game" and Gn ~= "Ugc" then
            RawName = Gn
        end
    end
    if not RawName then
        RawName = (PlaceId and PlaceId > 0) and ("Place_" .. tostring(PlaceId)) or "RobloxGame"
    end
    CachedGameFolderName = SanitizeFileName(RawName)
    return CachedGameFolderName
end

-- Đóng gói context dùng chung cho các module
local Ctx = {
    SanitizeFileName = SanitizeFileName,
    GetGameFolderName = GetGameFolderName,
    VERSION = VERSION,
    DATA_SCHEMA_VERSION = DATA_SCHEMA_VERSION,
    PROJECT_NAME = PROJECT_NAME,
    EXPORT_ROOT = EXPORT_ROOT,
    SafeGetService = SafeGetService,
    Players = Players,
    LogService = LogService,
    RunService = RunService,
    UserInputService = UserInputService,
    StatsService = StatsService,
    GuiService = GuiService,
    TweenService = TweenService,
    HttpService = HttpService,
    LocalPlayer = LocalPlayer,
    Config = Config,
    Theme = Theme,
    MessageKinds = MessageKinds,
    GetClipboardFn = GetClipboardFn,
    EnvCaps = EnvCaps,
    ResourceManager = ResourceManager,
    SafeName = SafeName,
    SafeClassName = SafeClassName,
    SafeParent = SafeParent,
    IsAlive = IsAlive,
    SafeFullName = SafeFullName,
    DottedPathOf = DottedPathOf,
    PathOf = PathOf,
    EscapeBytes = EscapeBytes,
    NumberCode = NumberCode,
    ToCode = ToCode,
    BuildFireSnippet = BuildFireSnippet,
    SimpleHash = SimpleHash,
    JsonEscapeString = JsonEscapeString,
    JsonEncodeValue = JsonEncodeValue,
    SafeJsonEncode = SafeJsonEncode,
    MakeDebounced = MakeDebounced,
    FormatIsoNow = FormatIsoNow,
    FormatBytes = FormatBytes,
    CopyToClipboard = CopyToClipboard,
    New = New,
    AddStroke = AddStroke,
    AddCorner = AddCorner,
    Tween = Tween,
    MakeButton = MakeButton,
    Gui = Gui,
    ParentOk = ParentOk,
    GetViewportSize = GetViewportSize,
    Viewport = Viewport,
    CurrentWidth = CurrentWidth,
    CurrentHeight = CurrentHeight,
    Window = Window,
    TitleBar = TitleBar,
    StatusDot = StatusDot,
    TitleLabel = TitleLabel,
    StatsBadge = StatsBadge,
    StatsLabel = StatsLabel,
    UnloadButton = UnloadButton,
    MinimizeButton = MinimizeButton,
    CloseButton = CloseButton,
    Body = Body,
    TabBar = TabBar,
    Content = Content,
    StatusBar = StatusBar,
    ToastDot = ToastDot,
    ToastLabel = ToastLabel,
    ResizeHandle = ResizeHandle,
    ToastId = ToastId,
    Toast = Toast,
    Copy = Copy,
    ClampWindowPosition = ClampWindowPosition,
    MakeDraggable = MakeDraggable,
    Minimized = Minimized,
    BindResponsiveCamera = BindResponsiveCamera,
    Launcher = Launcher,
    LauncherDot = LauncherDot,
    Panels = Panels,
    TabButtons = TabButtons,
    TabLabels = TabLabels,
    ActiveTab = ActiveTab,
    TabSwitchCallbacks = TabSwitchCallbacks,
    UpdateTabLabel = UpdateTabLabel,
    SelectTab = SelectTab,
    RowOrder = RowOrder,
    Matches = Matches,
    Refilter = Refilter,
    ScrollToEnd = ScrollToEnd,
    AddRow = AddRow,
    ClearRows = ClearRows,
    VisibleLines = VisibleLines,
    CopyAllRows = CopyAllRows,
    BuildPanel = BuildPanel,
    ToolbarButton = ToolbarButton,
    MakeSearchBox = MakeSearchBox,
    ToolbarSearch = ToolbarSearch,
    ToolbarAutoScroll = ToolbarAutoScroll,
    LogPanel = LogPanel,
    InspectorPanel = InspectorPanel,
    PerfPanel = PerfPanel,
    TreePanel = TreePanel,
    ModulesPanel = ModulesPanel,
    RemotesPanel = RemotesPanel,
    FirePanel = FirePanel,
    ExportPanel = ExportPanel,
    ExportManager = ExportManager,
    SaveRowsSimple = SaveRowsSimple,
}
return Ctx
