--!nonstrict
-- Module: Tree (Advanced Debug Console v2.0.0)
return function(Ctx)
    local VERSION, UserInputService, GuiService, LocalPlayer, Config, Theme = Ctx.VERSION, Ctx.UserInputService, Ctx.GuiService, Ctx.LocalPlayer, Ctx.Config, Ctx.Theme
    local EnvCaps, ResourceManager, SafeName, SafeClassName, SafeParent, IsAlive = Ctx.EnvCaps, Ctx.ResourceManager, Ctx.SafeName, Ctx.SafeClassName, Ctx.SafeParent, Ctx.IsAlive
    local DottedPathOf, New, AddStroke, AddCorner, MakeButton, Gui = Ctx.DottedPathOf, Ctx.New, Ctx.AddStroke, Ctx.AddCorner, Ctx.MakeButton, Ctx.Gui
    local Window, Toast, Copy, Launcher, UpdateTabLabel, SelectTab = Ctx.Window, Ctx.Toast, Ctx.Copy, Ctx.Launcher, Ctx.UpdateTabLabel, Ctx.SelectTab
    local ToolbarButton, MakeSearchBox, TreePanel, ExportManager = Ctx.ToolbarButton, Ctx.MakeSearchBox, Ctx.TreePanel, Ctx.ExportManager
    local SanitizeFileName, GetGameFolderName, FormatBytes = Ctx.SanitizeFileName, Ctx.GetGameFolderName, Ctx.FormatBytes
local TreeRoots = {}
local TreeNodeMap = {}
local TreeSelected = {}
local TreeQuery = ""
local TreeClassFilterOptions = {
    { Key = "ALL", Label = "Lớp: Tất cả" },
    { Key = "CONTAINER", Label = "Lớp: Folder/Model" },
    { Key = "SCRIPT", Label = "Lớp: Script/Mod" },
    { Key = "REMOTE", Label = "Lớp: Remote" },
    { Key = "GUI", Label = "Lớp: GUI" },
    { Key = "PART", Label = "Lớp: BasePart" },
}
local TreeClassFilterIndex = 1
local TreeExportMode = "Tree" -- "Tree" | "Path"
local TreeSaving = false
local HighlightedNode = nil

local TreeSaveButton
local TreeSaveAllButton
local TreeFormatButton
local TreeClassFilterBtn
local TreeSearchBoxRef = nil

Ctx.SafeGetChildren = function(Object)
    if not IsAlive(Object) and Object ~= game then return {} end
    local Ok, Children = pcall(function() return Object:GetChildren() end)
    if not Ok or type(Children) ~= "table" then return {} end
    table.sort(Children, function(A, B)
        return string.lower(SafeName(A)) < string.lower(SafeName(B))
    end)
    return Children
end

local function SafeChildCount(Object)
    if not IsAlive(Object) and Object ~= game then return 0 end
    local Ok, Children = pcall(function() return Object:GetChildren() end)
    if not Ok or type(Children) ~= "table" then return 0 end
    return #Children
end

local function TreeSelectedCount()
    local Count = 0
    for Object in pairs(TreeSelected) do
        if IsAlive(Object) or Object == game then
            Count += 1
        else
            TreeSelected[Object] = nil
        end
    end
    return Count
end

Ctx.TreeLoadedCount = function()
    local Count = 0
    for _ in pairs(TreeNodeMap) do Count += 1 end
    return Count
end

local function MatchesClassFilter(ClassName)
    local Opt = TreeClassFilterOptions[TreeClassFilterIndex]
    local Key = Opt and Opt.Key or "ALL"
    if Key == "ALL" then return true end
    if Key == "CONTAINER" then
        return ClassName == "Folder" or ClassName == "Model" or ClassName == "Configuration"
    elseif Key == "SCRIPT" then
        return ClassName == "Script" or ClassName == "LocalScript" or ClassName == "ModuleScript"
    elseif Key == "REMOTE" then
        return ClassName == "RemoteEvent" or ClassName == "RemoteFunction" or ClassName == "UnreliableRemoteEvent"
    elseif Key == "GUI" then
        return string.find(ClassName, "Gui") ~= nil or string.find(ClassName, "Frame") ~= nil
            or string.find(ClassName, "Text") ~= nil or string.find(ClassName, "Image") ~= nil
    elseif Key == "PART" then
        return ClassName == "Part" or ClassName == "MeshPart" or ClassName == "UnionOperation"
            or ClassName == "WedgePart" or ClassName == "TrussPart"
    end
    return true
end

local function UpdateTreeStatus(ExtraText)
    if not TreePanel.FooterLabel then return end
    local Selected = TreeSelectedCount()
    local Loaded = Ctx.TreeLoadedCount()
    local Opt = TreeClassFilterOptions[TreeClassFilterIndex]
    local Base = string.format("Dịch vụ: %d  •  Nút: %d  •  Chọn: %d  •  %s  •  Xuất: %s",
        #TreeRoots, Loaded, Selected,
        Opt and Opt.Label or "Lớp: Tất cả",
        TreeExportMode == "Tree" and "Cây" or "Đường dẫn"
    )
    TreePanel.FooterLabel.Text = ExtraText and (Base .. "  •  " .. ExtraText) or Base
end

local function UpdateTreeSaveButton()
    local Count = TreeSelectedCount()
    if TreeSaveButton then
        TreeSaveButton.Text = Count > 0 and ("Lưu chọn (" .. Count .. ")") or "Lưu chọn"
        TreeSaveButton.BackgroundColor3 = Count > 0 and Theme.ButtonSave or Theme.Button
    end
    UpdateTabLabel("Tree", Count > 0 and Count or nil)
    UpdateTreeStatus()
