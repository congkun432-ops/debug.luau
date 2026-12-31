--!nonstrict
-- Module: Inspector (Advanced Debug Console v2.0.0)
return function(Ctx)
    local Theme, EnvCaps, ResourceManager, SafeName, SafeClassName, SafeParent = Ctx.Theme, Ctx.EnvCaps, Ctx.ResourceManager, Ctx.SafeName, Ctx.SafeClassName, Ctx.SafeParent
    local IsAlive, SafeFullName, PathOf, New, AddCorner, Toast = Ctx.IsAlive, Ctx.SafeFullName, Ctx.PathOf, Ctx.New, Ctx.AddCorner, Ctx.Toast
    local Copy, SelectTab, RowOrder, AddRow, ClearRows, ToolbarButton = Ctx.Copy, Ctx.SelectTab, Ctx.RowOrder, Ctx.AddRow, Ctx.ClearRows, Ctx.ToolbarButton
    local ToolbarSearch, InspectorPanel = Ctx.ToolbarSearch, Ctx.InspectorPanel
Ctx.InspectorTarget = nil
local InspectorWatching = false
local InspectorWatchConns = {}
local InspectorLastReport = ""

-- Danh sách Property phổ biến theo lớp (để phân biệt rõ: Đọc được / Bị khóa / Không tồn tại)
Ctx.CommonPropertiesByClass = {
    BasePart = {
        "Anchored", "CanCollide", "CanQuery", "CanTouch", "CastShadow",
        "Color", "Material", "Size", "Position", "Orientation", "CFrame",
        "Transparency", "Reflectance", "Massless", "AssemblyLinearVelocity", "AssemblyAngularVelocity",
    },
    MeshPart = { "MeshId", "TextureID", "RenderFidelity", "CollisionFidelity" },
    Model = { "PrimaryPart", "WorldPivot", "LevelOfDetail" },
    GuiObject = {
        "Visible", "Active", "Position", "Size", "AnchorPoint", "AbsolutePosition",
        "AbsoluteSize", "Rotation", "ZIndex", "LayoutOrder", "BackgroundColor3",
        "BackgroundTransparency", "BorderSizePixel", "ClipsDescendants", "AutomaticSize",
    },
    TextLabel = { "Text", "TextColor3", "TextSize", "Font", "TextWrapped", "TextScaled", "RichText", "TextTransparency" },
    TextButton = { "Text", "TextColor3", "TextSize", "Font", "AutoButtonColor", "Modal", "Selected" },
    TextBox = { "Text", "PlaceholderText", "ClearTextOnFocus", "MultiLine", "TextEditable", "TextSize", "Font" },
    ImageLabel = { "Image", "ImageColor3", "ImageTransparency", "ScaleType", "SliceCenter" },
    ImageButton = { "Image", "ImageColor3", "ImageTransparency", "ScaleType", "AutoButtonColor" },
    ScreenGui = { "Enabled", "DisplayOrder", "ResetOnSpawn", "IgnoreGuiInset", "ZIndexBehavior" },
    LuaSourceContainer = { "Disabled", "RunContext", "Source" },
    Humanoid = { "Health", "MaxHealth", "WalkSpeed", "JumpPower", "JumpHeight", "HipHeight", "AutoRotate", "RigType", "DisplayName" },
    Camera = { "CameraType", "CameraSubject", "FieldOfView", "CFrame", "Focus", "ViewportSize" },
    Sound = { "SoundId", "Playing", "Looped", "Volume", "PlaybackSpeed", "TimePosition", "TimeLength" },
    Light = { "Enabled", "Brightness", "Color", "Range", "Shadows" },
    Player = { "UserId", "DisplayName", "Team", "TeamColor", "Neutral", "AccountAge" },
    ValueBase = { "Value" },
    Tool = { "Enabled", "CanBeDropped", "RequiresHandle", "ToolTip" },
    Attachment = { "Position", "Orientation", "CFrame", "WorldPosition", "Visible" },
    ProximityPrompt = { "Enabled", "ActionText", "ObjectText", "HoldDuration", "MaxActivationDistance", "KeyboardKeyCode" },
}

