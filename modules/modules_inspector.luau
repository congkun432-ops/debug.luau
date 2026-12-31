--!nonstrict
-- Module: Modules (Advanced Debug Console v2.0.0)
return function(Ctx)
    local Theme, EnvCaps, SafeName, SafeClassName, SafeParent, IsAlive = Ctx.Theme, Ctx.EnvCaps, Ctx.SafeName, Ctx.SafeClassName, Ctx.SafeParent, Ctx.IsAlive
    local SafeFullName, PathOf, ToCode, Toast, UpdateTabLabel, SelectTab = Ctx.SafeFullName, Ctx.PathOf, Ctx.ToCode, Ctx.Toast, Ctx.UpdateTabLabel, Ctx.SelectTab
    local AddRow, ClearRows, CopyAllRows, ToolbarButton, ToolbarSearch, ModulesPanel = Ctx.AddRow, Ctx.ClearRows, Ctx.CopyAllRows, Ctx.ToolbarButton, Ctx.ToolbarSearch, Ctx.ModulesPanel
local LoadedModules = {}
local ModuleFilterLoaded = false
Ctx.ModuleInventory = {}
Ctx.ModuleStats = { Total = 0, Loaded = 0, UnloadedOrUnknown = 0 }

local function DumpTable(Value, Depth, Indent, Seen, Lines)
    local Keys = {}
    for Key in pairs(Value) do table.insert(Keys, Key) end
    table.sort(Keys, function(A, B) return tostring(A) < tostring(B) end)
    for Index, Key in ipairs(Keys) do
        if Index > 60 then
            table.insert(Lines, Indent .. "... (+" .. (#Keys - 60) .. ")")
            break
        end
        local Item = Value[Key]
        if type(Item) == "table" then
            table.insert(Lines, Indent .. tostring(Key) .. " : table")
            if Depth > 0 and not Seen[Item] then
                Seen[Item] = true
                DumpTable(Item, Depth - 1, Indent .. "    ", Seen, Lines)
                Seen[Item] = nil
            end
        elseif type(Item) == "function" then
            table.insert(Lines, Indent .. tostring(Key) .. " : function")
        else
            table.insert(Lines, Indent .. tostring(Key) .. " = " .. ToCode(Item, nil))
        end
    end
end

-- CHỈ chạy khi người dùng chủ động nhấn nút "Xem"
local function DumpModule(Module)
    if not IsAlive(Module) then
        Toast("ModuleScript đã bị Destroy", Theme.Error, 2.5)
        return
    end
    local FullName = SafeFullName(Module)
    local Success, Result = pcall(require, Module)
    if not Success then
        Ctx.AddLog("[Dump] " .. FullName .. " require lỗi: " .. tostring(Result), "Warning")
        Toast("Require lỗi — xem tab Nhật ký", Theme.Warning, 3)
        SelectTab("Log")
        return
    end
    local Lines = { "[Dump] " .. FullName .. " -> " .. typeof(Result) }
    if type(Result) == "table" then
        DumpTable(Result, 3, "    ", { [Result] = true }, Lines)
    else
        table.insert(Lines, "    " .. ToCode(Result, nil))
    end
    Ctx.AddLog(table.concat(Lines, "\n"), "Info")
    SelectTab("Log")
end

local function UpdateModuleFooter()
    if not ModulesPanel.FooterLabel then return end
    ModulesPanel.FooterLabel.Text = string.format(
        "Tổng: %d  •  Đã require (★): %d  •  Chưa rõ/Chưa tải (·): %d  •  getloadedmodules: %s",
        Ctx.ModuleStats.Total, Ctx.ModuleStats.Loaded, Ctx.ModuleStats.UnloadedOrUnknown,
        EnvCaps.getloadedmodules and "OK" or "N/A"
    )
end

Ctx.ScanModules = function()
    ClearRows(ModulesPanel)
    LoadedModules = {}
    Ctx.ModuleInventory = {}
    Ctx.ModuleStats = { Total = 0, Loaded = 0, UnloadedOrUnknown = 0 }

    if EnvCaps.getloadedmodules then
        local OkLoaded, List = pcall(getloadedmodules)
        if OkLoaded and type(List) == "table" then
            for _, Module in ipairs(List) do
                if typeof(Module) == "Instance" then
                    LoadedModules[Module] = true
                end
            end
        end
    end

    local Found = {}
    for _, Root in ipairs(Ctx.SafeGetChildren(game)) do
        local RName = SafeName(Root)
        if RName ~= "CoreGui" and RName ~= "CorePackages" then
            local Ok, Descendants = pcall(function() return Root:GetDescendants() end)
            if Ok and type(Descendants) == "table" then
                for _, Descendant in ipairs(Descendants) do
                    if SafeClassName(Descendant) == "ModuleScript" then
                        local IsLoaded = LoadedModules[Descendant] == true
                        Ctx.ModuleStats.Total += 1
                        if IsLoaded then
                            Ctx.ModuleStats.Loaded += 1
                        else
                            Ctx.ModuleStats.UnloadedOrUnknown += 1
                        end
                        if not ModuleFilterLoaded or IsLoaded then
                            local FullName = SafeFullName(Descendant)
                            local ParentObj = SafeParent(Descendant)
                            table.insert(Found, {
                                Module = Descendant,
                                Name = SafeName(Descendant),
                                FullName = FullName,
                                ParentPath = ParentObj and SafeFullName(ParentObj) or "nil",
                                LuauPath = PathOf(Descendant),
                                Loaded = IsLoaded,
                                Status = IsLoaded and "LOADED" or (EnvCaps.getloadedmodules and "NOT_LOADED" or "UNKNOWN"),
                            })
                        end
                    end
                end
            end
        end
    end

    table.sort(Found, function(A, B) return A.FullName < B.FullName end)
    Ctx.ModuleInventory = Found

    for _, Entry in ipairs(Found) do
        local Mark = Entry.Loaded and "★ " or "· "
        local StatusTag = Entry.Loaded and " [Loaded]" or ""
        AddRow(ModulesPanel, "[M] " .. Mark .. Entry.FullName .. StatusTag, Theme.Module,
            "require(" .. Entry.LuauPath .. ")", {
                Module = Entry.Module,
                Loaded = Entry.Loaded,
            }, {
                {
                    Text = "Soi",
                    Width = 38,
                    Color = Theme.Button,
                    Callback = function() Ctx.InspectInstance(Entry.Module, true) end,
                },
                {
                    Text = "Xem",
                    Width = 40,
                    Color = Theme.SurfaceAlt,
                    Callback = function() DumpModule(Entry.Module) end,
                },
            })
    end
    UpdateTabLabel("Modules", #Found)
    UpdateModuleFooter()
    Toast("Module: " .. #Found .. " mục (không tự động require)", Theme.Module, 2.5)
end

ToolbarButton(ModulesPanel, "Làm mới", 68, Ctx.ScanModules)
local LoadedButton
LoadedButton = ToolbarButton(ModulesPanel, "Chỉ đã tải", 80, function()
    ModuleFilterLoaded = not ModuleFilterLoaded
    LoadedButton.BackgroundColor3 = ModuleFilterLoaded and Theme.ButtonOn or Theme.Button
    Ctx.ScanModules()
end)
ToolbarButton(ModulesPanel, "Chép hết", 68, function() CopyAllRows(ModulesPanel, "Module") end)
ToolbarSearch(ModulesPanel)

end