end

local function NodeColor(ClassName)
    if ClassName == "Folder" or ClassName == "Configuration" or ClassName == "Model" then
        return Theme.Folder
    elseif ClassName == "RemoteEvent" or ClassName == "RemoteFunction" or ClassName == "UnreliableRemoteEvent" then
        return Theme.Remote
    elseif ClassName == "ModuleScript" then
        return Theme.Module
    elseif ClassName == "LocalScript" or ClassName == "Script" then
        return Theme.Script
    end
    return Theme.Text
end

local function NodeIcon(ClassName, HasChildren, Expanded)
    if ClassName == "RemoteEvent" or ClassName == "RemoteFunction" or ClassName == "UnreliableRemoteEvent" then
        return "⚡"
    elseif ClassName == "ModuleScript" then
        return "◆"
    elseif ClassName == "LocalScript" or ClassName == "Script" then
        return "▸"
    elseif HasChildren then
        return Expanded and "▾" or "▸"
    end
    return "•"
end

local function NodeDisplayColor(Node)
    if HighlightedNode == Node then
        return Theme.ButtonOn, 0.2
    end
    if TreeSelected[Node.Object] then
        return Theme.RowSelected, 0
    end
    return Node.BaseBg, 0
end

local function RefreshNodeBackground(Node)
    if not Node or not Node.Frame or not Node.Frame.Parent then return end
    local Color, Transparency = NodeDisplayColor(Node)
    Node.Frame.BackgroundColor3 = Color
    Node.Frame.BackgroundTransparency = Transparency
end

local function ComputeMatchSet(Node, MatchSet)
    local QueryOk = (TreeQuery == "") or (string.find(Node.Lower, TreeQuery, 1, true) ~= nil)
    local ClassOk = MatchesClassFilter(Node.ClassName)
    local SelfMatch = QueryOk and ClassOk
    local ChildMatch = false
    if Node.ChildrenLoaded then
        for _, Child in ipairs(Node.Children) do
            if ComputeMatchSet(Child, MatchSet) then
                ChildMatch = true
            end
        end
    end
    local Keep = SelfMatch or ChildMatch
    if Keep then MatchSet[Node] = true end
    return Keep
end

local function TreeLayout()
    local ActiveFilter = (TreeQuery ~= "") or (TreeClassFilterIndex ~= 1)
    local MatchSet = {}
    if ActiveFilter then
        for _, Root in ipairs(TreeRoots) do
            ComputeMatchSet(Root, MatchSet)
        end
    end

    local Order = 0
    local VisibleIndex = 0
    local function Visit(Node, ParentVisible)
        local SelfVisible = ParentVisible and (not ActiveFilter or MatchSet[Node] == true)
        Order += 1
        if Node.Frame and Node.Frame.Parent then
            Node.Frame.LayoutOrder = Order
            Node.Frame.Visible = SelfVisible
            if SelfVisible then
                VisibleIndex += 1
                Node.VisibleIndex = VisibleIndex
                Node.BaseBg = (VisibleIndex % 2 == 0) and Theme.RowAlt or Theme.Panel
                RefreshNodeBackground(Node)
            else
                Node.VisibleIndex = nil
            end
        end
        local ShowChildren = ParentVisible and Node.Expanded
        if Node.ChildrenLoaded then
            for _, Child in ipairs(Node.Children) do
                Visit(Child, ShowChildren)
            end
        end
    end

    for _, Root in ipairs(TreeRoots) do
        Visit(Root, true)
    end
end

local CreateTreeNode

local function ToggleTreeNode(Node)
    if not IsAlive(Node.Object) and Node.Object ~= game then
        if Node.Label then
            Node.Label.Text = Node.Name .. " [ĐÃ BỊ DESTROY]"
            Node.Label.TextColor3 = Theme.Error
        end
        Toast("Instance đã bị xóa khỏi game", Theme.Error, 2.5)
        return
    end
    if not Node.HasChildren then
        Ctx.InspectInstance(Node.Object, false)
        Copy(Node.Path, Node.Name)
        return
    end
    Node.Expanded = not Node.Expanded
    if Node.Expanded and not Node.ChildrenLoaded then
        Node.ChildrenLoaded = true
        Node.Children = {}
        for _, ChildObj in ipairs(Ctx.SafeGetChildren(Node.Object)) do
            if ChildObj ~= Gui then
                local ChildNode = CreateTreeNode(ChildObj, Node.Depth + 1, Node)
                table.insert(Node.Children, ChildNode)
            end
        end
    end
    Node.Arrow.Text = NodeIcon(Node.ClassName, Node.HasChildren, Node.Expanded)
    TreeLayout()
    UpdateTreeStatus()
end

