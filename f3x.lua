-- F3X AI Builder v2 (Delta) | Made by Jordan
-- Everyone allowed: !ai <thing> | !ai add <details> | !ai undo | !ai clear | !ai stop
-- Owner + admins:   !whitelist / !unwhitelist / !blacklist / !unblacklist <name>
-- Owner only:       !admin / !unadmin <name> | !ai keys

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local TextChatService = game:GetService("TextChatService")
local TweenService = game:GetService("TweenService")
local StarterGui = game:GetService("StarterGui")
local LP = Players.LocalPlayer
local env = getgenv()

local MODEL = "openai/gpt-oss-120b"
local MAX_PARTS, BATCH = 500, 10
local KEY_FILE, PERM_FILE = "f3xai_keys.txt", "f3xai_perms.json"

local TYPES = {
    Normal = "Normal", Truss = "Truss", Wedge = "Wedge", Corner = "Corner",
    Cylinder = "Cylinder", Ball = "Ball", Seat = "Seat",
    VehicleSeat = "Vehicle Seat", Spawn = "Spawn",
}

local PLANNER = [[You plan highly detailed Roblox builds. Output ONLY 6-10 component lines, no prose:
name|x y z|sx sy sz|description
x y z = component box center, sx sy sz = box size, in studs. y is up, ground is y=0, nothing below ground.
Length runs along X (front = +X), width along Z. Character scale (a motorbike is about 9 long, 5 tall).
Neighbouring boxes must overlap so everything connects. Each description gives hex colors, materials, shapes and the fine details. Obey requested colors. Main structure first, small trim last.]]

local BUILDER = [[You are an expert Roblox builder. Output ONLY part lines, one per line, no prose, no markdown.
Format: type x y z sx sy sz rx ry rz RRGGBB Material [flags]
type: Normal Truss Wedge Corner Cylinder Ball Seat VehicleSeat Spawn
x,y,z = part CENTER in studs, absolute coordinates. y up, ground y=0. Front = +X, width along Z. rx,ry,rz = degrees.
Cylinder: axis is local X; sx = thickness, sy = sz = diameter. A road wheel on an X-facing vehicle uses ry=90.
Ball: sx=sy=sz. Wedge: tall face at local +Z, slopes down to -Z. Corner: peak at local +X,-Z.
Material: SmoothPlastic Metal Neon Glass DiamondPlate Fabric Wood Slate Concrete Foil
flags: light nocollide mesh=Sphere (ellipsoid, on Normal) trans=0.5 reflect=0.3
Build ONLY the requested component inside its box using 30-60 parts. Layer small parts: bolts, trim strips, vents, seams, rims, spokes, pipes, cables, lenses. Curves come from several angled parts. Parts must touch or overlap, with left/right symmetry.]]

---------------- state ----------------
local keys, keyIndex = {}, 1
local perms = {admin = {}, white = {}, black = {}}
local batches = {}
local busy, stop, jobUser = false, false, nil

local function notify(text)
    pcall(StarterGui.SetCore, StarterGui, "SendNotification", {Title = "F3X AI", Text = tostring(text):sub(1, 180), Duration = 5})
end

local function say(text)
    task.spawn(pcall, function()
        if TextChatService.ChatVersion == Enum.ChatVersion.TextChatService then
            TextChatService.TextChannels.RBXGeneral:SendAsync(text)
        else
            game:GetService("ReplicatedStorage").DefaultChatSystemChatEvents.SayMessageRequest:FireServer(text, "All")
        end
    end)
end

local function reply(player, text)
    notify(text)
    if player ~= LP then say("[AI] " .. player.Name .. ": " .. text) end
end

local function readFile(path)
    local ok, data = pcall(function() return isfile(path) and readfile(path) end)
    return ok and data or nil
end

