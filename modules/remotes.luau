--!nonstrict
-- Module: Remotes (Advanced Debug Console v2.0.0)
return function(Ctx)
    local Players, Theme, EnvCaps, ResourceManager, SafeName, SafeClassName = Ctx.Players, Ctx.Theme, Ctx.EnvCaps, Ctx.ResourceManager, Ctx.SafeName, Ctx.SafeClassName
    local SafeFullName, PathOf, ToCode, BuildFireSnippet, Toast, LauncherDot = Ctx.SafeFullName, Ctx.PathOf, Ctx.ToCode, Ctx.BuildFireSnippet, Ctx.Toast, Ctx.LauncherDot
    local UpdateTabLabel, Refilter, AddRow, ClearRows, CopyAllRows, ToolbarButton = Ctx.UpdateTabLabel, Ctx.Refilter, Ctx.AddRow, Ctx.ClearRows, Ctx.CopyAllRows, Ctx.ToolbarButton
    local ToolbarSearch, ToolbarAutoScroll, RemotesPanel, FirePanel = Ctx.ToolbarSearch, Ctx.ToolbarAutoScroll, Ctx.RemotesPanel, Ctx.FirePanel
local RemoteTags = {
    RemoteEvent = "RE",
    UnreliableRemoteEvent = "URE",
    RemoteFunction = "RF",
}
local RemoteTypeFilter = "ALL"
local RemoteFilterButtons = {}
Ctx.RemoteInventory = {}
Ctx.RemoteActivityMap = {} -- [FullName] = { Count, LastMethod, LastTime }
Ctx.RemoteStats = { RE = 0, RF = 0, URE = 0, Total = 0 }

RemotesPanel.Filter = function(Row)
    if RemoteTypeFilter == "ALL" then return true end
    return Row.Meta.Tag == RemoteTypeFilter
end

local function UpdateRemoteFilterButtons()
    for Key, Btn in pairs(RemoteFilterButtons) do
        Btn.BackgroundColor3 = (RemoteTypeFilter == Key) and Theme.ButtonOn or Theme.Button
    end
end

local function UpdateRemoteFooter()
    if not RemotesPanel.FooterLabel then return end
    local ObservedCalls = 0
    for _, Stat in pairs(Ctx.RemoteActivityMap) do ObservedCalls += (Stat.Count or 0) end
    RemotesPanel.FooterLabel.Text = string.format(
        "Tổng: %d  •  RE: %d  •  RF: %d  •  URE: %d  •  Lượt quan sát: %d  •  Chế độ: Chỉ đọc (không tự gọi)",
        Ctx.RemoteStats.Total, Ctx.RemoteStats.RE, Ctx.RemoteStats.RF, Ctx.RemoteStats.URE, ObservedCalls
    )
end