CreateTreeNode = function(Object, Depth, ParentNode)
    local Name = SafeName(Object)
    local ClassName = SafeClassName(Object)
    local Path = DottedPathOf(Object)
    local ChildCount = SafeChildCount(Object)
    local HasChildren = ChildCount > 0
    local Indent = math.min(Depth, 12) * 14
    local IsSelected = TreeSelected[Object] == true

    local Frame = New("Frame", {
        Size = UDim2.new(1, -6, 0, 24),
        BackgroundColor3 = Theme.Panel,
        BorderSizePixel = 0,
    }, TreePanel.Scroll)
    AddCorner(Frame, 4)

    local Check = New("TextButton", {
        Size = UDim2.fromOffset(18, 18),
        Position = UDim2.fromOffset(4, 3),
        BackgroundColor3 = IsSelected and Theme.ButtonOn or Theme.Button,
        BorderSizePixel = 0,
        Text = IsSelected and "✓" or "",
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        TextColor3 = Color3.new(1, 1, 1),
        AutoButtonColor = true,
    }, Frame)
    AddCorner(Check, 4)
    AddStroke(Check, Theme.Border, 1, 0.35)

    local LineDepth = math.min(Depth, 12)
    for Level = 1, LineDepth do
        New("Frame", {
            Position = UDim2.fromOffset(22 + (Level - 1) * 14 + 6, 0),
            Size = UDim2.new(0, 1, 1, 0),
            BackgroundColor3 = Theme.BorderSoft,
            BorderSizePixel = 0,
        }, Frame)
    end

    local Arrow = New("TextButton", {
        Size = UDim2.fromOffset(16, 20),
        Position = UDim2.fromOffset(24 + Indent, 2),
        BackgroundTransparency = 1,
        Text = NodeIcon(ClassName, HasChildren, false),
        Font = Enum.Font.Code,
        TextSize = 12,
        TextColor3 = HasChildren and Theme.Folder or Theme.Muted,
    }, Frame)

    local CountSuffix = HasChildren and ("  (" .. ChildCount .. ")") or ""
    local LabelText = Name .. "  [" .. ClassName .. "]" .. CountSuffix

    local Label = New("TextButton", {
        Size = UDim2.new(1, -(136 + Indent), 1, 0),
        Position = UDim2.fromOffset(42 + Indent, 0),
        BackgroundTransparency = 1,
        Text = LabelText,
        Font = Enum.Font.Code,
        TextSize = 11,
        TextColor3 = NodeColor(ClassName),
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        AutoButtonColor = false,
    }, Frame)

    local InspectBtn = MakeButton(Frame, "Soi", 36, function()
        Ctx.InspectInstance(Object, true)
    end, Theme.Button, 18)
    InspectBtn.Position = UDim2.new(1, -90, 0, 3)
    InspectBtn.TextSize = 10
    InspectBtn.TextColor3 = Theme.Info

    local CopyBtn = MakeButton(Frame, "Chép", 46, function()
        Copy(Path, Name)
    end, Theme.Button, 18)
    CopyBtn.Position = UDim2.new(1, -50, 0, 3)
    CopyBtn.TextSize = 10
    CopyBtn.TextColor3 = Theme.Muted

    local Node = {
        Object = Object,
        Name = Name,
        ClassName = ClassName,
        Path = Path,
        Lower = string.lower(Name .. " " .. ClassName .. " " .. Path),
        Depth = Depth,
        Parent = ParentNode,
        HasChildren = HasChildren,
        Expanded = false,
        ChildrenLoaded = false,
        Children = {},
        Frame = Frame,
        Check = Check,
        Arrow = Arrow,
        Label = Label,
        BaseBg = Theme.Panel,
    }
    TreeNodeMap[Object] = Node

    Frame.MouseEnter:Connect(function()
        if HighlightedNode ~= Node and not TreeSelected[Object] and Frame.Parent then
            Frame.BackgroundColor3 = Theme.RowHover
        end
    end)
    Frame.MouseLeave:Connect(function()
        RefreshNodeBackground(Node)
    end)

    Check.Activated:Connect(function()
        if TreeSelected[Object] then
            TreeSelected[Object] = nil
            Check.Text = ""
            Check.BackgroundColor3 = Theme.Button
        else
            TreeSelected[Object] = true
            Check.Text = "✓"
            Check.BackgroundColor3 = Theme.ButtonOn
        end
        RefreshNodeBackground(Node)
        UpdateTreeSaveButton()
    end)

    Arrow.Activated:Connect(function() ToggleTreeNode(Node) end)
    Label.Activated:Connect(function() ToggleTreeNode(Node) end)

    return Node
end

local function ClearTree()
    for _, Child in ipairs(TreePanel.Scroll:GetChildren()) do
        if Child:IsA("Frame") then Child:Destroy() end
    end
    TreeRoots = {}
    TreeNodeMap = {}
    TreeSelected = {}
    HighlightedNode = nil
    UpdateTreeSaveButton()
end

