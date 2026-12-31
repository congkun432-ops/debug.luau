local BASE_URL = "https://raw.githubusercontent.com/congkun432-ops/debug.luau/refs/heads/main/"

local function ValidateBaseUrl(url)
    if type(url) ~= "string" or url == "" then
        error("[DebugConsole] BASE_URL đang trống. Hãy dán link Raw GitHub vào loader.luau!", 0)
    end
    if string.sub(url, -1) ~= "/" then
        url = url .. "/"
    end
    return url
end

local function FetchAndCompile(relPath)
    local url = ValidateBaseUrl(BASE_URL) .. relPath
    local okGet, source = pcall(function()
        return game:HttpGet(url, true)
    end)
    if not okGet or type(source) ~= "string" or #source == 0 then
        error(string.format("[DebugConsole] Tải thất bại '%s' (%s): %s", relPath, url, tostring(source)), 0)
    end
    local fn, compileErr = loadstring(source, relPath)
    if not fn then
        error(string.format("[DebugConsole] Lỗi biên dịch '%s': %s", relPath, tostring(compileErr)), 0)
    end
    return fn
end

-- 1. Tải core.luau (Services, Config, Theme, EnvCaps, ResourceManager, UI Shell)
local coreFn = FetchAndCompile("core.luau")
local okCore, Ctx = pcall(coreFn)
if not okCore or type(Ctx) ~= "table" then
    error("[DebugConsole] Lỗi khởi chạy core.luau: " .. tostring(Ctx), 0)
end

-- 2. Tải lần lượt các module chức năng (mỗi file có scope riêng, KHÔNG chạm ngưỡng 200 local)
local moduleOrder = {
    "modules/logger.luau",
    "modules/inspector.luau",
    "modules/perf.luau",
    "modules/remotes.luau",
    "modules/modules_inspector.luau",
    "modules/tree.luau",
    "modules/export.luau",
}

for _, relPath in ipairs(moduleOrder) do
    local okLoad, modFn = pcall(FetchAndCompile, relPath)
    if not okLoad then
        warn(tostring(modFn))
    else
        local okInit, initFn = pcall(modFn)
        if not okInit or type(initFn) ~= "function" then
            warn(string.format("[DebugConsole] Lỗi nạp module '%s': %s", relPath, tostring(initFn)))
        else
            local okRun, runErr = pcall(initFn, Ctx)
            if not okRun then
                warn(string.format("[DebugConsole] Lỗi chạy module '%s': %s", relPath, tostring(runErr)))
            end
        end
    end
end

-- 3. Gỡ bỏ toàn bộ console & API public
Ctx.DestroyAllConsole = function()
    if Ctx.ClearHighlights then pcall(Ctx.ClearHighlights) end
    if Ctx.DisconnectInspectorWatch then pcall(Ctx.DisconnectInspectorWatch) end
    Ctx.ResourceManager.DestroyAll()
    if Ctx.Gui then
        pcall(function() Ctx.Gui:Destroy() end)
    end
end

local DebugConsoleAPI = {
    Version = Ctx.VERSION,
    ProjectName = Ctx.PROJECT_NAME,
    Config = Ctx.Config,
    EnvCaps = Ctx.EnvCaps,
    SelectTab = Ctx.SelectTab,
    AddLog = Ctx.AddLog,
    InspectInstance = Ctx.InspectInstance,
    RevealInTree = Ctx.RevealInTree,
    ScanRemotes = Ctx.ScanRemotes,
    ScanModules = Ctx.ScanModules,
    ScanTree = Ctx.ScanTree,
    ExportManager = Ctx.ExportManager,
    Destroy = Ctx.DestroyAllConsole,
}

-- 4. Khởi tạo dữ liệu ban đầu
if Ctx.SelectTab then Ctx.SelectTab("Log") end
if Ctx.ScanRemotes then pcall(Ctx.ScanRemotes) end
if Ctx.ScanModules then pcall(Ctx.ScanModules) end
if Ctx.ScanTree then pcall(Ctx.ScanTree) end
if Ctx.RenderPerfUI then pcall(Ctx.RenderPerfUI) end

return DebugConsoleAPI