Ctx.ScanRemotes = function()
    ClearRows(RemotesPanel)
    Ctx.RemoteInventory = {}
    Ctx.RemoteStats = { RE = 0, RF = 0, URE = 0, Total = 0 }

    local Roots = {}
    for _, Name in ipairs({
        "ReplicatedStorage",
        "ReplicatedFirst",
        "RobloxReplicatedStorage",
        "Workspace",
        "Players",
        "StarterPlayer",
        "StarterGui",
        "Lighting",
    }) do
        local Root = game:FindFirstChild(Name)
        if Root then table.insert(Roots, Root) end
    end

    local Found = {}
    for _, Root in ipairs(Roots) do
        local Ok, Descendants = pcall(function() return Root:GetDescendants() end)
        if Ok and type(Descendants) == "table" then
            for _, Descendant in ipairs(Descendants) do
                local ClassName = SafeClassName(Descendant)
                local Tag = RemoteTags[ClassName]
                if Tag then
                    local FullName = SafeFullName(Descendant)
                    table.insert(Found, {
                        Tag = Tag,
                        ClassName = ClassName,
                        Remote = Descendant,
                        Name = SafeName(Descendant),
                        FullName = FullName,
                        LuauPath = PathOf(Descendant),
                    })
                    Ctx.RemoteStats[Tag] = (Ctx.RemoteStats[Tag] or 0) + 1
                    Ctx.RemoteStats.Total += 1
                end
            end
        end
    end

    table.sort(Found, function(A, B) return A.FullName < B.FullName end)
    Ctx.RemoteInventory = Found

    for _, Entry in ipairs(Found) do
        local Activity = Ctx.RemoteActivityMap[Entry.FullName]
        local ActSuffix = (Activity and Activity.Count > 0) and string.format("  [x%d]", Activity.Count) or ""
        AddRow(RemotesPanel, "[" .. Entry.Tag .. "] " .. Entry.FullName .. ActSuffix, Theme.Remote, Entry.LuauPath, {
            Remote = Entry.Remote,
            Tag = Entry.Tag,
        }, {
            {
                Text = "Soi",
                Width = 38,
                Color = Theme.Button,
                Callback = function()
                    Ctx.InspectInstance(Entry.Remote, true)
                end,
            },
        })
    end

    UpdateTabLabel("Remotes", #Found)
    UpdateRemoteFooter()
    Toast("Đã quét Remote: " .. #Found .. " mục (chỉ đọc)", Theme.Remote, 2.5)
end

ToolbarButton(RemotesPanel, "Làm mới", 68, Ctx.ScanRemotes)
for _, Item in ipairs({
    { Key = "ALL", Text = "Tất cả", Width = 54 },
    { Key = "RE", Text = "RE", Width = 38 },
    { Key = "RF", Text = "RF", Width = 38 },
    { Key = "URE", Text = "URE", Width = 44 },
}) do
    local Btn = ToolbarButton(RemotesPanel, Item.Text, Item.Width, function()
        RemoteTypeFilter = Item.Key
        UpdateRemoteFilterButtons()
        Refilter(RemotesPanel)
    end)
    RemoteFilterButtons[Item.Key] = Btn
end
UpdateRemoteFilterButtons()
ToolbarButton(RemotesPanel, "Chép hết", 68, function() CopyAllRows(RemotesPanel, "Remote") end)
ToolbarSearch(RemotesPanel)

-- Tab Lệnh gửi (Fire Spy — quan sát thụ động khi executor hỗ trợ)
Ctx.SpyEnabled = true
Ctx.SpySupported = false
Ctx.SpyCount = 0
local SpyStart = os.clock()
local FireHistory = {}

local function UpdateFireFooter()
    if not FirePanel.FooterLabel then return end
    FirePanel.FooterLabel.Text = string.format(
        "Tổng quan sát: %d  •  hookmetamethod: %s  •  Chỉ ghi nhận thụ động, không chỉnh sửa hoặc gửi thay",
        Ctx.SpyCount, Ctx.SpySupported and "Hỗ trợ" or "Không hỗ trợ"
    )
end

local function LogFire(Remote, Method, Args)
    if not ResourceManager.Alive then return end
    if typeof(Remote) ~= "Instance" then return end
    local OkClass, IsRem = pcall(function()
        return Remote:IsA("RemoteEvent") or Remote:IsA("RemoteFunction") or Remote:IsA("UnreliableRemoteEvent")
    end)
    if not OkClass or not IsRem then return end

    Ctx.SpyCount += 1
    local FullName = SafeFullName(Remote)
    local Stat = Ctx.RemoteActivityMap[FullName]
    if not Stat then
        Stat = { Count = 0, LastMethod = Method, LastTime = os.time() }
        Ctx.RemoteActivityMap[FullName] = Stat
    end
    Stat.Count += 1
    Stat.LastMethod = Method
    Stat.LastTime = os.time()

    local Summary = {}
    local ArgCount = Args.n or #Args
    for Index = 1, math.min(ArgCount, 12) do
        Summary[Index] = ToCode(Args[Index], nil)
    end
    local ShortArgs = string.sub(table.concat(Summary, ", "), 1, 220)
    local Name = SafeName(Remote)
    local Elapsed = os.clock() - SpyStart
    local Text = string.format("[+%.2fs] %s:%s(%s)", Elapsed, Name, Method, ShortArgs)
    local Snippet = BuildFireSnippet(Remote, Method, Args)

    table.insert(FireHistory, {
        Time = os.time(),
        Elapsed = Elapsed,
        Name = Name,
        FullName = FullName,
        Method = Method,
        Summary = ShortArgs,
    })
    if #FireHistory > 400 then
        table.remove(FireHistory, 1)
    end

    AddRow(FirePanel, Text, Theme.Fire, Snippet, { Remote = Remote }, {
        {
            Text = "Soi",
            Width = 38,
            Color = Theme.Button,
            Callback = function() Ctx.InspectInstance(Remote, true) end,
        },
    })
    UpdateTabLabel("Fire", #FirePanel.Rows)
    UpdateFireFooter()
    UpdateRemoteFooter()
end

do
    local NewCClosure = (EnvCaps.newcclosure and newcclosure) or function(Fn) return Fn end
    if EnvCaps.hookmetamethod and EnvCaps.getnamecallmethod then
        local Success = pcall(function()
            local OldNamecall
            OldNamecall = hookmetamethod(game, "__namecall", NewCClosure(function(Self, ...)
                if ResourceManager.Alive and Ctx.SpyEnabled then
                    local Method = getnamecallmethod()
                    if Method == "FireServer" or Method == "InvokeServer" then
                        local Args = table.pack(...)
                        task.defer(function() pcall(LogFire, Self, Method, Args) end)
                    end
                end
                return OldNamecall(Self, ...)
            end))
        end)
        Ctx.SpySupported = Success
    end
end

local SpyButton
SpyButton = ToolbarButton(FirePanel, Ctx.SpySupported and "Theo dõi: BẬT" or "Theo dõi: N/A", 104, function()
    if not Ctx.SpySupported then
        Toast("Môi trường không hỗ trợ hookmetamethod", Theme.Error)
        return
    end
    Ctx.SpyEnabled = not Ctx.SpyEnabled
    SpyButton.Text = Ctx.SpyEnabled and "Theo dõi: BẬT" or "Theo dõi: TẮT"
    SpyButton.BackgroundColor3 = Ctx.SpyEnabled and Theme.ButtonOn or Theme.Button
    LauncherDot.BackgroundColor3 = Ctx.SpyEnabled and Theme.ButtonOn or Theme.Muted
end, Ctx.SpySupported and Theme.ButtonOn or Theme.Button)

ToolbarAutoScroll(FirePanel)
ToolbarButton(FirePanel, "Chép hết", 68, function() CopyAllRows(FirePanel, "Lệnh gửi") end)
ToolbarButton(FirePanel, "Xóa", 46, function()
    ClearRows(FirePanel)
    FireHistory = {}
    UpdateTabLabel("Fire", 0)
    UpdateFireFooter()
    Toast("Đã xóa danh sách lệnh gửi", Theme.Muted, 2)
end, Theme.ButtonDanger)
ToolbarSearch(FirePanel)
UpdateFireFooter()


end