Ctx.ScanTree = function()
    ClearTree()
    local Children = Ctx.SafeGetChildren(game)
    for _, ChildObj in ipairs(Children) do
        if ChildObj ~= Gui then
            local RootNode = CreateTreeNode(ChildObj, 0, nil)
            table.insert(TreeRoots, RootNode)
        end
    end
    TreeLayout()
    UpdateTreeStatus()
    Toast("Đã tải " .. #TreeRoots .. " dịch vụ gốc", Theme.Folder, 2.5)
end

local function CollapseAllTree()
    for _, Node in pairs(TreeNodeMap) do
        if Node.Expanded then
            Node.Expanded = false
            Node.Arrow.Text = NodeIcon(Node.ClassName, Node.HasChildren, false)
        end
    end
    TreeLayout()
    Toast("Đã thu gọn toàn bộ cây thư mục", Theme.Muted, 2)
end

local function SelectAllRoots()
    for _, Node in ipairs(TreeRoots) do
        TreeSelected[Node.Object] = true
        Node.Check.Text = "✓"
        Node.Check.BackgroundColor3 = Theme.ButtonOn
        RefreshNodeBackground(Node)
    end
    UpdateTreeSaveButton()
    Toast("Đã chọn tất cả " .. #TreeRoots .. " dịch vụ gốc", Theme.Info, 2)
end

local function ClearTreeSelection()
    for Object in pairs(TreeSelected) do
        local Node = TreeNodeMap[Object]
        if Node and Node.Check then
            Node.Check.Text = ""
            Node.Check.BackgroundColor3 = Theme.Button
            TreeSelected[Object] = nil
            RefreshNodeBackground(Node)
        end
    end
    TreeSelected = {}
    UpdateTreeSaveButton()
end

local function HasSelectedAncestor(Object)
    local Current = SafeParent(Object)
    local Guard = 0
    while Current and Current ~= game and Guard < 64 do
        Guard += 1
        if TreeSelected[Current] then return true end
        Current = SafeParent(Current)
    end
    return false
end

local function BuildClassSummaryLines(ClassStats, Limit)
    local List = {}
    for ClassName, Count in pairs(ClassStats) do
        table.insert(List, { Name = ClassName, Count = Count })
    end
    table.sort(List, function(A, B)
        if A.Count ~= B.Count then return A.Count > B.Count end
        return A.Name < B.Name
    end)
    local Result = {}
    local MaxItems = math.min(#List, Limit or 10)
    for Index = 1, MaxItems do
        local Entry = List[Index]
        table.insert(Result, string.format("    • %-26s : %d", Entry.Name, Entry.Count))
    end
    if #List > MaxItems then
        table.insert(Result, string.format("    • ... (+%d loại khác)", #List - MaxItems))
    end
    return Result
end

local function ExportTreeObjects(RootObjects, ModeLabel, FilePrefix)
    if TreeSaving then
        Toast("Đang lưu thư mục, vui lòng chờ...", Theme.Warning, 2.5)
        return
    end
    if #RootObjects == 0 then
        Toast("Không có mục nào để lưu", Theme.Warning, 2.5)
        return
    end
    if not EnvCaps.writefile then
        Toast("Môi trường không hỗ trợ writefile", Theme.Error, 3.5)
        return
    end

    TreeSaving = true
    local StartedAt = os.clock()
    local OldSaveText = TreeSaveAllButton and TreeSaveAllButton.Text or "Lưu toàn bộ"
    if TreeSaveAllButton then TreeSaveAllButton.Text = "Đang lưu..." end

    task.spawn(function()
        local ExportMode = TreeExportMode
        local GameFolder = GetGameFolderName()
        local BaseFolder = "DebugConsole/" .. GameFolder
        local UsedNames = {}
        local SummaryLines = {}
        local TotalNodesAll = 0
        local TotalFilesWritten = 0
        local TotalSplitCount = 0
        local FailedRoots = 0

        table.sort(RootObjects, function(A, B)
            return string.lower(DottedPathOf(A)) < string.lower(DottedPathOf(B))
        end)

        Toast(string.format("Bắt đầu xuất vào %s/ (%d mục gốc)...", BaseFolder, #RootObjects), Theme.Info, 0)

        for RootIdx, RootObj in ipairs(RootObjects) do
            if not ResourceManager.Alive then break end
            if RootObj ~= Gui and (IsAlive(RootObj) or RootObj == game) then
                local Lines = {}
                local Seen = {}
                local ClassStats = {}
                local RootNodes = 0
                local MaxDepth = 0

                local function WalkTree(Object, Prefix, IsLast, IsRoot, Depth)
                    if not ResourceManager.Alive or Object == Gui or Seen[Object] then return end
                    if not IsAlive(Object) and Object ~= game then return end
                    Seen[Object] = true

                    local Name = SafeName(Object)
                    local ClassName = SafeClassName(Object)
                    local Children = Ctx.SafeGetChildren(Object)
                    local Filtered = {}
                    for _, Child in ipairs(Children) do
                        if Child ~= Gui and not Seen[Child] then
                            table.insert(Filtered, Child)
                        end
                    end

                    RootNodes += 1
                    TotalNodesAll += 1
                    if Depth > MaxDepth then MaxDepth = Depth end
                    ClassStats[ClassName] = (ClassStats[ClassName] or 0) + 1
                    if (TotalNodesAll % Config.YIELD_EVERY_NODES) == 0 then
                        Toast(string.format("Đang xuất %s (%d/%d)... %d mục", SafeName(RootObj), RootIdx, #RootObjects, TotalNodesAll), Theme.Info, 0)
                        task.wait()
                    end

                    local ChildInfo = #Filtered > 0 and (" (" .. #Filtered .. ")") or ""
                    if ExportMode == "Tree" then
                        if IsRoot then
                            table.insert(Lines, string.format("📦 %s [%s]%s", DottedPathOf(Object), ClassName, ChildInfo))
                        else
                            local Branch = IsLast and "└── " or "├── "
                            table.insert(Lines, string.format("%s%s%s [%s]%s", Prefix, Branch, Name, ClassName, ChildInfo))
                        end
                    else
                        table.insert(Lines, string.format("%s [%s]%s", DottedPathOf(Object), ClassName, ChildInfo))
                    end

                    local NextPrefix = IsRoot and "" or (Prefix .. (IsLast and "    " or "│   "))
                    for Index, Child in ipairs(Filtered) do
                        WalkTree(Child, NextPrefix, Index == #Filtered, false, Depth + 1)
                    end
                end

                local RootTitle = DottedPathOf(RootObj)
                if ExportMode == "Tree" then
                    table.insert(Lines, "┌── " .. RootTitle)
                    WalkTree(RootObj, "", true, true, 0)
                    table.insert(Lines, "└── (Hết nhánh: " .. RootTitle .. ")")
                else
                    table.insert(Lines, string.format("-- %s", RootTitle))
                    WalkTree(RootObj, "", true, true, 0)
                end

                -- Tạo tên file gốc an toàn (ví dụ: Workspace.txt, ReplicatedStorage.txt)
                local RawBase = SanitizeFileName(SafeName(RootObj))
                UsedNames[RawBase] = (UsedNames[RawBase] or 0) + 1
                local FileBase = UsedNames[RawBase] == 1 and RawBase or (RawBase .. "_" .. UsedNames[RawBase])
                local TargetRel = BaseFolder .. "/" .. FileBase .. ".txt"

                local Header = {
                    "╔══════════════════════════════════════════════════════════════╗",
                    "║       ADVANCED DEBUG CONSOLE - XUẤT MỤC GỐC THEO GAME        ║",
                    "╚══════════════════════════════════════════════════════════════╝",
                    string.format("  Phiên bản     : v%s", VERSION),
                    string.format("  Tên Game      : %s", GameFolder),
                    string.format("  Mục gốc       : %s", RootTitle),
                    string.format("  Định dạng     : %s", ExportMode == "Tree" and "Cây phân cấp (├── └── │)" or "Danh sách đường dẫn đầy đủ"),
                    string.format("  Thời gian     : %s", os.date("%d/%m/%Y %H:%M:%S")),
                    string.format("  Tổng đối tượng: %d", RootNodes),
                    string.format("  Độ sâu tối đa : %d", MaxDepth),
                    "────────────────────────────────────────────────────────────────",
                    "  Thống kê ClassName phổ biến:",
                }
                for _, StatLine in ipairs(BuildClassSummaryLines(ClassStats, 12)) do
                    table.insert(Header, StatLine)
                end
                table.insert(Header, "════════════════════════════════════════════════════════════════")
                table.insert(Header, "")

                local FullContent = table.concat(Header, "\n") .. table.concat(Lines, "\n") .. "\n"
                if ExportManager.WriteSingleLegacy then
                    local Ok, WrittenPaths, PartCount = ExportManager.WriteSingleLegacy(
                        TargetRel,
                        FullContent,
                        nil,
                        { Silent = true }
                    )
                    if Ok then
                        TotalFilesWritten += #WrittenPaths
                        if PartCount > 1 then TotalSplitCount += 1 end
                        local PartInfo = PartCount > 1 and string.format(" (tách %d phần >500KB)", PartCount) or ""
                        table.insert(SummaryLines, string.format("  • %-28s | %6d mục | %8s%s",
                            FileBase .. ".txt", RootNodes, FormatBytes(#FullContent), PartInfo))
                    else
                        FailedRoots += 1
                        table.insert(SummaryLines, string.format("  • %-28s | LỖI GHI FILE", FileBase .. ".txt"))
                    end
                end
                task.wait()
            end
        end

        local Elapsed = os.clock() - StartedAt
        local SummaryHeader = {
            "================================================================",
            "  ADVANCED DEBUG CONSOLE - TỔNG HỢP XUẤT GAME: " .. GameFolder,
            "================================================================",
            string.format("  Chế độ xuất    : %s", ModeLabel),
            string.format("  Thời gian      : %s", os.date("%d/%m/%Y %H:%M:%S")),
            string.format("  Thời gian quét : %.2fs", Elapsed),
            string.format("  Số mục gốc     : %d", #RootObjects),
            string.format("  Tổng đối tượng : %d", TotalNodesAll),
            string.format("  Tổng file ghi  : %d (mục phải tách >500KB: %d)", TotalFilesWritten, TotalSplitCount),
            string.format("  Số mục lỗi     : %d", FailedRoots),
            "----------------------------------------------------------------",
            "  Danh sách file đã xuất:",
        }
        for _, L in ipairs(SummaryLines) do
            table.insert(SummaryHeader, L)
        end
        table.insert(SummaryHeader, "================================================================")
        if ExportManager.WriteSingleLegacy then
            ExportManager.WriteSingleLegacy(
                BaseFolder .. "/_SUMMARY.txt",
                table.concat(SummaryHeader, "\n") .. "\n",
                nil,
                { Silent = true }
            )
        end

        local FolderNote = EnvCaps.makefolder and (BaseFolder .. "/") or (BaseFolder .. " (tên phẳng)")
        if FailedRoots > 0 then
            Toast(string.format("Xuất xong %d file (%d lỗi) vào %s", TotalFilesWritten, FailedRoots, FolderNote), Theme.Warning, 5)
        else
            Toast(string.format("Đã xuất %d file (%d tách >500KB) vào %s • %.2fs", TotalFilesWritten, TotalSplitCount, FolderNote, Elapsed), Theme.Fire, 5)
        end
        UpdateTreeStatus(string.format("Đã xuất %d file -> %s", TotalFilesWritten, FolderNote))

        TreeSaving = false
        if TreeSaveAllButton and TreeSaveAllButton.Parent then
            TreeSaveAllButton.Text = OldSaveText
        end
    end)
end

local function SaveSelectedTree()
    local SelectedRoots = {}
    for Object in pairs(TreeSelected) do
        if (IsAlive(Object) or Object == game) and Object ~= Gui and not HasSelectedAncestor(Object) then
            table.insert(SelectedRoots, Object)
        end
    end
    if #SelectedRoots == 0 then
        Toast("Hãy tích chọn ít nhất 1 thư mục/tệp để lưu", Theme.Warning, 3)
        return
    end
    ExportTreeObjects(SelectedRoots, "Các mục đã chọn (" .. #SelectedRoots .. " mục cha)", "DebugConsole_TreeSelected")
end

local function SaveAllTree()
    local AllRoots = {}
    for _, Child in ipairs(Ctx.SafeGetChildren(game)) do
        if Child ~= Gui then
            table.insert(AllRoots, Child)
        end
    end
    ExportTreeObjects(AllRoots, "Toàn bộ thư mục (game)", "DebugConsole_FullTree")
end

-- Dò UI & Dò vật phẩm 3D (viền xanh + mở cây + tự nạp vào Inspector)
local PickMode = nil
local PickUiButton
local PickWorldButton

local UiHighlightBox = New("Frame", {
    Name = "UiHighlightBox",
    Size = UDim2.fromOffset(0, 0),
    Position = UDim2.fromOffset(0, 0),
    BackgroundColor3 = Theme.Highlight,
    BackgroundTransparency = 0.85,
    BorderSizePixel = 0,
    Active = false,
    Visible = false,
    ZIndex = 999,
}, Gui)
AddStroke(UiHighlightBox, Theme.Highlight, 2, 0)

local UiHighlightBadge = New("TextLabel", {
    Name = "UiHighlightBadge",
    Size = UDim2.fromOffset(220, 19),
    Position = UDim2.fromOffset(0, -21),
    BackgroundColor3 = Theme.ButtonOn,
    BackgroundTransparency = 0.08,
    BorderSizePixel = 0,
    Text = "",
    Font = Enum.Font.Code,
    TextSize = 11,
    TextColor3 = Color3.new(1, 1, 1),
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
    Active = false,
    ZIndex = 1000,
}, UiHighlightBox)
AddCorner(UiHighlightBadge, 4)
New("UIPadding", { PaddingLeft = UDim.new(0, 5), PaddingRight = UDim.new(0, 5) }, UiHighlightBadge)

local WorldHighlightBox = New("SelectionBox", {
    Name = "WorldHighlightBox",
    Color3 = Theme.Highlight,
    LineThickness = 0.05,
    SurfaceColor3 = Theme.Highlight,
    SurfaceTransparency = 0.82,
    Adornee = nil,
    Visible = false,
}, Gui)

Ctx.ClearHighlights = function()
    UiHighlightBox.Visible = false
    WorldHighlightBox.Visible = false
    WorldHighlightBox.Adornee = nil
    local Previous = HighlightedNode
    HighlightedNode = nil
    if Previous then RefreshNodeBackground(Previous) end
end

local function UpdatePickButtons()
    if PickUiButton then
        local On = PickMode == "UI"
        PickUiButton.Text = On and "Dò UI: BẬT" or "Dò UI: TẮT"
        PickUiButton.BackgroundColor3 = On and Theme.ButtonOn or Theme.Button
    end
    if PickWorldButton then
        local On = PickMode == "World"
        PickWorldButton.Text = On and "Dò vật: BẬT" or "Dò vật: TẮT"
        PickWorldButton.BackgroundColor3 = On and Theme.ButtonOn or Theme.Button
    end
end

local function SetPickMode(Mode)
    PickMode = (PickMode == Mode) and nil or Mode
    UpdatePickButtons()
    if PickMode == "UI" then
        Toast("Dò UI: BẬT — chạm UI để soi viền xanh, mở cây & nạp Inspector", Theme.Info, 3)
    elseif PickMode == "World" then
        Toast("Dò vật: BẬT — chạm vật thể 3D để soi hitbox, mở cây & nạp Inspector", Theme.Info, 3)
    else
        Toast("Đã tắt chế độ dò", Theme.Muted, 2)
    end
end

local function IsPointInGuiObject(Obj, Pos)
    if not Obj or not Obj.Visible then return false end
    local OkPos, AbsPos = pcall(function() return Obj.AbsolutePosition end)
    local OkSize, AbsSize = pcall(function() return Obj.AbsoluteSize end)
    if not OkPos or not OkSize then return false end
    return Pos.X >= AbsPos.X and Pos.X <= AbsPos.X + AbsSize.X
        and Pos.Y >= AbsPos.Y and Pos.Y <= AbsPos.Y + AbsSize.Y
end

local function IsInsideDebugGui(Pos)
    if Window.Visible and IsPointInGuiObject(Window, Pos) then return true end
    if Launcher.Visible and IsPointInGuiObject(Launcher, Pos) then return true end
    return false
end

local function ShowUiHighlight(Target)
    Ctx.ClearHighlights()
    if not IsAlive(Target) then return end
    local OkPos, AbsPos = pcall(function() return Target.AbsolutePosition end)
    local OkSize, AbsSize = pcall(function() return Target.AbsoluteSize end)
    if not OkPos or not OkSize then return end

    local ScreenGui = Target:FindFirstAncestorOfClass("ScreenGui")
    local OffsetY = 0
    if ScreenGui and not ScreenGui.IgnoreGuiInset and GuiService then
        local OkIn, Inset = pcall(function() return GuiService:GetGuiInset() end)
        if OkIn and Inset then OffsetY = Inset.Y end
    end

    local PosX = AbsPos.X
    local PosY = AbsPos.Y + OffsetY
    local SizeX = math.max(AbsSize.X, 4)
    local SizeY = math.max(AbsSize.Y, 4)

    UiHighlightBox.Position = UDim2.fromOffset(PosX, PosY)
    UiHighlightBox.Size = UDim2.fromOffset(SizeX, SizeY)

    local BadgeY = PosY < 24 and (SizeY + 3) or -22
    UiHighlightBadge.Position = UDim2.fromOffset(0, BadgeY)
    UiHighlightBadge.Size = UDim2.fromOffset(math.max(SizeX, 190), 19)
    UiHighlightBadge.Text = string.format("%s [%s] | %dx%d",
        SafeName(Target), SafeClassName(Target), math.floor(AbsSize.X), math.floor(AbsSize.Y))
    UiHighlightBox.Visible = true
end

local function ShowWorldHighlight(Target)
    Ctx.ClearHighlights()
    if not IsAlive(Target) then return end
    WorldHighlightBox.Adornee = Target
    WorldHighlightBox.Visible = true
end

Ctx.RevealInTree = function(Target)
    if not IsAlive(Target) then
        Toast("Instance không còn tồn tại trong cây", Theme.Warning, 3)
        return
    end
    local Chain = {}
    local Current = Target
    local Guard = 0
    while Current and Current ~= game and Guard < 64 do
        Guard += 1
        table.insert(Chain, 1, Current)
        Current = SafeParent(Current)
    end
    if #Chain == 0 then
        Toast("Không xác định được đường dẫn của đối tượng", Theme.Warning, 3)
        return
    end

    if #TreeRoots == 0 then Ctx.ScanTree() end
    if TreeSearchBoxRef and TreeSearchBoxRef.Text ~= "" then
        TreeQuery = ""
        TreeSearchBoxRef.Text = ""
    end
    if TreeClassFilterIndex ~= 1 then
        TreeClassFilterIndex = 1
        if TreeClassFilterBtn then
            TreeClassFilterBtn.Text = TreeClassFilterOptions[1].Label
            TreeClassFilterBtn.BackgroundColor3 = Theme.Button
        end
    end

    local TargetNode = nil
    for Index, Obj in ipairs(Chain) do
        local Node = TreeNodeMap[Obj]
        if not Node then
            if Index == 1 then
                Ctx.ScanTree()
                Node = TreeNodeMap[Obj]
            end
            if not Node then break end
        end
        if Index < #Chain then
            if not Node.Expanded then
                Node.Expanded = true
                if not Node.ChildrenLoaded then
                    Node.ChildrenLoaded = true
                    Node.Children = {}
                    for _, ChildObj in ipairs(Ctx.SafeGetChildren(Node.Object)) do
                        if ChildObj ~= Gui then
                            local ChildNode = CreateTreeNode(ChildObj, Node.Depth + 1, Node)
                            table.insert(Node.Children, ChildNode)
                        end
                    end
                end
                Node.Arrow.Text = NodeIcon(Node.ClassName, Node.HasChildren, true)
            end
        else
            TargetNode = Node
        end
    end

    SelectTab("Tree")
    TreeLayout()
    UpdateTreeStatus()

    local FullPath = DottedPathOf(Target)
    if TargetNode then
        local Previous = HighlightedNode
        HighlightedNode = TargetNode
        if Previous then RefreshNodeBackground(Previous) end
        RefreshNodeBackground(TargetNode)

        task.defer(function()
            if ResourceManager.Alive and TargetNode.Frame and TargetNode.Frame.Parent then
                local RowIndex = TargetNode.VisibleIndex or TargetNode.Frame.LayoutOrder
                local TargetY = math.max(0, (RowIndex - 1) * 26 - 65)
                TreePanel.Scroll.CanvasPosition = Vector2.new(0, TargetY)
            end
        end)
        Toast("Đã soi: " .. FullPath, Theme.Fire, 4)
    else
        Toast("Không mở được nút trong cây: " .. FullPath, Theme.Warning, 4)
    end
end

local function PickUiAt(Pos)
    if not LocalPlayer then return nil end
    local PlayerGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
    if not PlayerGui then return nil end
    local Ok, Objects = pcall(function() return PlayerGui:GetGuiObjectsAtPosition(Pos.X, Pos.Y) end)
    if not Ok or type(Objects) ~= "table" then return nil end

    local Fallback = nil
    for _, Obj in ipairs(Objects) do
        if IsAlive(Obj) and not Obj:IsDescendantOf(Gui) and Obj.Visible then
            local ScreenGui = Obj:FindFirstAncestorOfClass("ScreenGui")
            if not ScreenGui or ScreenGui.Enabled then
                if not Fallback then Fallback = Obj end
                local HasFill = Obj.BackgroundTransparency < 0.99
                local HasText = (Obj:IsA("TextLabel") or Obj:IsA("TextButton") or Obj:IsA("TextBox")) and Obj.Text ~= ""
                local HasImage = (Obj:IsA("ImageLabel") or Obj:IsA("ImageButton")) and Obj.Image ~= ""
                if HasFill or HasText or HasImage then
                    return Obj
                end
            end
        end
    end
    return Fallback
end

local function PickWorldAt(Pos)
    local Camera = workspace.CurrentCamera
    if not Camera then return nil end
    local Ray = Camera:ScreenPointToRay(Pos.X, Pos.Y)
    local Params = RaycastParams.new()
    Params.FilterType = Enum.RaycastFilterType.Exclude
    Params.IgnoreWater = true
    local Ok, Result = pcall(function()
        return workspace:Raycast(Ray.Origin, Ray.Direction * 1000, Params)
    end)
    if Ok and Result and Result.Instance then
        return Result.Instance
    end
    return nil
end

ResourceManager.Connect(UserInputService.InputBegan, function(Input)
    if not PickMode then return end
    if Input.UserInputType ~= Enum.UserInputType.MouseButton1 and Input.UserInputType ~= Enum.UserInputType.Touch then
        return
    end
    local Pos = Input.Position
    if IsInsideDebugGui(Pos) then return end

    if PickMode == "UI" then
        local Target = PickUiAt(Pos)
        if Target then
            ShowUiHighlight(Target)
            Ctx.InspectInstance(Target, false)
            Ctx.RevealInTree(Target)
        else
            Toast("Không tìm thấy UI ở vị trí chạm", Theme.Warning, 2)
        end
    elseif PickMode == "World" then
        local Target = PickWorldAt(Pos)
        if Target then
            ShowWorldHighlight(Target)
            Ctx.InspectInstance(Target, false)
            Ctx.RevealInTree(Target)
        else
            Toast("Không trúng vật thể 3D nào", Theme.Warning, 2)
        end
    end
end)

-- Thanh công cụ 2 hàng cho tab Thư mục
local TreeRow1 = New("ScrollingFrame", {
    Size = UDim2.new(1, 0, 0, 28),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ScrollBarThickness = 0,
    ScrollingDirection = Enum.ScrollingDirection.X,
    AutomaticCanvasSize = Enum.AutomaticSize.X,
    CanvasSize = UDim2.new(),
}, TreePanel.Frame)
New("UIListLayout", {
    FillDirection = Enum.FillDirection.Horizontal,
    Padding = UDim.new(0, 4),
    SortOrder = Enum.SortOrder.LayoutOrder,
    VerticalAlignment = Enum.VerticalAlignment.Center,
}, TreeRow1)

local TreeRow2 = New("ScrollingFrame", {
    Position = UDim2.fromOffset(0, 30),
    Size = UDim2.new(1, 0, 0, 28),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ScrollBarThickness = 0,
    ScrollingDirection = Enum.ScrollingDirection.X,
    AutomaticCanvasSize = Enum.AutomaticSize.X,
    CanvasSize = UDim2.new(),
}, TreePanel.Frame)
New("UIListLayout", {
    FillDirection = Enum.FillDirection.Horizontal,
    Padding = UDim.new(0, 4),
    SortOrder = Enum.SortOrder.LayoutOrder,
    VerticalAlignment = Enum.VerticalAlignment.Center,
}, TreeRow2)

TreePanel.Toolbar.Visible = false

TreeSaveButton = ToolbarButton(TreeRow1, "Lưu chọn", 88, SaveSelectedTree, Theme.Button, 1)
TreeSaveAllButton = ToolbarButton(TreeRow1, "Lưu toàn bộ", 90, SaveAllTree, Theme.ButtonSaveAll, 2)
TreeFormatButton = ToolbarButton(TreeRow1, "Kiểu: Cây", 74, function()
    TreeExportMode = (TreeExportMode == "Tree") and "Path" or "Tree"
    TreeFormatButton.Text = (TreeExportMode == "Tree") and "Kiểu: Cây" or "Kiểu: Đường dẫn"
    TreeFormatButton.Size = UDim2.fromOffset((TreeExportMode == "Tree") and 74 or 102, 24)
    UpdateTreeStatus()
    Toast("Định dạng xuất: " .. (TreeExportMode == "Tree" and "Cây phân cấp" or "Đường dẫn đầy đủ"), Theme.Info, 2)
end, Theme.Button, 3)
ToolbarButton(TreeRow1, "Chọn gốc", 70, SelectAllRoots, Theme.Button, 4)
ToolbarButton(TreeRow1, "Bỏ chọn", 62, ClearTreeSelection, Theme.Button, 5)
ToolbarButton(TreeRow1, "Thu gọn", 62, CollapseAllTree, Theme.Button, 6)
ToolbarButton(TreeRow1, "Làm mới", 64, Ctx.ScanTree, Theme.Button, 7)

PickUiButton = ToolbarButton(TreeRow2, "Dò UI: TẮT", 78, function() SetPickMode("UI") end, Theme.Button, 1)
PickWorldButton = ToolbarButton(TreeRow2, "Dò vật: TẮT", 84, function() SetPickMode("World") end, Theme.Button, 2)
ToolbarButton(TreeRow2, "Ẩn viền", 58, Ctx.ClearHighlights, Theme.Button, 3)
TreeClassFilterBtn = ToolbarButton(TreeRow2, TreeClassFilterOptions[1].Label, 110, function()
    TreeClassFilterIndex = (TreeClassFilterIndex % #TreeClassFilterOptions) + 1
    TreeClassFilterBtn.Text = TreeClassFilterOptions[TreeClassFilterIndex].Label
    TreeClassFilterBtn.BackgroundColor3 = (TreeClassFilterIndex == 1) and Theme.Button or Theme.ButtonOn
    TreeLayout()
    UpdateTreeStatus()
end, Theme.Button, 4)
TreeSearchBoxRef = MakeSearchBox(TreeRow2, "Tìm tên, ClassName hoặc đường dẫn...", 210, function(Text)
    TreeQuery = string.lower(Text)
    TreeLayout()
    UpdateTreeStatus()
end, 5)


end
