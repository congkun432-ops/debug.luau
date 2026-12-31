--!nonstrict
-- Module: Export (Advanced Debug Console v2.0.0)
return function(Ctx)
    local VERSION, DATA_SCHEMA_VERSION, PROJECT_NAME, EXPORT_ROOT, SafeGetService, Players = Ctx.VERSION, Ctx.DATA_SCHEMA_VERSION, Ctx.PROJECT_NAME, Ctx.EXPORT_ROOT, Ctx.SafeGetService, Ctx.Players
    local LogService, RunService, UserInputService, StatsService, GuiService, TweenService = Ctx.LogService, Ctx.RunService, Ctx.UserInputService, Ctx.StatsService, Ctx.GuiService, Ctx.TweenService
    local HttpService, LocalPlayer, Config, Theme, EnvCaps, ResourceManager = Ctx.HttpService, Ctx.LocalPlayer, Ctx.Config, Ctx.Theme, Ctx.EnvCaps, Ctx.ResourceManager
    local SafeName, SafeClassName, SafeParent, IsAlive, SafeFullName, DottedPathOf = Ctx.SafeName, Ctx.SafeClassName, Ctx.SafeParent, Ctx.IsAlive, Ctx.SafeFullName, Ctx.DottedPathOf
    local PathOf, ToCode, BuildFireSnippet, SimpleHash, SafeJsonEncode, MakeDebounced = Ctx.PathOf, Ctx.ToCode, Ctx.BuildFireSnippet, Ctx.SimpleHash, Ctx.SafeJsonEncode, Ctx.MakeDebounced
    local FormatIsoNow, FormatBytes, New, AddStroke, AddCorner, Tween = Ctx.FormatIsoNow, Ctx.FormatBytes, Ctx.New, Ctx.AddStroke, Ctx.AddCorner, Ctx.Tween
    local Gui, Window, StatsLabel, Content, Toast, Copy = Ctx.Gui, Ctx.Window, Ctx.StatsLabel, Ctx.Content, Ctx.Toast, Ctx.Copy
    local Minimized, Panels, ActiveTab, TabSwitchCallbacks, SelectTab, AddRow = Ctx.Minimized, Ctx.Panels, Ctx.ActiveTab, Ctx.TabSwitchCallbacks, Ctx.SelectTab, Ctx.AddRow
    local SanitizeFileName, GetGameFolderName = Ctx.SanitizeFileName, Ctx.GetGameFolderName
    local ClearRows, ToolbarButton, LogPanel, InspectorPanel, PerfPanel, TreePanel = Ctx.ClearRows, Ctx.ToolbarButton, Ctx.LogPanel, Ctx.InspectorPanel, Ctx.PerfPanel, Ctx.TreePanel
    local ModulesPanel, RemotesPanel, FirePanel, ExportPanel, ExportManager = Ctx.ModulesPanel, Ctx.RemotesPanel, Ctx.FirePanel, Ctx.ExportPanel, Ctx.ExportManager
local ExportBusy = false
local ExportSessionResults = {}

local ExportProgressBarFill
local ExportProgressLabel
local ExportStatusBanner

local function ResolvePhysicalPath(RelPath)
    local CleanRel = string.gsub(RelPath, "\\", "/")
    local Full = EXPORT_ROOT .. "/" .. CleanRel
    if EnvCaps.makefolder then
        return Full, false
    end
    -- Fallback khi môi trường không hỗ trợ makefolder: làm phẳng đường dẫn
    local Flat = string.gsub(Full, "/", "__")
    return Flat, true
end

local function EnsureParentFolders(FullPath)
    if not EnvCaps.makefolder then return true end
    local Parts = {}
    for Part in string.gmatch(FullPath, "[^/]+") do
        table.insert(Parts, Part)
    end
    if #Parts <= 1 then return true end
    local Current = ""
    for I = 1, #Parts - 1 do
        Current = (Current == "") and Parts[I] or (Current .. "/" .. Parts[I])
        local Exists = false
        if EnvCaps.isfolder then
            local OkEx, Res = pcall(isfolder, Current)
            Exists = OkEx and Res == true
        end
        if not Exists then
            local OkMk = pcall(makefolder, Current)
            if not OkMk then
                return false
            end
        end
    end
    return true
end

local function SafeReadExisting(Path)
    if not (EnvCaps.isfile and EnvCaps.readfile) then return nil, false end
    local OkIs, Exists = pcall(isfile, Path)
    if not OkIs or not Exists then return nil, false end
    local OkRead, Content = pcall(readfile, Path)
    if OkRead and type(Content) == "string" then
        return Content, true
    end
    return nil, true
end

local function LogExportRow(Status, RelPath, InfoText, Color)
    local Badge = string.format("[%s] %s%s", Status, RelPath, InfoText and (" — " .. InfoText) or "")
    AddRow(ExportPanel, Badge, Color, RelPath, { Status = Status })
end


-- Tách tên file thành dạng *_part1.ext, *_part2.ext ...
local function BuildPartPath(Path, PartIndex)
    local Dir, Base, Ext = string.match(Path, "^(.-)([^/\\]+)%.([^./\\]+)$")
    if Base and Ext then
        return string.format("%s%s_part%d.%s", Dir or "", Base, PartIndex, Ext)
    end
    return string.format("%s_part%d", Path, PartIndex)
end