---------------- keys ----------------
local function setKeys(raw)
    keys, keyIndex = {}, 1
    for key in tostring(raw):gmatch("[^,%s]+") do keys[#keys + 1] = key end
    return #keys
end

local function showKeys()
    local parent = gethui and gethui() or game:GetService("CoreGui")
    local old = parent:FindFirstChild("F3XAIKeys")
    if old then old:Destroy() end
    local gui = Instance.new("ScreenGui")
    gui.Name, gui.ResetOnSpawn, gui.Parent = "F3XAIKeys", false, parent

    local function make(class, props, owner)
        local obj = Instance.new(class)
        for k, v in pairs(props) do obj[k] = v end
        if class ~= "UIStroke" and class ~= "UIScale" and class ~= "UICorner" then
            Instance.new("UICorner", obj).CornerRadius = UDim.new(0, 10)
        end
        obj.Parent = owner
        return obj
    end
    local mint, white = Color3.fromRGB(94, 234, 212), Color3.fromRGB(235, 240, 255)
    local panel = make("Frame", {Size = UDim2.fromOffset(310, 160), Position = UDim2.fromScale(0.5, 0.4),
        AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = Color3.fromRGB(16, 18, 32), BackgroundTransparency = 0.15}, gui)
    make("UIStroke", {Color = mint, Transparency = 0.5}, panel)
    make("TextLabel", {Size = UDim2.new(1, -20, 0, 34), Position = UDim2.fromOffset(10, 6), BackgroundTransparency = 1,
        Text = "Groq API keys (comma separated)", TextColor3 = white, Font = Enum.Font.Code, TextSize = 14}, panel)
    local box = make("TextBox", {Size = UDim2.new(1, -20, 0, 42), Position = UDim2.fromOffset(10, 46), Text = "",
        PlaceholderText = "gsk_aaa, gsk_bbb", ClearTextOnFocus = false, ClipsDescendants = true, TextColor3 = white,
        BackgroundColor3 = Color3.fromRGB(35, 38, 62), Font = Enum.Font.Code, TextSize = 13}, panel)
    local save = make("TextButton", {Size = UDim2.new(0.5, -15, 0, 40), Position = UDim2.fromOffset(10, 104),
        Text = "Save", TextColor3 = Color3.fromRGB(10, 20, 25), BackgroundColor3 = mint, Font = Enum.Font.Code, TextSize = 15}, panel)
    local close = make("TextButton", {Size = UDim2.new(0.5, -15, 0, 40), Position = UDim2.new(0.5, 5, 0, 104),
        Text = "Close", TextColor3 = white, BackgroundColor3 = Color3.fromRGB(50, 54, 90), Font = Enum.Font.Code, TextSize = 15}, panel)

    local scale = make("UIScale", {Scale = 0.6}, panel)
    TweenService:Create(scale, TweenInfo.new(0.35, Enum.EasingStyle.Back), {Scale = 1}):Play()

    close.Activated:Connect(function() gui:Destroy() end)
    save.Activated:Connect(function()
        if setKeys(box.Text) == 0 then return notify("Enter at least one key") end
        pcall(writefile, KEY_FILE, table.concat(keys, ","))
        notify("Loaded " .. #keys .. " key(s)")
        gui:Destroy()
    end)
end

---------------- permissions ----------------
local function loadPerms()
    local ok, data = pcall(HttpService.JSONDecode, HttpService, readFile(PERM_FILE) or "")
    if ok and type(data) == "table" then
        for name in pairs(perms) do perms[name] = data[name] or {} end
    end
end

local function rank(player)
    if player == LP then return 3 end
    local id = tostring(player.UserId)
    if perms.black[id] then return -1 end
    if perms.admin[id] then return 2 end
    return perms.white[id] and 1 or 0
end

local function findPlayer(query)
    query = query:lower():gsub("^@", "")
    if query == "" then return nil end
    local matches = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if p.Name:lower() == query then return p end
        if p.Name:lower():sub(1, #query) == query or p.DisplayName:lower():sub(1, #query) == query then
            matches[#matches + 1] = p
        end
    end
    return #matches == 1 and matches[1] or nil
end

local MOD = {whitelist = true, unwhitelist = true, blacklist = true, unblacklist = true, admin = true, unadmin = true}

local function moderate(caller, cmd, arg)
    local mine = rank(caller)
    local need = (cmd == "admin" or cmd == "unadmin") and 3 or 2
    if mine < need then return end
    local target = findPlayer(arg)
    if not target then return reply(caller, "player not found or name is ambiguous") end
    if rank(target) >= mine then return reply(caller, "you can't change that player") end

    local id, name = tostring(target.UserId), target.Name
    if cmd == "admin" then
        perms.admin[id], perms.white[id], perms.black[id] = name, nil, nil
    elseif cmd == "unadmin" then
        perms.admin[id] = nil
    elseif cmd == "whitelist" then
        perms.white[id], perms.black[id] = name, nil
    elseif cmd == "unwhitelist" then
        perms.white[id] = nil
    elseif cmd == "blacklist" then
        perms.black[id], perms.white[id], perms.admin[id] = name, nil, nil
        if jobUser == target.UserId then stop = true end
    else
        perms.black[id] = nil
    end
    pcall(writefile, PERM_FILE, HttpService:JSONEncode(perms))
    reply(caller, cmd .. " done for " .. name)
end

---------------- AI ----------------
local function chat(system, user, maxTokens)
    assert(#keys > 0, "no API keys, use !ai keys")
    local http = request or http_request
    local body = HttpService:JSONEncode({
        model = MODEL, reasoning_effort = "low", temperature = 0.5, max_completion_tokens = maxTokens,
        messages = {{role = "system", content = system}, {role = "user", content = user}},
    })
    local limited = 0
    for _ = 1, #keys + 12 do
        assert(not stop, "stopped")
        if keyIndex > #keys then keyIndex = 1 end
        local res = http({
            Url = "https://api.groq.com/openai/v1/chat/completions", Method = "POST", Body = body,
            Headers = {["Content-Type"] = "application/json", Authorization = "Bearer " .. keys[keyIndex]},
        })
        local code = res.StatusCode
        if code == 200 then
            return HttpService:JSONDecode(res.Body).choices[1].message.content or ""
        elseif code == 401 then
            table.remove(keys, keyIndex)
            assert(#keys > 0, "all API keys are invalid")
        elseif code == 429 or code >= 500 then
            keyIndex += 1
            limited += 1
            if limited >= #keys then
                limited = 0
                local headers = res.Headers or {}
                local seconds = tonumber(headers["retry-after"] or headers["Retry-After"]) or 30
                assert(seconds <= 300, "Groq limit reached, try again later")
                notify("Rate limited, waiting " .. math.ceil(seconds) .. "s")
                task.wait(math.clamp(seconds, 2, 90))
            end
        else
            local ok, data = pcall(HttpService.JSONDecode, HttpService, res.Body)
            error(ok and data.error and data.error.message or "HTTP " .. tostring(code))
        end
    end
    error("rate limited, try again later")
end

local function numbers(text)
    local out = {}
    for word in text:gmatch("%S+") do out[#out + 1] = tonumber((word:gsub(",", ""))) end
    return out
end

local function parsePlan(text)
    local plan = {}
    for line in text:gmatch("[^\r\n]+") do
        local name, pos, size = line:match("^([^|]+)|([^|]+)|([^|]+)|.+$")
        if name then
            local p, s = numbers(pos), numbers(size)
            if #p == 3 and #s == 3 and #plan < 10 then
                plan[#plan + 1] = {name = name, line = line, bottom = p[2] - s[2] / 2}
            end
        end
    end
    return plan
end

local function parse(text, limit)
    local out = {}
    for line in text:gmatch("[^\r\n]+") do
        if #out >= limit then break end
        local t = {}
        for word in line:gmatch("%S+") do t[#t + 1] = word end
        local n, good = {}, TYPES[t[1]] ~= nil and #t >= 12
        for i = 2, 10 do
            n[i - 1] = tonumber(t[i])
            if not n[i - 1] then good = false end
        end
        local hex = good and t[11]:match("^#?(%x%x%x%x%x%x)$")
        if hex then
            local ok, mat = pcall(function() return Enum.Material[t[12]] end)
            local p = {
                line = line, kind = TYPES[t[1]],
                pos = Vector3.new(n[1], n[2], n[3]),
                size = Vector3.new(math.clamp(n[4], 0.05, 200), math.clamp(n[5], 0.05, 200), math.clamp(n[6], 0.05, 200)),
                rot = CFrame.fromOrientation(math.rad(n[7]), math.rad(n[8]), math.rad(n[9])),
                color = Color3.fromHex(hex),
                mat = ok and mat or Enum.Material.SmoothPlastic,
                trans = 0, reflect = 0,
            }
            for i = 13, #t do
                local k, v = t[i]:match("^(%a+)=?(.*)$")
                if k == "light" then p.light = true
                elseif k == "nocollide" then p.nocollide = true
                elseif k == "mesh" and v == "Sphere" then p.sphere = true
                elseif k == "trans" then p.trans = tonumber(v) or 0
                elseif k == "reflect" then p.reflect = tonumber(v) or 0 end
            end
            out[#out + 1] = p
        end
    end
    return out
end

---------------- F3X ----------------
local function getSync()
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    assert(hum, "owner has no character")
    for _, holder in ipairs({char, LP:FindFirstChildOfClass("Backpack")}) do
        for _, tool in ipairs(holder:GetChildren()) do
            local api = tool:IsA("Tool") and tool:FindFirstChild("SyncAPI")
            local ep = api and api:FindFirstChild("ServerEndpoint")
            if ep then
                if tool.Parent ~= char then hum:EquipTool(tool) task.wait(0.3) end
                return function(...) return ep:InvokeServer(...) end
            end
        end
    end
    error("F3X tool not found in inventory")
end

local function try(sync, ...)
    local ok, result = pcall(sync, ...)
    if not ok then warn("[F3X AI]", (...), result) end
    return ok and result or nil
end

local function originFor(player)
    local char = player.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    assert(root, "your character isn't loaded")
    local _, yaw = root.CFrame:ToOrientation()
    local spot = root.Position + root.CFrame.LookVector * 18
    local ignore = {}
    for _, p in ipairs(Players:GetPlayers()) do ignore[#ignore + 1] = p.Character end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = ignore
    local hit = workspace:Raycast(spot + Vector3.new(0, 10, 0), Vector3.new(0, -300, 0), params)
    return CFrame.new(spot.X, hit and hit.Position.Y or root.Position.Y - 3, spot.Z) * CFrame.Angles(0, yaw, 0)
end

local function build(sync, parts, batch)
    for i = 1, #parts, BATCH do
        if stop then break end
        local resize, color, material, anchor, collide = {}, {}, {}, {}, {}
        local meshes, meshSync, lights, lightSync = {}, {}, {}, {}
        for j = i, math.min(i + BATCH - 1, #parts) do
            local p = parts[j]
            local cf = batch.origin * CFrame.new(p.pos + Vector3.new(0, batch.lift, 0)) * p.rot
            local part = try(sync, "CreatePart", p.kind, cf, workspace)
            if part then
                table.insert(batch.parts, part)
                table.insert(batch.lines, p.line)
                table.insert(resize, {Part = part, CFrame = cf, Size = p.size})
                table.insert(color, {Part = part, Color = p.color, UnionColoring = false})
                table.insert(material, {Part = part, Material = p.mat, Transparency = p.trans, Reflectance = p.reflect})
                table.insert(anchor, {Part = part, Anchored = true})
                if p.nocollide then table.insert(collide, {Part = part, CanCollide = false}) end
                if p.sphere then
                    table.insert(meshes, {Part = part})
                    table.insert(meshSync, {Part = part, MeshType = Enum.MeshType.Sphere})
                end
                if p.light then
                    table.insert(lights, {Part = part, LightType = "PointLight"})
                    table.insert(lightSync, {Part = part, LightType = "PointLight", Color = p.color, Range = 12, Brightness = 2})
                end
            end
        end
        if #resize > 0 then
            try(sync, "SyncResize", resize)
            try(sync, "SyncColor", color)
            try(sync, "SyncMaterial", material)
            try(sync, "SyncAnchor", anchor)
        end
        if #collide > 0 then try(sync, "SyncCollision", collide) end
        if #meshes > 0 then try(sync, "CreateMeshes", meshes) try(sync, "SyncMesh", meshSync) end
        if #lights > 0 then try(sync, "CreateLights", lights) try(sync, "SyncLighting", lightSync) end
        task.wait(0.1)
    end
end

local function group(sync, batch)
    if #batch.parts == 0 then return end
    local model = try(sync, "CreateGroup", "Model", workspace, batch.parts)
    if model then try(sync, "SetName", {model}, batch.request:sub(1, 40)) end
end

local function lastBatch(userId)
    for i = #batches, 1, -1 do
        if not userId or batches[i].user == userId then return i end
    end
end

local function removeAt(sync, index)
    local batch = table.remove(batches, index)
    if #batch.parts > 0 then try(sync, "Remove", batch.parts) end
end

---------------- jobs ----------------
local function run(player, text)
    local sync = getSync()
    local lower, admin = text:lower(), rank(player) >= 2

    if lower == "undo" then
        local index = lastBatch(player.UserId) or (admin and lastBatch())
        if index then removeAt(sync, index) end
    elseif lower == "clear" then
        for i = #batches, 1, -1 do
            if admin or batches[i].user == player.UserId then removeAt(sync, i) end
        end
    elseif lower:sub(1, 4) == "add " then
        local index = lastBatch(player.UserId)
        assert(index, "build something first")
        local base = batches[index]
        reply(player, "adding details...")
        local existing = table.concat(base.lines, "\n"):sub(1, 5000)
        local parts = parse(chat(BUILDER, "Object: " .. base.request .. "\nPlan:\n" .. base.plan ..
            "\nExisting parts (sample):\n" .. existing .. "\n\nOutput ONLY NEW parts that add: " .. text:sub(5), 4500), MAX_PARTS)
        assert(#parts > 0, "AI returned no usable parts")
        local batch = {user = player.UserId, request = text:sub(5), plan = base.plan,
            origin = base.origin, lift = base.lift, parts = {}, lines = {}}
        batches[#batches + 1] = batch
        build(sync, parts, batch)
        group(sync, batch)
        reply(player, "added " .. #batch.parts .. " parts")
    else
        local origin = originFor(player)
        reply(player, "planning your build...")
        local plan = parsePlan(chat(PLANNER, text, 1500))
        assert(#plan > 0, "AI returned no usable plan")

        local lines, low = {}, math.huge
        for _, c in ipairs(plan) do
            lines[#lines + 1] = c.line
            low = math.min(low, c.bottom)
        end
        local batch = {user = player.UserId, request = text, plan = table.concat(lines, "\n"),
            origin = origin, lift = -low, parts = {}, lines = {}}
        batches[#batches + 1] = batch

        local anchor = ""
        for i, c in ipairs(plan) do
            if stop or #batch.parts >= MAX_PARTS then break end
            notify(i .. "/" .. #plan .. ": " .. c.name)
            local prompt = "Object: " .. text .. "\nFull plan:\n" .. batch.plan ..
                "\nMain structure already built (connect to it):\n" .. anchor .. "\n\nBuild this component:\n" .. c.line
            local parts = parse(chat(BUILDER, prompt, 4500), MAX_PARTS - #batch.parts)
            build(sync, parts, batch)
            if anchor == "" then anchor = table.concat(batch.lines, "\n"):sub(1, 1500) end
        end
        group(sync, batch)
        reply(player, "done, " .. #batch.parts .. " parts")
    end
end

local function handle(player, msg)
    if not player or rank(player) < 1 then return end
    local cmd, arg = msg:match("^%s*!(%a+)%s*(.-)%s*$")
    if not cmd then return end
    cmd = cmd:lower()
    if MOD[cmd] then return moderate(player, cmd, arg) end
    if cmd ~= "ai" or arg == "" then return end

    local lower = arg:lower()
    if lower == "keys" then
        if player == LP then showKeys() end
        return
    end
    if lower == "stop" then
        if busy and (jobUser == player.UserId or rank(player) >= 2) then
            stop = true
            reply(player, "stopping")
        end
        return
    end
    if busy then return reply(player, "busy, try again shortly") end

    busy, stop, jobUser = true, false, player.UserId
    task.spawn(function()
        local ok, err = pcall(run, player, arg:sub(1, 200))
        busy, jobUser = false, nil
        if not ok then
            warn("[F3X AI]", err)
            notify(err)
            if player ~= LP then say("[AI] " .. player.Name .. ": build stopped") end
        end
    end)
end

---------------- start ----------------
if env.F3XAI_CONN then env.F3XAI_CONN:Disconnect() end
for _, c in ipairs(env.F3XAI_CONNS or {}) do c:Disconnect() end
env.F3XAI_CONNS = {}
local function hook(signal, fn) table.insert(env.F3XAI_CONNS, signal:Connect(fn)) end

if TextChatService.ChatVersion == Enum.ChatVersion.TextChatService then
    hook(TextChatService.SendingMessage, function(m) handle(LP, m.Text) end)
    hook(TextChatService.MessageReceived, function(m)
        local source = m.TextSource
        if source and source.UserId ~= LP.UserId then
            handle(Players:GetPlayerByUserId(source.UserId), m.Text)
        end
    end)
else
    local function watch(p) hook(p.Chatted, function(msg) handle(p, msg) end) end
    for _, p in ipairs(Players:GetPlayers()) do watch(p) end
    hook(Players.PlayerAdded, watch)
end

loadPerms()
if setKeys(env.GROQ_KEY or readFile(KEY_FILE) or "") == 0 then showKeys() end
notify("v2 loaded")