local function CollectCandidateProperties(Object)
    local Map = {}
    local List = { "Name", "ClassName", "Parent", "Archivable" }
    for _, Prop in ipairs(List) do Map[Prop] = true end

    for ClassKey, Props in pairs(Ctx.CommonPropertiesByClass) do
        local Ok, IsClass = pcall(function() return Object:IsA(ClassKey) end)
        if Ok and IsClass then
            for _, Prop in ipairs(Props) do
                if not Map[Prop] then
                    Map[Prop] = true
                    table.insert(List, Prop)
                end
            end
        end
    end

    if EnvCaps.getproperties then
        local OkProps, Extra = pcall(getproperties, Object)
        if OkProps and type(Extra) == "table" then
            for K in pairs(Extra) do
                if type(K) == "string" and not Map[K] then
                    Map[K] = true
                    table.insert(List, K)
                end
            end
        end
    end

    table.sort(List)
    return List
end

-- Phân biệt rõ: READABLE | RESTRICTED (không thể đọc) | MISSING (không tồn tại)
local function SafeReadProperty(Object, PropName)
    local Ok, Val = pcall(function()
        return Object[PropName]
    end)
    if Ok then
        return "READABLE", Val, typeof(Val), nil
    end
    local ErrStr = tostring(Val)
    local LowerErr = string.lower(ErrStr)
    if string.find(LowerErr, "is not a valid member", 1, true) then
        return "MISSING", nil, "none", ErrStr
    end
    return "RESTRICTED", nil, "restricted", ErrStr
end