-- Tự động tách nội dung thành nhiều phần nếu vượt ngưỡng MaxBytes (mặc định 500 KB)
local function SplitContentByBytes(Content, MaxBytes, AddPartHeader)
    local Limit = MaxBytes or Config.MAX_EXPORT_FILE_BYTES or (500 * 1024)
    if type(Content) ~= "string" or #Content <= Limit then
        return { Content }
    end
    -- Trừ dự phòng nhỏ cho header phần
    local HeaderReserve = AddPartHeader and 160 or 0
    local EffectiveLimit = math.max(1024, Limit - HeaderReserve)

    local Chunks = {}
    local CurrentParts = {}
    local CurrentLen = 0

    local Pos = 1
    local TotalLen = #Content
    while Pos <= TotalLen do
        local NL = string.find(Content, "\n", Pos, true)
        local Line
        if NL then
            Line = string.sub(Content, Pos, NL)
            Pos = NL + 1
        else
            Line = string.sub(Content, Pos)
            Pos = TotalLen + 1
        end

        if #Line > EffectiveLimit then
            -- Nếu 1 dòng đơn lẻ vượt giới hạn, xả buffer rồi cắt theo byte
            if CurrentLen > 0 then
                table.insert(Chunks, table.concat(CurrentParts))
                CurrentParts = {}
                CurrentLen = 0
            end
            local LPos = 1
            while LPos <= #Line do
                local LEnd = math.min(#Line, LPos + EffectiveLimit - 1)
                table.insert(Chunks, string.sub(Line, LPos, LEnd))
                LPos = LEnd + 1
            end
        elseif (CurrentLen + #Line) > EffectiveLimit and CurrentLen > 0 then
            table.insert(Chunks, table.concat(CurrentParts))
            CurrentParts = { Line }
            CurrentLen = #Line
        else
            table.insert(CurrentParts, Line)
            CurrentLen += #Line
        end
    end
    if CurrentLen > 0 then
        table.insert(Chunks, table.concat(CurrentParts))
    end

    if AddPartHeader and #Chunks > 1 then
        local TotalParts = #Chunks
        local TotalKb = #Content / 1024
        for I = 1, TotalParts do
            local Banner = string.format(
                "-- [Tự động tách file | Phần %d/%d | Tổng gốc: %.1f KB | Giới hạn: %.0f KB]\n",
                I, TotalParts, TotalKb, Limit / 1024
            )
            Chunks[I] = Banner .. Chunks[I]
        end
    end
    return Chunks
end

local function WritePhysicalSingle(PhysicalPath, Content, RelPathForBackup, UseBackup, UseTemp)
    local ExistingContent, Exists = SafeReadExisting(PhysicalPath)
    if Exists and ExistingContent ~= nil then
        local ExistingHash = SimpleHash(ExistingContent)
        if Config.EXPORT_SKIP_UNCHANGED and ExistingHash == SimpleHash(Content) then
            return "UNCHANGED", nil
        end
        if UseBackup then
            local BackupRel = "_backup/" .. string.gsub(RelPathForBackup, "/", "_") .. "." .. os.date("%Y%m%d_%H%M%S") .. ".bak"
            local BackupPath = ResolvePhysicalPath(BackupRel)
            EnsureParentFolders(BackupPath)
            pcall(writefile, BackupPath, ExistingContent)
        end
    end

    local WroteOk = false
    local WriteErr = nil
    if UseTemp then
        local TmpPath = PhysicalPath .. ".tmp"
        local OkTmp, ErrTmp = pcall(writefile, TmpPath, Content)
        if OkTmp then
            local VerifyOk = true
            if EnvCaps.readfile then
                local OkR, ReadBack = pcall(readfile, TmpPath)
                if not OkR or type(ReadBack) ~= "string" or #ReadBack ~= #Content then
                    VerifyOk = false
                end
            end
            if VerifyOk then
                local OkMain, ErrMain = pcall(writefile, PhysicalPath, Content)
                if OkMain then
                    WroteOk = true
                    if EnvCaps.delfile then pcall(delfile, TmpPath) end
                else
                    WriteErr = tostring(ErrMain)
                end
            else
                WriteErr = "Xác minh file tạm (.tmp) thất bại"
                if EnvCaps.delfile then pcall(delfile, TmpPath) end
            end
        else
            local OkDirect, ErrDirect = pcall(writefile, PhysicalPath, Content)
            WroteOk = OkDirect
            if not OkDirect then WriteErr = tostring(ErrDirect or ErrTmp) end
        end
    else
        local OkDirect, ErrDirect = pcall(writefile, PhysicalPath, Content)
        WroteOk = OkDirect
        if not OkDirect then WriteErr = tostring(ErrDirect) end
    end

    if WroteOk then
        return (Exists and "UPDATED" or "NEW"), nil
    end
    return "FAILED", (WriteErr or "Lỗi ghi file không xác định")
end

-- Helper công khai: đảm bảo thư mục + tự tách file khi > 500 KB
function ExportManager.EnsureFolders(FullPath)
    return EnsureParentFolders(FullPath)
end

function ExportManager.ResolvePath(RelPath)
    return ResolvePhysicalPath(RelPath)
end

function ExportManager.SplitContent(Content, MaxBytes, AddPartHeader)
    return SplitContentByBytes(Content, MaxBytes, AddPartHeader)
end

-- Hàm ghi file an toàn: tự động tách file nếu > 500 KB, kiểm tra API, hash diff, backup, ghi tạm .tmp
function ExportManager.SafeWriteFile(RelPath, Content, Meta)
    Meta = Meta or {}
    local StartedAt = os.clock()
    local Result = {
        fileName = string.match(RelPath, "([^/]+)$") or RelPath,
        relativePath = RelPath,
        type = Meta.Type or "text",
        description = Meta.Description or "",
        createdAt = FormatIsoNow(),
        dataVersion = DATA_SCHEMA_VERSION,
        status = "FAILED",
        bytes = type(Content) == "string" and #Content or 0,
        hash = "",
        flattened = false,
        parts = 1,
        partFiles = {},
        error = nil,
    }

    if not EnvCaps.writefile then
        Result.error = "Môi trường không hỗ trợ writefile"
        return Result
    end
    if type(Content) ~= "string" or #Content == 0 then
        Result.error = "Nội dung rỗng hoặc không hợp lệ"
        return Result
    end

    local AddHeader = (Meta.Type ~= "json")
    local MaxBytes = Config.MAX_EXPORT_FILE_BYTES or (500 * 1024)
    local Chunks = SplitContentByBytes(Content, MaxBytes, AddHeader)
    Result.parts = #Chunks
    Result.hash = SimpleHash(Content)

    if #Chunks == 1 then
        local PhysicalPath, WasFlattened = ResolvePhysicalPath(RelPath)
        if not WasFlattened and not EnsureParentFolders(PhysicalPath) then
            PhysicalPath = string.gsub(EXPORT_ROOT .. "/" .. RelPath, "/", "__")
            WasFlattened = true
        end
        Result.flattened = WasFlattened
        Result.physicalPath = PhysicalPath
        local St, Err = WritePhysicalSingle(PhysicalPath, Chunks[1], RelPath, Config.EXPORT_BACKUP, Config.EXPORT_TEMP_WRITE)
        Result.status = St
        Result.error = Err
        Result.partFiles = { RelPath }
    else
        local AnyFail = false
        local AllUnchanged = true
        local AnyNew = false
        local FirstErr = nil
        local FlattenedAny = false
        for I, Chunk in ipairs(Chunks) do
            local PartRel = BuildPartPath(RelPath, I)
            local PhysicalPath, WasFlattened = ResolvePhysicalPath(PartRel)
            if not WasFlattened and not EnsureParentFolders(PhysicalPath) then
                PhysicalPath = string.gsub(EXPORT_ROOT .. "/" .. PartRel, "/", "__")
                WasFlattened = true
            end
            if WasFlattened then FlattenedAny = true end
            local St, Err = WritePhysicalSingle(PhysicalPath, Chunk, PartRel, Config.EXPORT_BACKUP, Config.EXPORT_TEMP_WRITE)
            table.insert(Result.partFiles, PartRel)
            if St == "FAILED" then
                AnyFail = true
                FirstErr = FirstErr or (PartRel .. ": " .. tostring(Err))
            elseif St == "NEW" then
                AnyNew = true
                AllUnchanged = false
            elseif St == "UPDATED" then
                AllUnchanged = false
            end
        end
        Result.flattened = FlattenedAny
        if AnyFail then
            Result.status = "FAILED"
            Result.error = FirstErr
        elseif AllUnchanged then
            Result.status = "UNCHANGED"
        elseif AnyNew then
            Result.status = "NEW"
        else
            Result.status = "UPDATED"
        end
    end

    Result.durationMs = math.floor((os.clock() - StartedAt) * 1000)
    return Result
end

-- Hàm tương thích cho các nút "Lưu .txt" và lưu cây thư mục: tự tạo thư mục + tự tách nếu > 500 KB
-- Trả về: Ok (bool), WrittenPaths (array of string), PartCount (number)
function ExportManager.WriteSingleLegacy(FileName, Content, SuccessMessage, Options)
    Options = Options or {}
    if not EnvCaps.writefile then
        Toast("Môi trường không hỗ trợ writefile", Theme.Error, 3.5)
        return false, {}, 0
    end
    if type(Content) ~= "string" or #Content == 0 then
        Toast("Nội dung rỗng, không thể lưu", Theme.Warning, 3)
        return false, {}, 0
    end

    local CleanPath = string.gsub(FileName, "\\", "/")
    local UseRawPath = Options.RawPath == true
    local IsFlat = false

    if EnvCaps.makefolder then
        local FolderOk = EnsureParentFolders(CleanPath)
        if not FolderOk then
            CleanPath = string.gsub(CleanPath, "/", "__")
            IsFlat = true
        end
    elseif string.find(CleanPath, "/", 1, true) then
        CleanPath = string.gsub(CleanPath, "/", "__")
        IsFlat = true
    end

    local MaxBytes = Config.MAX_EXPORT_FILE_BYTES or (500 * 1024)
    local Chunks = SplitContentByBytes(Content, MaxBytes, Options.NoPartHeader ~= true)
    local Written = {}
    local LastErr = nil

    for I, Chunk in ipairs(Chunks) do
        local TargetPath = (#Chunks == 1) and CleanPath or BuildPartPath(CleanPath, I)
        local Ok, Err = pcall(writefile, TargetPath, Chunk)
        if Ok then
            table.insert(Written, TargetPath)
        else
            LastErr = tostring(Err)
            break
        end
    end

    if #Written == #Chunks then
        if not Options.Silent then
            if #Chunks > 1 then
                Toast(string.format("Đã tách %d file (>500KB): %s", #Chunks, Written[1]), Theme.Fire, 4.5)
            else
                Toast(SuccessMessage or ("Đã lưu: " .. Written[1]), Theme.Fire, 4.2)
            end
        end
        return true, Written, #Chunks
    else
        if not Options.Silent then
            Toast("Lưu file thất bại: " .. tostring(LastErr), Theme.Error, 4.2)
        end
        return false, Written, #Chunks
    end
end

-- ============================================================================
-- CÁC HÀM SINH NỘI DUNG BÁO CÁO & TÀI LIỆU AI_CONTEXT
-- ============================================================================
local function GetSafeEnvSummary()
    local Supported = {}
    local Unsupported = {}
    for Key, Val in pairs(EnvCaps) do
        if Val then
            table.insert(Supported, Key)
        else
            table.insert(Unsupported, Key)
        end
    end
    table.sort(Supported)
    table.sort(Unsupported)
    return Supported, Unsupported
end

local function BuildLogsText(KindFilter)
    local Lines = {
        "========================================================",
        "  ADVANCED DEBUG CONSOLE v" .. VERSION,
        "  Log Filter : " .. (KindFilter or "ALL"),
        "  Exported   : " .. FormatIsoNow(),
        "  Total Rec  : " .. tostring(#Ctx.LogRecords),
        "========================================================",
        "",
    }
    local Count = 0
    for _, Rec in ipairs(Ctx.LogRecords) do
        if not KindFilter or Rec.Kind == KindFilter then
            Count += 1
            local Star = Rec.Pinned and "[STAR] " or ""
            local Dup = Rec.Count > 1 and ("[x" .. Rec.Count .. "] ") or ""
            table.insert(Lines, string.format("[%s] [%s] %s%s%s",
                os.date("%Y-%m-%d %H:%M:%S", Rec.LastTimestamp),
                string.upper(Rec.Kind), Star, Dup, Rec.Message))
        end
    end
    if Count == 0 then
        table.insert(Lines, "(Không có bản ghi phù hợp trong bộ nhớ hiện tại)")
    end
    return table.concat(Lines, "\n") .. "\n"
end

local function BuildBoundedInstanceData(MaxNodes)
    local Limit = MaxNodes or Config.TREE_EXPORT_LIMIT
    local Inventory = {}
    local TreeNodes = {}
    local ClassCounts = {}
    local Truncated = false
    local Count = 0

    local function Visit(Object, Depth)
        if Count >= Limit then
            Truncated = true
            return nil
        end
        if Object == Gui then return nil end
        if not IsAlive(Object) and Object ~= game then return nil end

        Count += 1
        local Name = SafeName(Object)
        local ClassName = SafeClassName(Object)
        local FullName = SafeFullName(Object)
        ClassCounts[ClassName] = (ClassCounts[ClassName] or 0) + 1

        table.insert(Inventory, {
            name = Name,
            className = ClassName,
            fullName = FullName,
            depth = Depth,
        })

        local NodeData = {
            name = Name,
            className = ClassName,
            children = {},
        }
        if Depth < 5 then
            for _, Child in ipairs(Ctx.SafeGetChildren(Object)) do
                if Count >= Limit then
                    Truncated = true
                    break
                end
                local ChNode = Visit(Child, Depth + 1)
                if ChNode then
                    table.insert(NodeData.children, ChNode)
                end
            end
        end
        return NodeData
    end

    for _, Root in ipairs(Ctx.SafeGetChildren(game)) do
        if Count >= Limit then
            Truncated = true
            break
        end
        local Node = Visit(Root, 0)
        if Node then
            table.insert(TreeNodes, Node)
        end
    end

    return {
        exportedAt = FormatIsoNow(),
        dataVersion = DATA_SCHEMA_VERSION,
        nodeLimit = Limit,
        totalCollected = Count,
        truncated = Truncated,
        classCounts = ClassCounts,
        tree = TreeNodes,
        inventory = Inventory,
    }
end

local function BuildInstanceDetailsJson()
    if not Ctx.InspectorTarget then
        return SafeJsonEncode({
            exportedAt = FormatIsoNow(),
            dataVersion = DATA_SCHEMA_VERSION,
            hasTarget = false,
            note = "Chưa có Instance nào được chọn trong Instance Inspector.",
        }, true)
    end
    local Snap = Ctx.BuildInstanceSnapshot(Ctx.InspectorTarget)
    if Snap then
        Snap.children = nil -- giữ gọn JSON, chỉ lưu số lượng + tên
        Snap.exportedAt = FormatIsoNow()
        Snap.dataVersion = DATA_SCHEMA_VERSION
        Snap.hasTarget = true
    end
    return SafeJsonEncode(Snap or { hasTarget = false }, true)
end

local function BuildModuleInventoryJson()
    local Items = {}
    for _, Entry in ipairs(Ctx.ModuleInventory) do
        table.insert(Items, {
            name = Entry.Name,
            fullName = Entry.FullName,
            parentPath = Entry.ParentPath,
            luauPath = Entry.LuauPath,
            status = Entry.Status,
            loaded = Entry.Loaded,
        })
    end
    return SafeJsonEncode({
        exportedAt = FormatIsoNow(),
        dataVersion = DATA_SCHEMA_VERSION,
        getloadedmodulesSupported = EnvCaps.getloadedmodules,
        autoRequirePerformed = false,
        stats = {
            total = Ctx.ModuleStats.Total,
            loaded = Ctx.ModuleStats.Loaded,
            unloadedOrUnknown = Ctx.ModuleStats.UnloadedOrUnknown,
        },
        modules = Items,
    }, true)
end

local function BuildRemoteInventoryJson()
    local Items = {}
    for _, Entry in ipairs(Ctx.RemoteInventory) do
        local Act = Ctx.RemoteActivityMap[Entry.FullName]
        table.insert(Items, {
            name = Entry.Name,
            className = Entry.ClassName,
            tag = Entry.Tag,
            fullName = Entry.FullName,
            luauPath = Entry.LuauPath,
            observedCalls = Act and Act.Count or 0,
            lastObservedMethod = Act and Act.LastMethod or nil,
        })
    end
    return SafeJsonEncode({
        exportedAt = FormatIsoNow(),
        dataVersion = DATA_SCHEMA_VERSION,
        hookSupported = Ctx.SpySupported,
        passiveReadOnly = true,
        stats = Ctx.RemoteStats,
        remotes = Items,
    }, true)
end

local function BuildProjectInfoJson()
    local Supported, Unsupported = GetSafeEnvSummary()
    return SafeJsonEncode({
        projectName = PROJECT_NAME,
        version = VERSION,
        dataSchemaVersion = DATA_SCHEMA_VERSION,
        exportedAt = FormatIsoNow(),
        placeId = pcall(function() return game.PlaceId end) and game.PlaceId or nil,
        jobId = pcall(function() return game.JobId end) and game.JobId or nil,
        exportRoot = EXPORT_ROOT,
        capabilities = {
            supported = Supported,
            unsupported = Unsupported,
        },
        metrics = {
            logTotalReceived = Ctx.LogTotalReceived,
            logRetained = #Ctx.LogRecords,
            logDuplicates = Ctx.LogTotalDuplicates,
            logErrors = Ctx.KindCount.Error,
            logWarnings = Ctx.KindCount.Warning,
            remotesTotal = Ctx.RemoteStats.Total,
            modulesTotal = Ctx.ModuleStats.Total,
            modulesLoaded = Ctx.ModuleStats.Loaded,
            perfSamples = Ctx.PerfStats.Samples,
            perfAlerts = Ctx.PerfAlertCount,
        },
    }, true)
end

local function BuildPerformanceReportMd()
    local Lines = {
        "# Performance Report",
        "",
        "- **Generated At**: `" .. FormatIsoNow() .. "`",
        "- **Console Version**: `v" .. VERSION .. "`",
        "- **Samples Collected**: " .. tostring(Ctx.PerfStats.Samples),
        "",
        "## Snapshot Metrics",
        "",
        "| Metric | Value | Source API |",
        "| --- | --- | --- |",
        string.format("| FPS (Current) | %d | `RunService.Heartbeat` |", Ctx.PerfStats.FpsCurrent),
        string.format("| FPS (Average) | %.1f | Rolling buffer (%d) |", Ctx.PerfStats.FpsAvg, #Ctx.PerfHistory),
        string.format("| FPS (Min / Max) | %s / %s | Session extremes |",
            Ctx.PerfStats.FpsMin and tostring(Ctx.PerfStats.FpsMin) or "N/A",
            Ctx.PerfStats.FpsMax and tostring(Ctx.PerfStats.FpsMax) or "N/A"),
        string.format("| Ping | %s | `LocalPlayer:GetNetworkPing()` |",
            Ctx.PerfStats.PingMs and (tostring(Ctx.PerfStats.PingMs) .. " ms") or "N/A"),
        string.format("| Total Memory | %s | `Stats:GetTotalMemoryUsageMb()` |",
            Ctx.PerfStats.MemoryMb and (tostring(Ctx.PerfStats.MemoryMb) .. " MB") or "N/A"),
        string.format("| Frame Time (Avg / Spike Max) | %.2f ms / %.2f ms | `Heartbeat deltaTime` |",
            Ctx.PerfStats.FrameTimeAvgMs, Ctx.PerfStats.FrameTimeMaxMs),
        string.format("| Instance Count | %s | `Stats.InstanceCount` |",
            Ctx.PerfStats.InstanceCount and tostring(Ctx.PerfStats.InstanceCount) or "N/A"),
        "",
        "## Recent Alerts (" .. tostring(Ctx.PerfAlertCount) .. " total)",
        "",
    }
    if #Ctx.PerfAlerts == 0 then
        table.insert(Lines, "- No anomaly alerts recorded during this session.")
    else
        for _, A in ipairs(Ctx.PerfAlerts) do
            table.insert(Lines, string.format("- `[%s]` %s", os.date("%H:%M:%S", A.Time), A.Message))
        end
    end
    return table.concat(Lines, "\n") .. "\n"
end

local function BuildSystemStatusMd()
    local Supported, Unsupported = GetSafeEnvSummary()
    return table.concat({
        "# System Status",
        "",
        "- **Project**: " .. PROJECT_NAME,
        "- **Version**: `v" .. VERSION .. "`",
        "- **Timestamp**: `" .. FormatIsoNow() .. "`",
        "- **ResourceManager Alive**: `" .. tostring(ResourceManager.Alive) .. "`",
        "- **Tracked Connections**: " .. tostring(#ResourceManager.Connections),
        "- **Log Entries (Retained / Total)**: " .. tostring(#Ctx.LogRecords) .. " / " .. tostring(Ctx.LogTotalReceived),
        "- **Errors / Warnings**: " .. tostring(Ctx.KindCount.Error) .. " / " .. tostring(Ctx.KindCount.Warning),
        "- **Remotes Discovered**: " .. tostring(Ctx.RemoteStats.Total),
        "- **Modules Discovered**: " .. tostring(Ctx.ModuleStats.Total) .. " (Loaded: " .. tostring(Ctx.ModuleStats.Loaded) .. ")",
        "- **Tree Nodes Loaded**: " .. tostring(Ctx.TreeLoadedCount()),
        "- **Fire Spy Hook Active**: `" .. tostring(Ctx.SpySupported and Ctx.SpyEnabled) .. "`",
        "",
        "## Supported Optional APIs",
        "",
        #Supported > 0 and ("- `" .. table.concat(Supported, "`, `") .. "`") or "- None detected",
        "",
        "## Unsupported Optional APIs",
        "",
        #Unsupported > 0 and ("- `" .. table.concat(Unsupported, "`, `") .. "`") or "- None",
        "",
    }, "\n")
end

local function BuildFullReportMd()
    return table.concat({
        "# Full Debug Report — " .. PROJECT_NAME .. " v" .. VERSION,
        "",
        "- **Generated At**: `" .. FormatIsoNow() .. "`",
        "- **Schema Version**: `" .. DATA_SCHEMA_VERSION .. "`",
        "",
        "## Executive Summary",
        "",
        string.format("- **Logs**: %d received, %d retained, %d duplicates, %d errors, %d warnings",
            Ctx.LogTotalReceived, #Ctx.LogRecords, Ctx.LogTotalDuplicates, Ctx.KindCount.Error, Ctx.KindCount.Warning),
        string.format("- **Performance**: FPS %d (avg %.1f), Ping %s, RAM %s, Alerts %d",
            Ctx.PerfStats.FpsCurrent, Ctx.PerfStats.FpsAvg,
            Ctx.PerfStats.PingMs and (tostring(Ctx.PerfStats.PingMs) .. "ms") or "N/A",
            Ctx.PerfStats.MemoryMb and (tostring(Ctx.PerfStats.MemoryMb) .. "MB") or "N/A",
            Ctx.PerfAlertCount),
        string.format("- **Remotes**: %d total (RE: %d, RF: %d, URE: %d)",
            Ctx.RemoteStats.Total, Ctx.RemoteStats.RE, Ctx.RemoteStats.RF, Ctx.RemoteStats.URE),
        string.format("- **Modules**: %d total (Loaded: %d, Unknown/Unloaded: %d)",
            Ctx.ModuleStats.Total, Ctx.ModuleStats.Loaded, Ctx.ModuleStats.UnloadedOrUnknown),
        "",
        "## Navigation for AI & Developers",
        "",
        "1. Read `INDEX.json` first for the complete file manifest.",
        "2. Read `AI_Context/PROJECT_CONTEXT.md` and `AI_Context/ARCHITECTURE.md`.",
        "3. Inspect `Logs/Errors.log` and `Reports/Performance_Report.md` for runtime diagnostics.",
        "4. Review `Instances/`, `Modules/`, and `Remotes/` JSON inventories.",
        "",
    }, "\n")
end

local function BuildReadmeMd()
    return table.concat({
        "# DebugConsole Export Bundle",
        "",
        "Generated by **Advanced Debug Console (`debug.luau` v" .. VERSION .. ")** at `" .. FormatIsoNow() .. "`.",
        "",
        "## Recommended Reading Order (for AI Assistants)",
        "",
        "1. `INDEX.json` — Master manifest with paths, hashes, status, and descriptions.",
        "2. `PROJECT_INFO.json` — Machine-readable metadata and runtime capability flags.",
        "3. `AI_Context/PROJECT_CONTEXT.md` — Project goals, environment, current status.",
        "4. `AI_Context/ARCHITECTURE.md` — Internal modules, data flow, lifecycle.",
        "5. `AI_Context/FEATURE_DOCUMENTATION.md` — Complete feature inventory (I/O & status).",
        "6. `AI_Context/API_REFERENCE.md` — Internal functions, callbacks, events, dependencies.",
        "7. `AI_Context/KNOWN_ISSUES.md` — Limitations & verification gaps.",
        "8. `AI_Context/CHANGELOG.md` — Changes from v1.x to v2.0.0.",
        "",
        "## Folder Layout",
        "",
        "- `Reports/`: Markdown human/AI summaries.",
        "- `Logs/`: Plain-text & `.log` captures (All, Errors, Warnings).",
        "- `Instances/`: Bounded JSON tree, inventory, and active Inspector snapshot.",
        "- `Modules/`: ModuleScript metadata inventory (no auto-require).",
        "- `Remotes/`: RemoteEvent / RemoteFunction / UnreliableRemoteEvent inventory (read-only).",
        "- `AI_Context/`: Structured project handoff documentation.",
        "",
    }, "\n")
end

local function BuildAiProjectContextMd()
    local Supported, Unsupported = GetSafeEnvSummary()
    return table.concat({
        "# PROJECT_CONTEXT",
        "",
        "- **Project Name**: " .. PROJECT_NAME .. " (`debug.luau`)",
        "- **Version**: `v" .. VERSION .. "`",
        "- **Runtime Environment**: Roblox Luau (Client / LocalScript / Executor with optional FS APIs)",
        "- **Purpose**: In-game diagnostic console for logging, instance inspection, real-time performance monitoring, tree exploration, passive remote/module auditing, and AI-readable structured reporting.",
        "- **Safety Policy**: Read-only auditing. Never invokes remotes, never modifies remote arguments, never auto-requires unknown ModuleScripts, never fakes missing API metrics.",
        "",
        "## Current Status",
        "",
        "- All 8 modules active inside a single self-contained `debug.luau` file.",
        "- Centralized `ResourceManager` tracks connections and cleanup callbacks.",
        "- Centralized `ExportManager` supports 6 presets, hash diffing, backups, `.tmp` atomic-style writes, and flat-path fallback.",
        "",
        "## Technical Environment Constraints",
        "",
        "- **Supported Optional APIs**: `" .. table.concat(Supported, "`, `") .. "`",
        "- **Unavailable Optional APIs**: " .. (#Unsupported > 0 and ("`" .. table.concat(Unsupported, "`, `") .. "`") or "None"),
        "",
    }, "\n")
end

local function BuildAiArchitectureMd()
    return table.concat({
        "# ARCHITECTURE",
        "",
        "Single-file modular Luau architecture designed for drop-in execution without external module loaders.",
        "",
        "## Core Layers",
        "",
        "1. **Services & Config**: Safe service acquisition (`SafeGetService`), `Config` constants, `Theme` palette.",
        "2. **EnvCaps**: Runtime probe for optional executor/engine APIs (`writefile`, `makefolder`, `setclipboard`, `getloadedmodules`, `hookmetamethod`, `Stats`, `GetNetworkPing`).",
        "3. **ResourceManager**: Central connection/cleanup registry preventing leaked `RBXScriptConnection`s and stopping background loops on unload (`DestroyAllConsole`).",
        "4. **Safe Utilities**: `SafeName`, `SafeClassName`, `SafeParent`, `IsAlive`, `PathOf`, `DottedPathOf`, `ToCode`, `BuildFireSnippet`, `SafeJsonEncode`, `SimpleHash`, `MakeDebounced`.",
        "5. **UI Shell**: `ScreenGui` (`DebugConsole`), draggable/resizable/minimizable window, responsive `ViewportSize` handler, animated tab bar, toast bar, floating `DBG` launcher.",
        "",
        "## Feature Modules",
        "",
        "- **Logger System (`LogPanel`)**: `LogService` capture, kind/time/star filters, dedup, pause queue, bounded ring eviction (preserving pinned rows).",
        "- **Instance Inspector (`InspectorPanel`)**: Safe metadata/attribute/property reader distinguishing readable vs restricted vs missing properties; optional live `AttributeChanged`/`GetPropertyChangedSignal` watch.",
        "- **Performance Monitor (`PerfPanel`)**: 1-second sampler via `RunService.Heartbeat`, ring buffer (`120` samples), pooled 60-bar chart, threshold anomaly detector.",
        "- **Tree Explorer (`TreePanel`)**: Lazy-loaded hierarchy, checkboxes, class filter, debounced search, yield-batched export, UI/3D Picker linked to Inspector.",
        "- **Module Inspector (`ModulesPanel`)**: Passive `ModuleScript` inventory distinguishing loaded (`getloadedmodules`) vs unloaded/unknown; manual-only `require` dump.",
        "- **Remote Monitor (`RemotesPanel`) & Fire Spy (`FirePanel`)**: Passive remote inventory + optional read-only `__namecall` observer feeding `RemoteActivityMap`.",
        "- **Export Manager (`ExportPanel`)**: Centralized file pipeline producing `DebugConsole/` structure with `INDEX.json`, backups, `.tmp` verification, and hash-based skip-unchanged logic.",
        "",
        "## Data Flow",
        "",
        "```text",
        "LogService / Heartbeat / Tree / Remotes / Modules",
        "        │",
        "        ▼",
        "In-memory Structured Stores (LogRecords, PerfHistory, RemoteInventory, ModuleInventory)",
        "        │",
        "        ├──► UI Panels (Debounced Filter, Pooled Chart, Inspector)",
        "        └──► ExportManager (SafeWriteFile -> DebugConsole/ + INDEX.json)",
        "```",
        "",
    }, "\n")
end

local function BuildAiFeatureDocsMd()
    return table.concat({
        "# FEATURE_DOCUMENTATION",
        "",
        "| Module | Feature | Input | Output | Status |",
        "| --- | --- | --- | --- | --- |",
        "| Logger | Kind/Time/Star/Search filters | User toggles & query | Filtered log rows | Implemented |",
        "| Logger | Dedup & Pause queue | `LogService.MessageOut` | Grouped `[xN]` / queued entries | Implemented |",
        "| Logger | Memory cap & auto-cleanup | `MAX_LOG_RECORDS = 1500` | Evicts oldest unpinned | Implemented |",
        "| Inspector | Properties / Attributes / Children | Target `Instance` | Typed values + restricted vs missing | Implemented |",
        "| Inspector | Live watch & Destroy detection | `AttributeChanged`, `Destroying` | Log events / alert banner | Implemented |",
        "| Perf | FPS / Ping / RAM / FrameTime | `Heartbeat`, `Stats`, `LocalPlayer` | Real values or `N/A` + 60-bar chart | Implemented |",
        "| Perf | Anomaly alert | Thresholds in `Config` | Alert box + throttled count | Implemented |",
        "| Tree | Lazy expand, checkboxes, search, class filter | `game` hierarchy | Interactive tree + `.txt` export | Implemented |",
        "| Tree | UI Picker & World 3D Picker | Screen tap / raycast | Highlight + Reveal + Inspector | Implemented |",
        "| Modules | Metadata inventory & manual dump | `ModuleScript` scan | Loaded/Unknown status; manual `Xem` | Implemented |",
        "| Remotes | Passive RE/RF/URE scan & Fire Spy | Allowed services / `__namecall` | Read-only inventory & call counts | Implemented |",
        "| Export | 6 Presets & Safe Write Pipeline | Preset name | `DebugConsole/` + `INDEX.json` | Implemented |",
        "",
    }, "\n")
end

local function BuildAiApiRefMd()
    return table.concat({
        "# API_REFERENCE",
        "",
        "## Returned Table (`DebugConsoleAPI`)",
        "",
        "- `Version: string` — Current version (`" .. VERSION .. "`).",
        "- `EnvCaps: table` — Boolean map of detected runtime capabilities.",
        "- `Config: table` — Editable limits and export flags.",
        "- `SelectTab(name: string)` — Switches active panel (`Log`, `Inspector`, `Perf`, `Tree`, `Modules`, `Remotes`, `Fire`, `Export`).",
        "- `AddLog(message: string, kind: string, timestamp: number?)` — Appends structured log entry.",
        "- `InspectInstance(obj: Instance, switchToTab: boolean?)` — Opens object in Instance Inspector.",
        "- `RevealInTree(obj: Instance)` — Expands tree path and scrolls to object.",
        "- `ScanRemotes()` / `ScanModules()` / `ScanTree()` — Refreshes inventories.",
        "- `ExportManager.RunPreset(preset: string)` — Runs `quick`, `full`, `ai`, `errors`, `performance`, or `instances`.",
        "- `ExportManager.SafeWriteFile(relPath: string, content: string, meta: table?)` — Safe single-file export.",
        "- `Destroy()` — Cleanly disconnects all tracked connections, stops loops, removes highlights and ScreenGui.",
        "",
        "## Key Internal Dependencies",
        "",
        "- Roblox Services: `Players`, `LogService`, `RunService`, `UserInputService`, `Stats`, `GuiService`, `TweenService`, `HttpService`.",
        "- Optional Executor APIs: `writefile`, `readfile`, `isfile`, `isfolder`, `makefolder`, `delfile`, `setclipboard`, `gethui`, `getloadedmodules`, `hookmetamethod`, `getnamecallmethod`, `getproperties`.",
        "",
    }, "\n")
end

local function BuildAiKnownIssuesMd()
    return table.concat({
        "# KNOWN_ISSUES",
        "",
        "1. **Executor API Fragmentation**: `writefile`, `makefolder`, `readfile`, `delfile`, `getloadedmodules`, `hookmetamethod`, and `getproperties` vary across environments. Missing APIs fall back gracefully (flat filenames, `N/A` metrics, clipboard copy) rather than crashing.",
        "2. **Property Enumeration**: Without `getproperties`, the Instance Inspector checks a curated class-aware property list (`CommonPropertiesByClass`) instead of every obscure Roblox property.",
        "3. **Tree Export Size**: Full-game JSON export is bounded by `Config.TREE_EXPORT_LIMIT` (default `1500` nodes) and depth `5` to avoid excessive RAM usage.",
        "4. **Row Connections**: `AddRow` binds simple UI event handlers on temporary frames destroyed with the frame; Roblox GC cleans destroyed GuiObject connections automatically, while persistent service/window connections are explicitly tracked by `ResourceManager`.",
        "5. **Static Analysis vs Runtime**: Any offline review checks syntax/logic statically; full runtime behavior (GUI rendering, touch dragging, executor FS APIs) must be verified inside Roblox.",
        "6. **Single-pass `__namecall` Hook**: Cannot be unhooked safely across all executors; on unload, `ResourceManager.Alive` immediately disables observation so it becomes a pure pass-through.",
        "",
    }, "\n")
end

local function BuildAiChangelogMd()
    return table.concat({
        "# CHANGELOG",
        "",
        "## v2.0.0 (Current)",
        "",
        "### Added",
        "- Dedicated **Instance Inspector** tab (Attributes, typed Properties, restricted vs missing distinction, Children, Destroy detection, live watch).",
        "- Dedicated **Performance Monitor** tab (current/avg/min/max FPS, real Ping/RAM or `N/A`, pooled 60-bar chart, anomaly alerts).",
        "- Centralized **Export Manager** tab with 6 presets (`quick`, `full`, `ai`, `errors`, `performance`, `instances`), progress bar, per-file results, backups, `.tmp` writes, hash-based diff detection, and `INDEX.json`.",
        "- Full `AI_Context/` Markdown bundle (`PROJECT_CONTEXT`, `ARCHITECTURE`, `FEATURE_DOCUMENTATION`, `API_REFERENCE`, `KNOWN_ISSUES`, `CHANGELOG`).",
        "- Logger enhancements: time filter, star/pin important logs, duplicate stats, footer summary, unpinned-first eviction.",
        "- Tree enhancements: ClassName filter, debounced search, `Soi` button linking to Inspector, accurate scroll positioning.",
        "- Module enhancements: `Soi` safe metadata inspection (no auto-require), loaded/unknown breakdown footer.",
        "- Remote enhancements: classification counters, passive observed call counts, `Soi` button.",
        "- `ResourceManager` connection/cleanup tracking, responsive `ViewportSize` handling, `TweenService` animations, Unload (`⏻`) button.",
        "",
        "### Fixed",
        "- Leaking `Input.Changed` connections inside drag/resize handlers.",
        "- Unbounded `while true` stats loop (now tied to `ResourceManager.Alive`).",
        "- Fake `0` display for Ping/Memory when API calls fail (now honestly shows `N/A`).",
        "- Potential errors on destroyed Instances in `PathOf`, Tree expansion, and Picker.",
        "- Missing search debounce causing lag during rapid typing.",
        "",
        "### Compatibility Notes",
        "- All original tabs, buttons, filters, pickers, and `.txt` exports are preserved.",
        "- Script now returns `DebugConsoleAPI` table for optional programmatic access.",
        "",
    }, "\n")
end

-- Xây dựng danh sách tác vụ xuất theo Preset
local function BuildExportTasks(Preset)
    local Tasks = {}
    local function Push(RelPath, Type, Desc, ContentFn)
        table.insert(Tasks, {
            RelPath = RelPath,
            Type = Type,
            Description = Desc,
            Build = ContentFn,
        })
    end

    local NeedAll = (Preset == "full")
    local NeedAi = NeedAll or (Preset == "ai")
    local NeedQuickLogs = NeedAll or (Preset == "quick")
    local NeedErrors = NeedAll or (Preset == "errors")
    local NeedPerf = NeedAll or (Preset == "performance")
    local NeedInst = NeedAll or (Preset == "instances")

    if NeedAll or NeedAi then
        Push("README.md", "markdown", "Guide & reading order for AI and developers", BuildReadmeMd)
        Push("PROJECT_INFO.json", "json", "Project metadata, capabilities, and summary metrics", BuildProjectInfoJson)
    end

    if NeedAll then
        Push("Reports/Full_Report.md", "markdown", "Full executive diagnostic report", BuildFullReportMd)
        Push("Reports/System_Status.md", "markdown", "Live runtime status and API availability", BuildSystemStatusMd)
    end

    if NeedPerf then
        Push("Reports/Performance_Report.md", "markdown", "Performance snapshot, extremes, and anomaly alerts", BuildPerformanceReportMd)
    end

    if NeedQuickLogs then
        Push("Logs/All_Logs.txt", "text", "All retained console logs", function() return BuildLogsText(nil) end)
    end

    if NeedQuickLogs or NeedErrors then
        Push("Logs/Errors.log", "log", "Error-level log entries", function() return BuildLogsText("Error") end)
        Push("Logs/Warnings.log", "log", "Warning-level log entries", function() return BuildLogsText("Warning") end)
    end

    if NeedInst then
        local CachedTree = nil
        local function GetTreeData()
            if not CachedTree then
                CachedTree = BuildBoundedInstanceData(Config.TREE_EXPORT_LIMIT)
            end
            return CachedTree
        end
        Push("Instances/Tree_Explorer.json", "json", "Bounded hierarchical instance tree", function()
            local D = GetTreeData()
            return SafeJsonEncode({
                exportedAt = D.exportedAt,
                dataVersion = D.dataVersion,
                nodeLimit = D.nodeLimit,
                totalCollected = D.totalCollected,
                truncated = D.truncated,
                tree = D.tree,
            }, true)
        end)
        Push("Instances/Instance_Inventory.json", "json", "Flat instance inventory and class counts", function()
            local D = GetTreeData()
            return SafeJsonEncode({
                exportedAt = D.exportedAt,
                dataVersion = D.dataVersion,
                nodeLimit = D.nodeLimit,
                totalCollected = D.totalCollected,
                truncated = D.truncated,
                classCounts = D.classCounts,
                inventory = D.inventory,
            }, true)
        end)
        Push("Instances/Instance_Details.json", "json", "Active Instance Inspector snapshot", BuildInstanceDetailsJson)
        Push("Modules/Module_Inventory.json", "json", "ModuleScript inventory (no auto-require)", BuildModuleInventoryJson)
        Push("Remotes/Remote_Inventory.json", "json", "RemoteEvent/Function inventory (read-only)", BuildRemoteInventoryJson)
    end

    if NeedAi then
        Push("AI_Context/PROJECT_CONTEXT.md", "markdown", "Project purpose, status, environment constraints", BuildAiProjectContextMd)
        Push("AI_Context/ARCHITECTURE.md", "markdown", "System architecture, modules, and data flow", BuildAiArchitectureMd)
        Push("AI_Context/FEATURE_DOCUMENTATION.md", "markdown", "Complete feature matrix with I/O and status", BuildAiFeatureDocsMd)
        Push("AI_Context/API_REFERENCE.md", "markdown", "Internal API reference and dependencies", BuildAiApiRefMd)
        Push("AI_Context/KNOWN_ISSUES.md", "markdown", "Known issues, limitations, and verification notes", BuildAiKnownIssuesMd)
        Push("AI_Context/CHANGELOG.md", "markdown", "Version changelog (v1.x -> v2.0.0)", BuildAiChangelogMd)
    end

    return Tasks
end

function ExportManager.RunPreset(PresetName)
    if ExportBusy then
        Toast("Export Manager đang bận xử lý...", Theme.Warning, 2.5)
        return false
    end
    SelectTab("Export")
    if not EnvCaps.writefile then
        ClearRows(ExportPanel)
        LogExportRow("FAILED", EXPORT_ROOT .. "/", "Môi trường không hỗ trợ writefile. Hãy dùng nút [Chép AI].", Theme.Error)
        Toast("Không thể xuất file — thiếu API writefile", Theme.Error, 3.5)
        if ExportProgressLabel then
            ExportProgressLabel.Text = "Thất bại: Executor/môi trường không hỗ trợ writefile"
        end
        return false
    end

    ExportBusy = true
    ClearRows(ExportPanel)
    ExportSessionResults = {}
    local StartedAt = os.clock()
    local Tasks = BuildExportTasks(PresetName)
    local TotalSteps = #Tasks + 1 -- +1 cho INDEX.json

    if ExportProgressBarFill then ExportProgressBarFill.Size = UDim2.new(0, 0, 1, 0) end
    if ExportProgressLabel then ExportProgressLabel.Text = string.format("Đang chuẩn bị preset '%s' (%d file)...", PresetName, TotalSteps) end

    task.spawn(function()
        local Counts = { NEW = 0, UPDATED = 0, UNCHANGED = 0, FAILED = 0 }
        local FlattenedAny = false

        for Index, TaskItem in ipairs(Tasks) do
            if not ResourceManager.Alive then break end
            if ExportProgressLabel then
                ExportProgressLabel.Text = string.format("(%d/%d) Đang xuất: %s", Index, TotalSteps, TaskItem.RelPath)
            end
            local OkBuild, Content = pcall(TaskItem.Build)
            local Res
            if OkBuild and type(Content) == "string" and #Content > 0 then
                Res = ExportManager.SafeWriteFile(TaskItem.RelPath, Content, {
                    Type = TaskItem.Type,
                    Description = TaskItem.Description,
                })
            else
                Res = {
                    fileName = string.match(TaskItem.RelPath, "([^/]+)$") or TaskItem.RelPath,
                    relativePath = TaskItem.RelPath,
                    type = TaskItem.Type,
                    description = TaskItem.Description,
                    createdAt = FormatIsoNow(),
                    dataVersion = DATA_SCHEMA_VERSION,
                    status = "FAILED",
                    bytes = 0,
                    hash = "",
                    error = OkBuild and "Nội dung sinh ra rỗng" or tostring(Content),
                }
            end
            if Res.flattened then FlattenedAny = true end
            Counts[Res.status] = (Counts[Res.status] or 0) + 1
            table.insert(ExportSessionResults, Res)

            local Color = (Res.status == "NEW" and Theme.Fire)
                or (Res.status == "UPDATED" and Theme.Info)
                or (Res.status == "UNCHANGED" and Theme.Muted)
                or Theme.Error
            local Detail = Res.status == "FAILED"
                and (Res.error or "Lỗi")
                or Res.parts and Res.parts > 1 and string.format("%s | %d phần (>500KB) | hash:%s", FormatBytes(Res.bytes), Res.parts, Res.hash) or string.format("%s | hash:%s", FormatBytes(Res.bytes), Res.hash)
            LogExportRow(Res.status, Res.relativePath, Detail, Color)

            if ExportProgressBarFill then
                local Pct = Index / TotalSteps
                Tween(ExportProgressBarFill, { Size = UDim2.new(Pct, 0, 1, 0) }, 0.08)
            end
            task.wait()
        end

        -- Xuất INDEX.json sau cùng để ghi nhận toàn bộ file & trạng thái thật
        local IndexFiles = {}
        for _, Res in ipairs(ExportSessionResults) do
            table.insert(IndexFiles, {
                fileName = Res.fileName,
                relativePath = Res.relativePath,
                type = Res.type,
                description = Res.description,
                createdAt = Res.createdAt,
                dataVersion = Res.dataVersion,
                status = Res.status,
                bytes = Res.bytes,
                hash = Res.hash,
                flattened = Res.flattened or false,
                error = Res.error,
            })
        end
        local IndexPayload = SafeJsonEncode({
            project = PROJECT_NAME,
            version = VERSION,
            dataSchemaVersion = DATA_SCHEMA_VERSION,
            preset = PresetName,
            generatedAt = FormatIsoNow(),
            exportRoot = EXPORT_ROOT,
            folderApiAvailable = EnvCaps.makefolder,
            flattenedPathsUsed = FlattenedAny,
            summary = Counts,
            files = IndexFiles,
        }, true)
        local IdxRes = ExportManager.SafeWriteFile("INDEX.json", IndexPayload, {
            Type = "json",
            Description = "Master index of all exported files in this bundle",
        })
        Counts[IdxRes.status] = (Counts[IdxRes.status] or 0) + 1
        table.insert(ExportSessionResults, IdxRes)
        LogExportRow(IdxRes.status, "INDEX.json",
            IdxRes.status == "FAILED" and (IdxRes.error or "Lỗi") or FormatBytes(IdxRes.bytes),
            IdxRes.status == "FAILED" and Theme.Error or Theme.Fire)

        local Elapsed = os.clock() - StartedAt
        if ExportProgressBarFill then
            Tween(ExportProgressBarFill, { Size = UDim2.new(1, 0, 1, 0) }, 0.1)
        end
        local SummaryText = string.format(
            "Hoàn tất '%s' trong %.2fs  •  Mới: %d  •  Cập nhật: %d  •  Không đổi: %d  •  Lỗi: %d%s",
            PresetName, Elapsed, Counts.NEW, Counts.UPDATED, Counts.UNCHANGED, Counts.FAILED,
            FlattenedAny and "  •  (Đã làm phẳng tên file do thiếu makefolder)" or ""
        )
        if ExportProgressLabel then ExportProgressLabel.Text = SummaryText end
        if ExportPanel.FooterLabel then ExportPanel.FooterLabel.Text = SummaryText end

        if Counts.FAILED > 0 then
            Toast("Xuất hoàn tất nhưng có " .. Counts.FAILED .. " file lỗi!", Theme.Warning, 4.5)
        else
            Toast("Đã xuất xong preset '" .. PresetName .. "' (" .. (Counts.NEW + Counts.UPDATED + Counts.UNCHANGED) .. " file)", Theme.Fire, 4)
        end
        ExportBusy = false
    end)

    return true
end

-- Bố cục riêng cho tab ExportPanel
ExportPanel.Scroll.Position = UDim2.fromOffset(0, 96)
ExportPanel.Scroll.Size = UDim2.new(1, 0, 1, -120)

local ExportTopBox = New("Frame", {
    Position = UDim2.fromOffset(0, 34),
    Size = UDim2.new(1, 0, 0, 56),
    BackgroundColor3 = Theme.Surface,
    BorderSizePixel = 0,
}, ExportPanel.Frame)
AddCorner(ExportTopBox, 7)
AddStroke(ExportTopBox, Theme.BorderSoft, 1, 0.25)

ExportStatusBanner = New("TextLabel", {
    Position = UDim2.fromOffset(8, 4),
    Size = UDim2.new(1, -16, 0, 16),
    BackgroundTransparency = 1,
    Text = string.format("API file: writefile=%s  |  makefolder=%s  |  readfile=%s  |  delfile=%s  |  clipboard=%s",
        EnvCaps.writefile and "OK" or "N/A",
        EnvCaps.makefolder and "OK" or "FLAT",
        EnvCaps.readfile and "OK" or "N/A",
        EnvCaps.delfile and "OK" or "N/A",
        EnvCaps.setclipboard and "OK" or "N/A"),
    Font = Enum.Font.Code,
    TextSize = 10,
    TextColor3 = EnvCaps.writefile and Theme.Fire or Theme.Error,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
}, ExportTopBox)

local ProgressTrack = New("Frame", {
    Position = UDim2.fromOffset(8, 24),
    Size = UDim2.new(1, -16, 0, 8),
    BackgroundColor3 = Theme.Panel,
    BorderSizePixel = 0,
}, ExportTopBox)
AddCorner(ProgressTrack, 4)

ExportProgressBarFill = New("Frame", {
    Size = UDim2.new(0, 0, 1, 0),
    BackgroundColor3 = Theme.ButtonOn,
    BorderSizePixel = 0,
}, ProgressTrack)
AddCorner(ExportProgressBarFill, 4)

ExportProgressLabel = New("TextLabel", {
    Position = UDim2.fromOffset(8, 35),
    Size = UDim2.new(1, -16, 0, 16),
    BackgroundTransparency = 1,
    Text = "Chọn một Preset xuất ở thanh công cụ phía trên để tạo bộ báo cáo DebugConsole/",
    Font = Enum.Font.Gotham,
    TextSize = 11,
    TextColor3 = Theme.Muted,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
}, ExportTopBox)

-- Toolbar Preset cho Export Manager
ToolbarButton(ExportPanel, "Full Export", 80, function() ExportManager.RunPreset("full") end, Theme.ButtonSaveAll)
ToolbarButton(ExportPanel, "AI Export", 70, function() ExportManager.RunPreset("ai") end, Theme.ButtonPurple)
ToolbarButton(ExportPanel, "Quick Logs", 76, function() ExportManager.RunPreset("quick") end, Theme.ButtonSave)
ToolbarButton(ExportPanel, "Error Export", 80, function() ExportManager.RunPreset("errors") end, Theme.ButtonDanger)
ToolbarButton(ExportPanel, "Perf Export", 76, function() ExportManager.RunPreset("performance") end, Theme.Button)
ToolbarButton(ExportPanel, "Inst Export", 76, function() ExportManager.RunPreset("instances") end, Theme.Button)

local BackupBtn
BackupBtn = ToolbarButton(ExportPanel, "Backup: BẬT", 82, function()
    Config.EXPORT_BACKUP = not Config.EXPORT_BACKUP
    BackupBtn.Text = Config.EXPORT_BACKUP and "Backup: BẬT" or "Backup: TẮT"
    BackupBtn.BackgroundColor3 = Config.EXPORT_BACKUP and Theme.ButtonOn or Theme.Button
end, Theme.ButtonOn)

local TmpBtn
TmpBtn = ToolbarButton(ExportPanel, "Ghi tạm: BẬT", 84, function()
    Config.EXPORT_TEMP_WRITE = not Config.EXPORT_TEMP_WRITE
    TmpBtn.Text = Config.EXPORT_TEMP_WRITE and "Ghi tạm: BẬT" or "Ghi tạm: TẮT"
    TmpBtn.BackgroundColor3 = Config.EXPORT_TEMP_WRITE and Theme.ButtonOn or Theme.Button
end, Theme.ButtonOn)

ToolbarButton(ExportPanel, "Chép AI", 64, function()
    local Combined = table.concat({
        BuildAiProjectContextMd(),
        BuildSystemStatusMd(),
        BuildPerformanceReportMd(),
    }, "\n")
    Copy(Combined, "AI Context Summary")
end)

if ExportPanel.FooterLabel then
    ExportPanel.FooterLabel.Text = "Thư mục đích: " .. EXPORT_ROOT .. "/  •  Hỗ trợ .md, .json, .txt, .log + INDEX.json"
end

-- ============================================================================
-- VÒNG LẶP GIÁM SÁT HIỆU NĂNG (CÓ DỪNG AN TOÀN KHI UNLOAD)
-- ============================================================================
local FrameCount = 0
local FrameDtSum = 0
local FrameDtMax = 0

if RunService then
    ResourceManager.Connect(RunService.Heartbeat, function(Dt)
        FrameCount += 1
        local DtMs = (type(Dt) == "number" and Dt or 0) * 1000
        FrameDtSum += DtMs
        if DtMs > FrameDtMax then FrameDtMax = DtMs end
    end)
end

task.spawn(function()
    while ResourceManager.Alive do
        task.wait(1)
        if not ResourceManager.Alive then break end

        local Fps = FrameCount
        local Frames = math.max(1, FrameCount)
        local AvgDt = FrameDtSum / Frames
        local MaxDt = FrameDtMax
        FrameCount = 0
        FrameDtSum = 0
        FrameDtMax = 0

        local PingMs = nil
        if LocalPlayer then
            local OkP, ValP = pcall(function() return math.floor(LocalPlayer:GetNetworkPing() * 1000) end)
            if OkP and type(ValP) == "number" and ValP >= 0 then
                PingMs = ValP
            end
        end

        local MemoryMb = nil
        if StatsService then
            local OkM, ValM = pcall(function() return math.floor(StatsService:GetTotalMemoryUsageMb()) end)
            if OkM and type(ValM) == "number" and ValM >= 0 then
                MemoryMb = ValM
            end
        end

        local InstCount = nil
        if StatsService then
            local OkI, ValI = pcall(function() return StatsService.InstanceCount end)
            if OkI and type(ValI) == "number" then
                InstCount = ValI
            end
        end

        if not Ctx.PerfPaused then
            Ctx.PerfStats.FpsCurrent = Fps
            Ctx.PerfStats.PingMs = PingMs
            Ctx.PerfStats.MemoryMb = MemoryMb
            Ctx.PerfStats.FrameTimeAvgMs = AvgDt
            Ctx.PerfStats.FrameTimeMaxMs = MaxDt
            Ctx.PerfStats.InstanceCount = InstCount
            Ctx.PerfStats.Samples += 1

            if not Ctx.PerfStats.FpsMin or Fps < Ctx.PerfStats.FpsMin then Ctx.PerfStats.FpsMin = Fps end
            if not Ctx.PerfStats.FpsMax or Fps > Ctx.PerfStats.FpsMax then Ctx.PerfStats.FpsMax = Fps end

            table.insert(Ctx.PerfHistory, {
                Time = os.time(),
                Fps = Fps,
                PingMs = PingMs,
                MemoryMb = MemoryMb,
                FrameTimeMs = AvgDt,
            })
            if #Ctx.PerfHistory > Config.MAX_PERF_HISTORY then
                table.remove(Ctx.PerfHistory, 1)
            end

            local FpsSum = 0
            for _, S in ipairs(Ctx.PerfHistory) do FpsSum += S.Fps end
            local PrevAvg = Ctx.PerfStats.FpsAvg
            Ctx.PerfStats.FpsAvg = #Ctx.PerfHistory > 0 and (FpsSum / #Ctx.PerfHistory) or Fps

            -- Phát hiện bất thường có cooldown để tránh spam
            local Now = os.time()
            if (Now - Ctx.PerfLastAlertTime) >= Config.ALERT_COOLDOWN_SEC and Ctx.PerfStats.Samples > 3 then
                local AlertMsg = nil
                if Fps < Config.FPS_WARN_THRESHOLD then
                    AlertMsg = string.format("FPS thấp bất thường: %d FPS (< %d)", Fps, Config.FPS_WARN_THRESHOLD)
                elseif PrevAvg > 40 and Fps < PrevAvg * (1 - Config.FPS_DROP_RATIO) then
                    AlertMsg = string.format("FPS tụt mạnh: %d so với TB %.1f", Fps, PrevAvg)
                elseif PingMs and PingMs > Config.PING_WARN_MS then
                    AlertMsg = string.format("Ping cao: %d ms (> %d ms)", PingMs, Config.PING_WARN_MS)
                elseif MemoryMb and MemoryMb > Config.MEM_WARN_MB then
                    AlertMsg = string.format("RAM cao: %d MB (> %d MB)", MemoryMb, Config.MEM_WARN_MB)
                end
                if AlertMsg then
                    Ctx.PerfLastAlertTime = Now
                    Ctx.PerfAlertCount += 1
                    table.insert(Ctx.PerfAlerts, { Time = Now, Message = AlertMsg })
                    if #Ctx.PerfAlerts > 25 then table.remove(Ctx.PerfAlerts, 1) end
                    if Config.LOG_PERF_ALERTS then
                        Ctx.AddLog("[Perf Alert] " .. AlertMsg, "Warning", Now)
                    end
                end
            end

            if ActiveTab == "Perf" and Window.Visible and not Minimized then
                Ctx.RenderPerfUI()
            end
        end

        StatsLabel.Text = string.format("FPS %d | Ping %s | RAM %s | Gửi %d",
            Fps,
            PingMs and (tostring(PingMs) .. "ms") or "N/A",
            MemoryMb and (tostring(MemoryMb) .. "MB") or "N/A",
            Ctx.SpyCount)
    end
end)

TabSwitchCallbacks["Perf"] = Ctx.RenderPerfUI

end