local function FormatInspectorValue(Val)
    local Kind = typeof(Val)
    if Kind == "Instance" then
        return SafeFullName(Val) .. " [" .. SafeClassName(Val) .. "]"
    elseif Kind == "string" then
        if #Val > 120 then
            return string.format("%q (+%d ký tự)", string.sub(Val, 1, 120), #Val - 120)
        end
        return string.format("%q", Val)
    elseif Kind == "number" or Kind == "boolean" or Kind == "nil" then
        return tostring(Val)
    else
        return tostring(Val)
    end
end

Ctx.DisconnectInspectorWatch = function()
    for Index = #InspectorWatchConns, 1, -1 do
        local Conn = InspectorWatchConns[Index]
        if Conn then pcall(function() Conn:Disconnect() end) end
        InspectorWatchConns[Index] = nil
    end
end
ResourceManager.AddCleanup(Ctx.DisconnectInspectorWatch)

Ctx.BuildInstanceSnapshot = function(Object)
    if typeof(Object) ~= "Instance" then return nil end
    local Alive = IsAlive(Object)
    local Snap = {
        Name = SafeName(Object),
        ClassName = SafeClassName(Object),
        FullName = SafeFullName(Object),
        LuauPath = PathOf(Object),
        Parent = SafeParent(Object) and SafeFullName(SafeParent(Object)) or "nil",
        Alive = Alive,
        Attributes = {},
        Properties = {},
        RestrictedProperties = {},
        MissingProperties = {},
        ChildrenCount = 0,
        DescendantsCount = nil,
        Children = {},
    }
    if not Alive then
        return Snap
    end

    local OkAttr, Attrs = pcall(function() return Object:GetAttributes() end)
    if OkAttr and type(Attrs) == "table" then
        for K, V in pairs(Attrs) do
            table.insert(Snap.Attributes, {
                Key = tostring(K),
                Type = typeof(V),
                Value = FormatInspectorValue(V),
            })
        end
        table.sort(Snap.Attributes, function(A, B) return A.Key < B.Key end)
    end

    local Props = CollectCandidateProperties(Object)
    for _, PropName in ipairs(Props) do
        local Status, Val, ValType, Err = SafeReadProperty(Object, PropName)
        if Status == "READABLE" then
            table.insert(Snap.Properties, {
                Name = PropName,
                Type = ValType,
                Value = FormatInspectorValue(Val),
            })
        elseif Status == "RESTRICTED" then
            table.insert(Snap.RestrictedProperties, {
                Name = PropName,
                Reason = Err or "Không đủ quyền đọc",
            })
        else
            table.insert(Snap.MissingProperties, PropName)
        end
    end

    local OkCh, Children = pcall(function() return Object:GetChildren() end)
    if OkCh and type(Children) == "table" then
        Snap.ChildrenCount = #Children
        local MaxShow = math.min(#Children, 60)
        for I = 1, MaxShow do
            table.insert(Snap.Children, {
                Name = SafeName(Children[I]),
                ClassName = SafeClassName(Children[I]),
                Object = Children[I],
            })
        end
    end

    local OkDesc, Desc = pcall(function() return Object:GetDescendants() end)
    if OkDesc and type(Desc) == "table" then
        Snap.DescendantsCount = #Desc
    end

    return Snap
end

local function AddInspectorHeader(Title, Color)
    RowOrder += 1
    local Header = New("Frame", {
        Size = UDim2.new(1, -6, 0, 22),
        BackgroundColor3 = Theme.SurfaceAlt,
        BorderSizePixel = 0,
        LayoutOrder = RowOrder,
    }, InspectorPanel.Scroll)
    AddCorner(Header, 4)
    New("TextLabel", {
        Position = UDim2.fromOffset(8, 0),
        Size = UDim2.new(1, -16, 1, 0),
        BackgroundTransparency = 1,
        Text = Title,
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        TextColor3 = Color or Theme.Info,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, Header)
    table.insert(InspectorPanel.Rows, {
        Frame = Header,
        Lower = string.lower(Title),
        Copy = Title,
        Meta = { Header = true },
    })
end

local function RenderInspector()
    ClearRows(InspectorPanel)
    Ctx.DisconnectInspectorWatch()

    if not Ctx.InspectorTarget then
        InspectorLastReport = ""
        AddRow(InspectorPanel, "Chưa chọn Instance. Nhấn nút [Soi] ở tab Thư mục / Module / Remote hoặc dùng Dò UI / Dò vật.",
            Theme.Muted, "", { Kind = "Info" })
        if InspectorPanel.FooterLabel then
            InspectorPanel.FooterLabel.Text = "Chưa có mục tiêu kiểm tra"
        end
        return
    end

    local Target = Ctx.InspectorTarget
    local Snap = Ctx.BuildInstanceSnapshot(Target)
    if not Snap then return end

    local ReportLines = {
        "=== INSTANCE INSPECTOR REPORT ===",
        "Name      : " .. Snap.Name,
        "ClassName : " .. Snap.ClassName,
        "FullName  : " .. Snap.FullName,
        "LuauPath  : " .. Snap.LuauPath,
        "Parent    : " .. Snap.Parent,
        "Status    : " .. (Snap.Alive and "Alive" or "DESTROYED / DETACHED"),
    }

    if not Snap.Alive then
        AddInspectorHeader("⚠ CẢNH BÁO: INSTANCE ĐÃ BỊ DESTROY HOẶC TÁCH KHỎI GAME", Theme.Error)
        AddRow(InspectorPanel, "Tên cuối: " .. Snap.Name .. " [" .. Snap.ClassName .. "]", Theme.Error, Snap.FullName, {})
        AddRow(InspectorPanel, "Đường dẫn cuối: " .. Snap.FullName, Theme.Warning, Snap.FullName, {})
        if InspectorPanel.FooterLabel then
            InspectorPanel.FooterLabel.Text = "Trạng thái: ĐÃ BỊ DESTROY"
        end
        InspectorLastReport = table.concat(ReportLines, "\n")
        return
    end

    -- 1. Tổng quan
    AddInspectorHeader("TỔNG QUAN", Theme.Info)
    AddRow(InspectorPanel, "Name: " .. Snap.Name, Theme.Text, Snap.Name, {})
    AddRow(InspectorPanel, "ClassName: " .. Snap.ClassName, Theme.Folder, Snap.ClassName, {})
    AddRow(InspectorPanel, "FullName: " .. Snap.FullName, Theme.Info, Snap.FullName, {})
    AddRow(InspectorPanel, "LuauPath: " .. Snap.LuauPath, Theme.Fire, Snap.LuauPath, {})

    local ParentObj = SafeParent(Target)
    AddRow(InspectorPanel, "Parent: " .. Snap.Parent, Theme.Muted, Snap.Parent, {}, ParentObj and {
        {
            Text = "Soi cha",
            Width = 56,
            Color = Theme.ButtonOn,
            Callback = function() Ctx.InspectInstance(ParentObj, true) end,
        },
    } or nil)

    local DescText = Snap.DescendantsCount ~= nil and tostring(Snap.DescendantsCount) or "N/A"
    AddRow(InspectorPanel, string.format("Children: %d  |  Descendants: %s", Snap.ChildrenCount, DescText),
        Theme.Text, tostring(Snap.ChildrenCount), {})

    -- 2. Attributes
    AddInspectorHeader(string.format("ATTRIBUTES (%d)", #Snap.Attributes), Theme.Module)
    if #Snap.Attributes == 0 then
        AddRow(InspectorPanel, "(Không có Attribute)", Theme.Dim, "", {})
    else
        for _, Attr in ipairs(Snap.Attributes) do
            local Line = string.format("%s [%s] = %s", Attr.Key, Attr.Type, Attr.Value)
            AddRow(InspectorPanel, Line, Theme.Module, Line, {})
            table.insert(ReportLines, "ATTR " .. Line)
        end
    end

    -- 3. Properties đọc được
    AddInspectorHeader(string.format("PROPERTIES ĐỌC ĐƯỢC (%d)", #Snap.Properties), Theme.Fire)
    for _, Prop in ipairs(Snap.Properties) do
        local Line = string.format("%s [%s] = %s", Prop.Name, Prop.Type, Prop.Value)
        AddRow(InspectorPanel, Line, Theme.Text, Line, {})
        table.insert(ReportLines, "PROP " .. Line)
    end

    -- 4. Properties không thể đọc (restricted)
    if #Snap.RestrictedProperties > 0 then
        AddInspectorHeader(string.format("PROPERTY KHÔNG THỂ ĐỌC / BỊ GIỚI HẠN (%d)", #Snap.RestrictedProperties), Theme.Warning)
        for _, Item in ipairs(Snap.RestrictedProperties) do
            local Line = string.format("%s — %s", Item.Name, Item.Reason)
            AddRow(InspectorPanel, Line, Theme.Warning, Line, {})
            table.insert(ReportLines, "RESTRICTED " .. Line)
        end
    end

    -- 5. Properties không tồn tại (chỉ hiện tóm tắt nếu có)
    if #Snap.MissingProperties > 0 then
        local Line = table.concat(Snap.MissingProperties, ", ")
        AddInspectorHeader(string.format("PROPERTY KHÔNG TỒN TẠI TRÊN CLASS (%d)", #Snap.MissingProperties), Theme.Dim)
        AddRow(InspectorPanel, Line, Theme.Dim, Line, {})
    end

    -- 6. Children trực tiếp
    AddInspectorHeader(string.format("CHILDREN TRỰC TIẾP (%d)", Snap.ChildrenCount), Theme.Folder)
    if Snap.ChildrenCount == 0 then
        AddRow(InspectorPanel, "(Không có Children)", Theme.Dim, "", {})
    else
        for _, Ch in ipairs(Snap.Children) do
            local Line = string.format("%s [%s]", Ch.Name, Ch.ClassName)
            AddRow(InspectorPanel, Line, Theme.Folder, Line, {}, {
                {
                    Text = "Soi",
                    Width = 38,
                    Color = Theme.Button,
                    Callback = function() Ctx.InspectInstance(Ch.Object, true) end,
                },
            })
        end
        if Snap.ChildrenCount > #Snap.Children then
            AddRow(InspectorPanel, string.format("... (+%d Children khác không hiển thị)", Snap.ChildrenCount - #Snap.Children), Theme.Dim, "", {})
        end
    end

    InspectorLastReport = table.concat(ReportLines, "\n")

    -- Gắn theo dõi sự kiện thay đổi thuộc tính & Destroy
    local OkDes, DesConn = pcall(function()
        return Target.Destroying:Connect(function()
            if Ctx.InspectorTarget == Target then
                Toast("Instance đang kiểm tra vừa bị Destroy: " .. Snap.Name, Theme.Error, 3.5)
                task.defer(RenderInspector)
            end
        end)
    end)
    if OkDes and DesConn then table.insert(InspectorWatchConns, DesConn) end

    if InspectorWatching then
        local OkAttrConn, AttrConn = pcall(function()
            return Target.AttributeChanged:Connect(function(AttrName)
                local OkV, V = pcall(function() return Target:GetAttribute(AttrName) end)
                Ctx.AddLog(string.format("[Inspector] %s Attribute '%s' -> %s",
                    Snap.Name, tostring(AttrName), OkV and FormatInspectorValue(V) or "nil"), "Info")
            end)
        end)
        if OkAttrConn and AttrConn then table.insert(InspectorWatchConns, AttrConn) end

        for _, Prop in ipairs(Snap.Properties) do
            if Prop.Name ~= "AbsolutePosition" and Prop.Name ~= "AbsoluteSize" and Prop.Name ~= "CFrame" then
                local OkSig, SigConn = pcall(function()
                    return Target:GetPropertyChangedSignal(Prop.Name):Connect(function()
                        local St, NewV = SafeReadProperty(Target, Prop.Name)
                        if St == "READABLE" then
                            Ctx.AddLog(string.format("[Inspector] %s.%s -> %s",
                                Snap.Name, Prop.Name, FormatInspectorValue(NewV)), "Info")
                        end
                    end)
                end)
                if OkSig and SigConn then
                    table.insert(InspectorWatchConns, SigConn)
                end
            end
        end
    end

    if InspectorPanel.FooterLabel then
        InspectorPanel.FooterLabel.Text = string.format(
            "%s [%s]  •  Attr: %d  •  Prop: %d  •  Khóa: %d  •  Theo dõi: %s",
            Snap.Name, Snap.ClassName, #Snap.Attributes, #Snap.Properties,
            #Snap.RestrictedProperties, InspectorWatching and "BẬT" or "TẮT"
        )
    end
end

Ctx.InspectInstance = function(Object, SwitchToTab)
    Ctx.InspectorTarget = Object
    if SwitchToTab then SelectTab("Inspector") end
    RenderInspector()
end

ToolbarButton(InspectorPanel, "Làm mới", 66, RenderInspector, Theme.Button)
local WatchButton
WatchButton = ToolbarButton(InspectorPanel, "Theo dõi: TẮT", 94, function()
    InspectorWatching = not InspectorWatching
    WatchButton.Text = InspectorWatching and "Theo dõi: BẬT" or "Theo dõi: TẮT"
    WatchButton.BackgroundColor3 = InspectorWatching and Theme.ButtonOn or Theme.Button
    RenderInspector()
    if InspectorWatching then
        Toast("Đang ghi thay đổi Attribute/Property vào Nhật ký", Theme.Info, 2.5)
    end
end)
ToolbarButton(InspectorPanel, "Chép Path", 72, function()
    if Ctx.InspectorTarget and IsAlive(Ctx.InspectorTarget) then
        Copy(PathOf(Ctx.InspectorTarget), "Luau Path")
    else
        Toast("Không có Instance hợp lệ để chép", Theme.Warning)
    end
end)
ToolbarButton(InspectorPanel, "Chép báo cáo", 88, function()
    if InspectorLastReport ~= "" then
        Copy(InspectorLastReport, "Báo cáo Inspector")
    else
        Toast("Chưa có báo cáo Inspector", Theme.Warning)
    end
end)
ToolbarButton(InspectorPanel, "Mở cây", 60, function()
    if Ctx.InspectorTarget and IsAlive(Ctx.InspectorTarget) and Ctx.RevealInTree then
        Ctx.RevealInTree(Ctx.InspectorTarget)
    else
        Toast("Instance không còn tồn tại trong cây", Theme.Warning)
    end
end)
ToolbarButton(InspectorPanel, "Xóa đích", 64, function()
    Ctx.InspectorTarget = nil
    RenderInspector()
end, Theme.ButtonDanger)
ToolbarSearch(InspectorPanel, 130)
RenderInspector()


end
