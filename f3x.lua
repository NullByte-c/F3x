-- F3X AI Builder v5 (Delta) | Made by Jordan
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
local MAX_PARTS, BATCH = 800, 20
local KEY_FILE, PERM_FILE = "f3xai_keys.txt", "f3xai_perms.json"

local TYPES = {
    Normal = "Normal", Truss = "Truss", Wedge = "Wedge", Corner = "Corner",
    Cylinder = "Cylinder", Ball = "Ball", Seat = "Seat",
    VehicleSeat = "Vehicle Seat", Spawn = "Spawn",
}

---------------- state ----------------
local keys, keyIndex = {}, 1
local perms = {admin = {}, white = {}, black = {}}
local batches = {}
local busy, stop, jobUser = false, false, nil
local queue, lastUse, ui = {}, {}, {}

local function num(word)
    local v = tonumber(word)
    if v and v == v and math.abs(v) <= 500 then return v end
end

local function notify(text)
    if ui.status then ui.status.Text = tostring(text):sub(1, 90) end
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
local function chat(system, user, maxTokens, effort)
    assert(#keys > 0, "no API keys, use !ai keys")
    local http = request or http_request
    assert(http, "executor has no HTTP request function")
    local limited = 0
    for _ = 1, #keys + 12 do
        assert(not stop, "stopped")
        if keyIndex > #keys then keyIndex = 1 end
        local sent, res = pcall(http, {
            Url = "https://api.groq.com/openai/v1/chat/completions", Method = "POST",
            Headers = {["Content-Type"] = "application/json", Authorization = "Bearer " .. keys[keyIndex]},
            Body = HttpService:JSONEncode({
                model = MODEL, reasoning_effort = effort or "low", temperature = 0.4, max_completion_tokens = maxTokens,
                messages = {{role = "system", content = system}, {role = "user", content = user}},
            }),
        })
        if not sent then
            task.wait(3)
        elseif res.StatusCode == 200 then
            local ok, data = pcall(HttpService.JSONDecode, HttpService, res.Body)
            local choice = ok and data.choices and data.choices[1]
            local content = choice and choice.message and choice.message.content
            if content and content ~= "" then
                -- a cut-off last line would build a wrong shape, so drop it
                if choice.finish_reason == "length" then content = content:match("^(.*)\n") or "" end
                return content
            end
            effort = "low"
        elseif res.StatusCode == 401 then
            table.remove(keys, keyIndex)
            assert(#keys > 0, "all API keys are invalid")
        elseif res.StatusCode == 413 then
            maxTokens = math.floor(maxTokens * 0.75)
        elseif res.StatusCode == 429 or res.StatusCode >= 500 then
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
            error(ok and data.error and data.error.message or "HTTP " .. tostring(res.StatusCode))
        end
    end
    error("AI request failed, try again later")
end

local function parse(text, limit)
    local out = {}
    for line in text:gmatch("[^\r\n]+") do
        if #out >= limit then break end
        local t = {}
        for word in line:gmatch("%S+") do t[#t + 1] = word end
        local n, good = {}, TYPES[t[1]] ~= nil and #t >= 12
        for i = 2, 10 do
            n[i - 1] = num(t[i])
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
local function findEndpoint()
    local char = LP.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum then return nil end
    for _, holder in ipairs({char, LP:FindFirstChildOfClass("Backpack")}) do
        for _, tool in ipairs(holder:GetChildren()) do
            local api = tool:IsA("Tool") and tool:FindFirstChild("SyncAPI")
            local ep = api and api:FindFirstChild("ServerEndpoint")
            if ep then
                if tool.Parent ~= char then hum:EquipTool(tool) task.wait(0.3) end
                return ep
            end
        end
    end
end

-- looks the tool up on every call, so a respawn doesn't break a build
local function getSync()
    assert(findEndpoint(), "F3X tool not found in inventory")
    return function(...)
        local ep = findEndpoint()
        assert(ep, "F3X tool lost")
        return ep:InvokeServer(...)
    end
end

local function try(sync, ...)
    local ok, result = pcall(sync, ...)
    if not ok then warn("[F3X AI]", (...), result) end
    return ok and result or nil
end

local function originFor(player, distance, snap)
    local char = player.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    assert(root, "your character isn't loaded")
    local _, yaw = root.CFrame:ToOrientation()
    if snap then yaw = math.floor(yaw / (math.pi / 2) + 0.5) * math.pi / 2 end
    local forward = snap and CFrame.Angles(0, yaw, 0).LookVector or root.CFrame.LookVector
    local spot = root.Position + forward * (distance or 18)
    if snap then spot = Vector3.new(math.floor(spot.X + 0.5), spot.Y, math.floor(spot.Z + 0.5)) end
    local ignore = {}
    for _, p in ipairs(Players:GetPlayers()) do ignore[#ignore + 1] = p.Character end
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = ignore
    local hit = workspace:Raycast(spot + Vector3.new(0, 10, 0), Vector3.new(0, -300, 0), params)
    return CFrame.new(spot.X, hit and hit.Position.Y or root.Position.Y - 3, spot.Z) * CFrame.Angles(0, yaw, 0)
end

local function scaled(size, k)
    return Vector3.new(math.max(0.05, size.X * k), math.max(0.05, size.Y * k), math.max(0.05, size.Z * k))
end

local function build(sync, parts, batch)
    local project = batch.project
    for i = 1, #parts, BATCH do
        if stop then break end
        local resize, color, material, anchor, collide = {}, {}, {}, {}, {}
        local meshes, meshSync, lights, lightSync = {}, {}, {}, {}
        local last = math.min(i + BATCH - 1, #parts)
        local made, frames, pending, late = {}, {}, last - i + 1, false
        for j = i, last do
            local p = parts[j]
            frames[j] = project.origin * CFrame.new((p.pos + Vector3.new(0, project.lift, 0)) * project.scale) * p.rot
            task.spawn(function()
                local part = try(sync, "CreatePart", p.kind, frames[j], workspace)
                if late and part then try(sync, "Remove", {part}) else made[j] = part end
                pending -= 1
            end)
        end
        local started = os.clock()
        while pending > 0 and os.clock() - started < 15 do task.wait() end
        late = pending > 0
        for j = i, last do
            local p, cf, part = parts[j], frames[j], made[j]
            if part then
                local entry = {Part = part, CFrame = cf, Size = scaled(p.size, project.scale)}
                table.insert(batch.parts, part)
                table.insert(batch.expected, entry)
                table.insert(resize, entry)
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
        if ui.bar then ui.bar.Size = UDim2.fromScale(last / #parts, 1) end
        task.wait(0.05)
    end
end

local function group(sync, batch)
    if #batch.parts == 0 then return end
    local model = try(sync, "CreateGroup", "Model", workspace, batch.parts)
    if model then try(sync, "SetName", {model}, batch.project.name:sub(1, 40)) end
end

local function lastBatch(userId)
    for i = #batches, 1, -1 do
        if not userId or batches[i].user == userId then return i end
    end
end

local function removeAt(sync, index)
    local batch = table.remove(batches, index)
    local alive = {}
    for _, part in ipairs(batch.parts) do
        if part.Parent then alive[#alive + 1] = part end
    end
    if #alive > 0 then try(sync, "Remove", alive) end
end

---------------- architect: AI designs, code computes geometry ----------------
local ARCHITECT = [[You are a meticulous architect. Output ONLY command lines, no prose, no markdown. The script computes exact geometry, so never make walls, windows or roofs from raw parts.
Studs. y up, ground y=0. Building centred on x=0 z=0, FRONT faces +Z. Use multiples of 0.25. Player is 5 tall, door 4 wide 7 high, storey about 10.
Commands (hex = RRGGBB; Mat = SmoothPlastic Wood WoodPlanks Brick Concrete Slate Marble Granite Metal Glass Cobblestone Neon Fabric):
frame hex Mat  (colour of window and door frames)
box x1 y1 z1 x2 y2 z2 hex Mat  (two opposite corners; slabs, beams, furniture, chimneys)
wall x1 z1 x2 z2 y h thickness hex Mat  (axis-aligned centreline; corners share endpoints)
door at w h hex  (on the wall above; at = centre distance from its lower-coordinate end)
window at w h sill cols rows  (on the wall above)
windows count w h sill cols rows  (evenly spaced on the wall above)
roof x1 z1 x2 z2 y h overhang gable|flat hex Mat
trim x1 z1 x2 z2 y h depth hex Mat  (band around a wall rectangle; depth = half wall thickness + 0.3; keep clear of doors)
column x z y h diameter hex Mat
rail x1 z1 x2 z2 y h hex Mat
stairs x z y rise width +x|-x|+z|-z hex Mat  (x z = bottom edge centre, direction of climb)
For small ornaments you may use a raw part: type x y z sx sy sz rx ry rz hex Mat [light] [trans=0.5], type = Normal Wedge Cylinder Ball.
Design like a real building: symmetry, windows aligned between storeys, contrasting colours, layered facade.]]

local BUILDING_WORDS = {"building", "house", "mansion", "villa", "cabin", "cottage", "castle", "tower", "skyscraper",
    "shop", "store", "cafe", "restaurant", "church", "temple", "school", "hospital", "hotel", "apartment", "office",
    "barn", "garage", "warehouse", "station", "bank", "library", "museum"}

local function isBuilding(text)
    text = text:lower()
    for _, word in ipairs(BUILDING_WORDS) do
        if text:find("%f[%a]" .. word) then return true end
    end
    return false
end

local function r(v) return math.floor(v * 100 + 0.5) / 100 end

local function material(name)
    local ok, mat = pcall(function() return Enum.Material[name] end)
    return ok and mat or Enum.Material.SmoothPlastic
end

local function colour(hex, default)
    hex = hex and hex:match("^#?(%x%x%x%x%x%x)$")
    return hex and Color3.fromHex(hex) or default or Color3.fromRGB(200, 200, 200)
end

local function piece(out, kind, pos, size, yaw, roll, col, mat, trans)
    if math.min(size.X, size.Y, size.Z) < 0.05 or #out >= MAX_PARTS then return end
    out[#out + 1] = {line = "", kind = kind, pos = pos, size = size, color = col, mat = mat,
        rot = CFrame.fromOrientation(0, math.rad(yaw), math.rad(roll)), trans = trans or 0, reflect = 0}
end

local function box(out, x1, y1, z1, x2, y2, z2, col, mat, trans)
    local a = Vector3.new(r(math.min(x1, x2)), r(math.min(y1, y2)), r(math.min(z1, z2)))
    local b = Vector3.new(r(math.max(x1, x2)), r(math.max(y1, y2)), r(math.max(z1, z2)))
    piece(out, "Normal", (a + b) / 2, b - a, 0, 0, col, mat, trans)
end

local function buildWall(out, w, frameCol, frameMat)
    local function slab(u1, u2, y1, y2, depth, col, mat, trans, shift)
        if u2 - u1 < 0.05 or y2 - y1 < 0.05 then return end
        local c = w.c + (shift or 0)
        if w.alongX then box(out, u1, y1, c - depth / 2, u2, y2, c + depth / 2, col, mat, trans)
        else box(out, c - depth / 2, y1, u1, c + depth / 2, y2, u2, col, mat, trans) end
    end
    table.sort(w.openings, function(p, q) return (p.door and not q.door) or (p.door == q.door and p.u < q.u) end)
    local used = {}
    for _, o in ipairs(w.openings) do
        o.u1, o.u2 = r(o.u - o.w / 2), r(o.u + o.w / 2)
        o.y1, o.y2 = r(w.y + o.sill), r(math.min(w.y + o.sill + o.h, w.y + w.h))
        local free = o.u1 >= w.a and o.u2 <= w.b
        for _, p in ipairs(used) do
            if o.u1 < p.u2 and o.u2 > p.u1 then free = false end
        end
        if free then used[#used + 1] = o end
    end
    table.sort(used, function(p, q) return p.u1 < q.u1 end)

    local cursor, t, f = w.a, w.t, 0.2
    for _, o in ipairs(used) do
        slab(cursor, o.u1, w.y, w.y + w.h, t, w.col, w.mat)
        slab(o.u1, o.u2, w.y, o.y1, t, w.col, w.mat)
        slab(o.u1, o.u2, o.y2, w.y + w.h, t, w.col, w.mat)
        cursor = o.u2
        local bottom = o.door and o.y1 or o.y1 + f
        slab(o.u1, o.u1 + f, bottom, o.y2, t + 0.2, frameCol, frameMat)
        slab(o.u2 - f, o.u2, bottom, o.y2, t + 0.2, frameCol, frameMat)
        slab(o.u1 + f, o.u2 - f, o.y2 - f, o.y2, t + 0.2, frameCol, frameMat)
        if o.door then
            slab(o.u1 + f, o.u2 - f, o.y1, o.y2 - f, 0.3, o.col, Enum.Material.Wood)
            for _, side in ipairs({-0.18, 0.18}) do
                slab(o.u1 + 0.6, o.u2 - 0.6, o.y1 + 0.5, o.y1 + o.h * 0.4, 0.06, o.col, Enum.Material.WoodPlanks, 0, side)
                slab(o.u1 + 0.6, o.u2 - 0.6, o.y1 + o.h * 0.5, o.y2 - 0.7, 0.06, o.col, Enum.Material.WoodPlanks, 0, side)
                slab(o.u2 - 0.55, o.u2 - 0.35, o.y1 + 3, o.y1 + 3.2, 0.2, Color3.fromRGB(212, 175, 55), Enum.Material.Metal, 0, side * 1.6)
            end
        else
            slab(o.u1, o.u2, o.y1, o.y1 + f, t + 0.6, frameCol, frameMat)
            slab(o.u1 + f, o.u2 - f, o.y1 + f, o.y2 - f, 0.1, Color3.fromRGB(150, 200, 230), Enum.Material.Glass, 0.5)
            local iw, ih = o.u2 - o.u1 - 2 * f, o.y2 - o.y1 - 2 * f
            for i = 1, o.cols - 1 do
                local u = o.u1 + f + iw * i / o.cols
                slab(u - 0.05, u + 0.05, o.y1 + f, o.y2 - f, 0.2, frameCol, frameMat)
            end
            for i = 1, o.rows - 1 do
                local y = o.y1 + f + ih * i / o.rows
                slab(o.u1 + f, o.u2 - f, y - 0.05, y + 0.05, 0.18, frameCol, frameMat)
            end
        end
    end
    slab(cursor, w.b, w.y, w.y + w.h, t, w.col, w.mat)
end

local function expand(text, limit)
    local out, walls, wall = {}, {}, nil
    local frameCol, frameMat = Color3.fromRGB(240, 240, 240), Enum.Material.SmoothPlastic
    for line in text:gmatch("[^\r\n]+") do
        local t = {}
        for word in line:gmatch("%S+") do t[#t + 1] = word end
        local cmd = (t[1] or ""):lower()
        local function n(i) return num(t[i]) end
        local function has(a, b)
            for i = a, b do if not n(i) then return false end end
            return true
        end

        if cmd == "frame" then
            frameCol, frameMat = colour(t[2], frameCol), material(t[3])
        elseif cmd == "box" and has(2, 7) then
            box(out, n(2), n(3), n(4), n(5), n(6), n(7), colour(t[8]), material(t[9]))
        elseif cmd == "wall" and has(2, 8) then
            local alongX = math.abs(n(4) - n(2)) >= math.abs(n(5) - n(3))
            local lo = alongX and math.min(n(2), n(4)) or math.min(n(3), n(5))
            local hi = alongX and math.max(n(2), n(4)) or math.max(n(3), n(5))
            local th = math.max(n(8), 0.2)
            local grow = alongX and th / 2 or -th / 2  -- X walls cover corners, Z walls butt into them
            wall = {alongX = alongX, lo = lo, len = hi - lo, a = r(lo - grow), b = r(hi + grow),
                c = alongX and n(3) or n(2), y = n(6), h = n(7), t = th,
                col = colour(t[9]), mat = material(t[10]), openings = {}}
            walls[#walls + 1] = wall
        elseif wall and cmd == "door" and has(2, 4) then
            table.insert(wall.openings, {door = true, u = wall.lo + n(2), w = n(3), h = n(4), sill = 0,
                col = colour(t[5], Color3.fromRGB(110, 70, 40))})
        elseif wall and (cmd == "window" or cmd == "windows") and has(2, 7) then
            local count = cmd == "windows" and math.clamp(math.floor(n(2)), 1, 20) or 1
            for i = 1, count do
                local at = cmd == "windows" and wall.len * i / (count + 1) or n(2)
                table.insert(wall.openings, {door = false, u = wall.lo + at, w = n(3), h = n(4), sill = n(5),
                    cols = math.clamp(math.floor(n(6)), 1, 6), rows = math.clamp(math.floor(n(7)), 1, 6)})
            end
        elseif cmd == "roof" and has(2, 8) then
            local o, y, h = n(8), n(6), n(7)
            local x1, x2 = math.min(n(2), n(4)) - o, math.max(n(2), n(4)) + o
            local z1, z2 = math.min(n(3), n(5)) - o, math.max(n(3), n(5)) + o
            local col, mat = colour(t[10]), material(t[11])
            if t[9] == "gable" then
                local w, d = x2 - x1, z2 - z1
                local mid = Vector3.new((x1 + x2) / 2, y + h / 2, (z1 + z2) / 2)
                if w >= d then
                    local size = Vector3.new(w, h, d / 2)
                    piece(out, "Wedge", mid + Vector3.new(0, 0, -d / 4), size, 0, 0, col, mat)
                    piece(out, "Wedge", mid + Vector3.new(0, 0, d / 4), size, 180, 0, col, mat)
                    box(out, x1, y + h - 0.2, mid.Z - 0.3, x2, y + h + 0.2, mid.Z + 0.3, frameCol, frameMat)
                else
                    local size = Vector3.new(d, h, w / 2)
                    piece(out, "Wedge", mid + Vector3.new(-w / 4, 0, 0), size, 90, 0, col, mat)
                    piece(out, "Wedge", mid + Vector3.new(w / 4, 0, 0), size, -90, 0, col, mat)
                    box(out, mid.X - 0.3, y + h - 0.2, z1, mid.X + 0.3, y + h + 0.2, z2, frameCol, frameMat)
                end
            else
                box(out, x1, y, z1, x2, y + 0.5, z2, col, mat)
                for _, z in ipairs({z1, z2 - 0.5}) do box(out, x1, y + 0.5, z, x2, y + 1.5, z + 0.5, col, mat) end
                for _, x in ipairs({x1, x2 - 0.5}) do box(out, x, y + 0.5, z1 + 0.5, x + 0.5, y + 1.5, z2 - 0.5, col, mat) end
            end
        elseif cmd == "trim" and has(2, 8) then
            local x1, x2 = math.min(n(2), n(4)), math.max(n(2), n(4))
            local z1, z2 = math.min(n(3), n(5)), math.max(n(3), n(5))
            local y, top, d, col, mat = n(6), n(6) + n(7), n(8), colour(t[9]), material(t[10])
            box(out, x1 - d, y, z1 - d, x2 + d, top, z1, col, mat)
            box(out, x1 - d, y, z2, x2 + d, top, z2 + d, col, mat)
            box(out, x1 - d, y, z1, x1, top, z2, col, mat)
            box(out, x2, y, z1, x2 + d, top, z2, col, mat)
        elseif cmd == "column" and has(2, 6) then
            local x, z, y, h, d = n(2), n(3), n(4), n(5), n(6)
            local col, mat, cap = colour(t[7]), material(t[8]), d * 0.7
            box(out, x - cap, y, z - cap, x + cap, y + 0.5, z + cap, col, mat)
            piece(out, "Cylinder", Vector3.new(x, y + h / 2, z), Vector3.new(h - 1, d, d), 0, 90, col, mat)
            box(out, x - cap, y + h - 0.5, z - cap, x + cap, y + h, z + cap, col, mat)
        elseif cmd == "rail" and has(2, 7) then
            local x1, z1, x2, z2, y, h = n(2), n(3), n(4), n(5), n(6), n(7)
            local col, mat = colour(t[8]), material(t[9])
            local posts = math.max(1, math.ceil(math.max(math.abs(x2 - x1), math.abs(z2 - z1)) / 1.5))
            for i = 0, posts do
                local x, z = x1 + (x2 - x1) * i / posts, z1 + (z2 - z1) * i / posts
                box(out, x - 0.1, y, z - 0.1, x + 0.1, y + h - 0.2, z + 0.1, col, mat)
            end
            box(out, math.min(x1, x2) - 0.15, y + h - 0.2, math.min(z1, z2) - 0.15,
                math.max(x1, x2) + 0.15, y + h, math.max(z1, z2) + 0.15, col, mat)
        elseif cmd == "stairs" and has(2, 6) then
            local x, z, y, rise, width = n(2), n(3), n(4), n(5), n(6)
            local sign, axis = (t[7] or "+z"):match("^([+-])([xz])$")
            if axis then
                local s = sign == "+" and 1 or -1
                local steps = math.clamp(math.ceil(rise / 0.75), 1, 40)
                for i = 1, steps do
                    local u1, u2, top = s * (i - 1), s * i, y + rise * i / steps
                    if axis == "x" then box(out, x + u1, y, z - width / 2, x + u2, top, z + width / 2, colour(t[8]), material(t[9]))
                    else box(out, x - width / 2, y, z + u1, x + width / 2, top, z + u2, colour(t[8]), material(t[9])) end
                end
            end
        elseif TYPES[t[1]] then
            for _, p in ipairs(parse(line, 1)) do
                if #out < MAX_PARTS then out[#out + 1] = p end
            end
        end
    end
    for _, w in ipairs(walls) do buildWall(out, w, frameCol, frameMat) end
    while #out > limit do table.remove(out) end
    return out
end

---------------- engineer: exact shapes for objects and vehicles ----------------
local ENGINEER = [[You are a master model maker. Output ONLY command lines, no prose, no markdown. The script computes exact geometry.
Studs. y up, ground y=0, front = +X, width along Z, centred on x=0 z=0. A player is 5 tall. hex = RRGGBB. Mat = SmoothPlastic Metal Neon Glass DiamondPlate Fabric Wood Slate Foil.
profile z1 z2 hex Mat x,y x,y x,y ...   (extrude a side-view outline of 3-20 points, edges never crossing: bodywork, tanks, fairings, seats, plates)
wheel x y z diameter width spokes tyrehex rimhex wire|alloy|knobby   (complete detailed wheel, axle along Z; never build wheels another way)
tube x1 y1 z1 x2 y2 z2 diameter hex Mat
curve d1 d2 hex Mat x,y,z x,y,z x,y,z ...   (smooth tapered pipe bent by control points: handlebars, exhausts, cables)
ribbon zwidth h1 h2 hex Mat x,y,z x,y,z x,y,z ...   (tapered flat curve: bow limbs, curved blades, straps)
arc x y z radius startDeg endDeg thickness width x|y|z hex Mat   (letter = axis it wraps around: fenders, wheel arches, guards, rings)
blade x y z length width thickness hex Mat   (straight sword blade pointing up from x y z)
box x1 y1 z1 x2 y2 z2 hex Mat
type x y z sx sy sz rx ry rz hex Mat [light] [mesh=Sphere]   (type = Normal Wedge Cylinder Ball Seat VehicleSeat)
Prefixes: mirror <command>   (also copies it to the -Z side)   repeat n dx dy dz <command>
Rules: every part connects; use mirror for paired items; correct real-world proportions; layer contrasting colors; obey requested colors.]]

local HINTS = {
    {"dirt ?bike", "Dirt bike: knobby wire wheels d4 w0.8 at x=-3.4 and 3.4, y=2. Long mirrored forks, high front fender y 4.6, flat tall seat y 4.3, slim tank, visible engine with fins, upswept exhaust, wide bars, number plate."},
    {"unicycle", "Unicycle: one wire wheel d4 at 0,2,0. Mirrored fork up to y 4.6, seat post to y 5.4, curved saddle, cranks and pedals at the hub."},
    {"bicycle", "Bicycle: wire wheels d4 w0.25 at x=-3 and 3, y=2. Frame tubes: bottom bracket -0.4,1.7; seat joint -1.1,3.9; head tube 1.9,4.3 to 2.15,3.5. Mirrored chainstays, seatstays and fork; drop or flat bars, saddle, chainring, chain, cranks, pedals."},
    {"motor", "Sports bike: alloy wheels d3.8 w1 at x=-3.1 and 3.1, y=1.9. Full side fairing and tank as layered profiles, raked forks, low clip-on bars, windscreen, kicked-up tail, engine, chain, twin discs, side exhaust, headlight and tail light."},
    {"sports? ?bike", "Sports bike: alloy wheels d3.8 w1 at x=-3.1 and 3.1, y=1.9. Full side fairing and tank as layered profiles, raked forks, low clip-on bars, windscreen, kicked-up tail, engine, chain, exhaust, headlight and tail light."},
    {"%f[%a]cars?%f[%A]", "Car: about 14 long, 6 wide. mirror wheel at x=-4.5 and 4.5, y=1.6, z=2.8, d3.2 w1 alloy. Body profile z -2.8 to 2.8 with notched wheel arches, separate glass and roof profiles, mirrored arches, doors, mirrors, lights, grille, bumpers, exhausts, seats, steering wheel."},
    {"sword", "Sword: stands vertical, total 7 tall. pommel, wrapped grip y 0.4-1.8 (use repeat), ornate symmetrical crossguard using curve on both sides of x=0, gem, then blade from y 2.1."},
    {"katana", "Katana: curved blade with ribbon, round guard, wrapped grip with repeat diamonds, pommel cap, scabbard beside it."},
    {"%f[%a]bow%f[%A]", "Bow: stands vertical, 6 tall, in the XY plane. Two symmetrical ribbon limbs (upper and lower) with recurved tips, wrapped grip, thin string tube tip to tip, nocked arrow with head and fletching."},
}

local function hint(text)
    text = text:lower()
    for _, h in ipairs(HINTS) do
        if text:find(h[1]) then return "\nBlueprint: " .. h[2] end
    end
    return ""
end

local function solid(out, kind, pos, size, right, up, back, col, mat)
    if math.min(size.X, size.Y, size.Z) < 0.05 or #out >= MAX_PARTS then return end
    out[#out + 1] = {line = "", kind = kind, pos = pos, size = size, color = col, mat = mat, reflect = 0,
        rot = CFrame.fromMatrix(Vector3.zero, right, up, back), trans = mat == Enum.Material.Glass and 0.4 or 0}
end

-- a straight piece from a to b: h = height in side view, w = width
local function beam(out, a, b, h, w, col, mat, round)
    local d = b - a
    if d.Magnitude < 0.05 then return end
    local right = d.Unit
    local ref = math.abs(right.Y) < 0.99 and Vector3.yAxis or Vector3.xAxis
    local back = right:Cross(ref).Unit
    solid(out, round and "Cylinder" or "Normal", (a + b) / 2, Vector3.new(d.Magnitude, h, w), right, back:Cross(right), back, col, mat)
end

local function curve(out, pts, s1, s2, width, col, mat)
    if #pts < 2 then return end
    local length = 0
    for i = 2, #pts do length += (pts[i] - pts[i - 1]).Magnitude end
    local function at(t)
        local q = table.clone(pts)
        for n = #q - 1, 1, -1 do
            for i = 1, n do q[i] = q[i]:Lerp(q[i + 1], t) end
        end
        return q[1]
    end
    local steps = math.clamp(math.ceil(length / 0.4), 4, 28)
    for i = 1, steps do
        local a, b = at((i - 1) / steps), at(i / steps)
        local size = s1 + (s2 - s1) * (i - 0.5) / steps
        if (b - a).Magnitude > 0.01 then
            local over = (b - a).Unit * size * 0.15
            beam(out, a - over, b + over, size, width or size, col, mat, not width)
        end
    end
end

local function arc(out, c, radius, a0, a1, thick, width, axis, col, mat, segments)
    local u = axis == "x" and Vector3.zAxis or Vector3.xAxis
    local v = axis == "y" and Vector3.zAxis or Vector3.yAxis
    local count = segments or math.clamp(math.ceil(math.abs(a1 - a0) / 15), 1, 48)
    local step = math.rad(a1 - a0) / count
    local length = 2 * (radius + thick / 2) * math.tan(math.abs(step) / 2)
    for i = 1, count do
        local angle = math.rad(a0) + step * (i - 0.5)
        local radial = u * math.cos(angle) + v * math.sin(angle)
        local tangent = v * math.cos(angle) - u * math.sin(angle)
        solid(out, "Normal", c + radial * radius, Vector3.new(length, thick, width), tangent, radial, tangent:Cross(radial), col, mat)
    end
end

local function wheel(out, c, dia, width, spokes, tyre, rim, style)
    local R, T = dia / 2, dia * 0.13
    local plastic, metal = Enum.Material.SmoothPlastic, Enum.Material.Metal
    local dark = Color3.fromRGB(45, 45, 50)
    arc(out, c, R - T / 2, 0, 360, T, width, "z", tyre, plastic, 24)
    arc(out, c, R - T * 0.75, 0, 360, T * 0.5, width * 1.15, "z", tyre, plastic, 24)
    local rimR = R - T - dia * 0.03
    arc(out, c, rimR, 0, 360, dia * 0.06, width * 0.75, "z", rim, metal, 24)
    for _, side in ipairs({-1, 1}) do
        arc(out, c + Vector3.new(0, 0, side * width * 0.42), rimR - dia * 0.02, 0, 360, 0.08, 0.08, "z", rim, metal, 24)
    end
    local axle = Vector3.new(0, 0, width * 0.7)
    beam(out, c - axle, c + axle, dia * 0.12, dia * 0.12, rim, metal, true)
    beam(out, c - axle * 1.15, c + axle * 1.15, dia * 0.06, dia * 0.06, dark, metal, true)
    beam(out, c + axle * 0.65, c + axle * 0.65 + Vector3.new(0, 0, 0.08), dia * 0.38, dia * 0.38, Color3.fromRGB(150, 150, 155), metal, true)
    local count = math.clamp(math.floor(spokes), 3, 36)
    for i = 1, count do
        local angle = 2 * math.pi * i / count
        local radial = Vector3.new(math.cos(angle), math.sin(angle), 0)
        if style == "alloy" then
            beam(out, c, c + radial * rimR, dia * 0.09, width * 0.25, rim, metal)
        else
            local z = Vector3.new(0, 0, (i % 2 == 0 and 1 or -1) * width * 0.35)
            local thin = math.max(0.06, dia * 0.015)
            beam(out, c + z + radial * dia * 0.05, c + radial * rimR, thin, thin, rim, metal, true)
        end
    end
    if style == "knobby" then
        for i = 1, 24 do
            local angle = 2 * math.pi * (i - 0.5) / 24
            local radial = Vector3.new(math.cos(angle), math.sin(angle), 0)
            local tangent = Vector3.new(-math.sin(angle), math.cos(angle), 0)
            solid(out, "Normal", c + radial * (R + 0.04), Vector3.new(dia * 0.06, 0.12, width * 0.85), tangent, radial, tangent:Cross(radial), tyre, plastic)
        end
    end
end

local function triangle(out, a, b, c, thick, col, mat)
    local ab, ac, bc = b - a, c - a, c - b
    local abd, acd, bcd = ab:Dot(ab), ac:Dot(ac), bc:Dot(bc)
    if abd > acd and abd > bcd then c, a = a, c
    elseif acd > bcd and acd > abd then a, b = b, a end
    ab, ac, bc = b - a, c - a, c - b
    local right = ac:Cross(ab).Unit
    local up, back = bc:Cross(right).Unit, bc.Unit
    local height = math.abs(ab:Dot(up))
    solid(out, "Wedge", (a + b) / 2, Vector3.new(thick, height, math.abs(ab:Dot(back))), right, up, back, col, mat)
    solid(out, "Wedge", (a + c) / 2, Vector3.new(thick, height, math.abs(ac:Dot(back))), -right, up, -back, col, mat)
end

local function profile(out, pts, z1, z2, col, mat)
    local function cross(a, b, c) return (b.X - a.X) * (c.Y - a.Y) - (b.Y - a.Y) * (c.X - a.X) end
    local z, thick = (z1 + z2) / 2, math.abs(z2 - z1)
    local poly, area = {}, 0
    for i, p in ipairs(pts) do
        local prev, nxt = pts[(i - 2) % #pts + 1], pts[i % #pts + 1]
        area += p.X * nxt.Y - nxt.X * p.Y
        if math.abs(cross(prev, p, nxt)) > 1e-6 then poly[#poly + 1] = Vector3.new(p.X, p.Y, z) end
    end
    if area < 0 then
        for i = 1, math.floor(#poly / 2) do poly[i], poly[#poly - i + 1] = poly[#poly - i + 1], poly[i] end
    end
    while #poly >= 3 do
        local found = false
        for i = 1, #poly do
            local a, b, c = poly[(i - 2) % #poly + 1], poly[i], poly[i % #poly + 1]
            if cross(a, b, c) > 1e-6 then
                local clear = true
                for _, p in ipairs(poly) do
                    if p ~= a and p ~= b and p ~= c and cross(a, b, p) >= 0 and cross(b, c, p) >= 0 and cross(c, a, p) >= 0 then
                        clear = false
                        break
                    end
                end
                if clear then
                    triangle(out, a, b, c, thick, col, mat)
                    table.remove(poly, i)
                    found = true
                    break
                end
            end
        end
        if not found then break end
    end
end

local function blade(out, base, length, width, thick, col, mat)
    local w, tip = width / 2, length * 0.18
    local pts = {}
    for _, p in ipairs({{-w, 0}, {w, 0}, {w, length - tip}, {0, length}, {-w, length - tip}}) do
        pts[#pts + 1] = base + Vector3.new(p[1], p[2], 0)
    end
    profile(out, pts, base.Z - thick / 2, base.Z + thick / 2, col, mat)
    for _, side in ipairs({-1, 1}) do
        local z = base.Z + side * (thick / 2 + 0.02)
        box(out, base.X - width * 0.08, base.Y + 0.2, z - 0.03, base.X + width * 0.08, base.Y + length * 0.72, z + 0.03,
            col:Lerp(Color3.new(0, 0, 0), 0.35), mat)
        box(out, base.X + side * w - 0.04, base.Y, base.Z - 0.03, base.X + side * w + 0.04, base.Y + length - tip, base.Z + 0.03,
            col:Lerp(Color3.new(1, 1, 1), 0.5), mat)
    end
end

local function point(word)
    local v = {}
    for n in word:gmatch("[^,]+") do v[#v + 1] = num(n) end
    return #v >= 2 and Vector3.new(v[1], v[2], v[3] or 0) or nil
end

local function flip(v) return Vector3.new(v.X, v.Y, -v.Z) end

local function command(out, t, depth)
    local cmd = (t[1] or ""):lower()
    local function n(i) return num(t[i]) end
    local function has(a, b)
        for i = a, b do if not n(i) then return false end end
        return true
    end
    local function points(from)
        local list = {}
        for i = from, math.min(#t, from + 23) do list[#list + 1] = point(t[i]) end
        return list
    end
    local function add(p)
        if #out < MAX_PARTS then out[#out + 1] = p end
    end

    if cmd == "mirror" and depth < 3 then
        local made = {}
        command(made, {table.unpack(t, 2)}, depth + 1)
        for _, p in ipairs(made) do
            add(p)
            local q, c = table.clone(p), p.rot
            q.pos = flip(p.pos)
            q.rot = CFrame.fromMatrix(Vector3.zero, -flip(c.RightVector), flip(c.UpVector), flip(-c.LookVector))
            if math.abs(p.pos.Z) > 0.01 then add(q) end
        end
    elseif cmd == "repeat" and depth < 3 and has(2, 5) then
        local made = {}
        command(made, {table.unpack(t, 6)}, depth + 1)
        for k = 0, math.clamp(math.floor(n(2)), 1, 60) - 1 do
            for _, p in ipairs(made) do
                local q = table.clone(p)
                q.pos = p.pos + Vector3.new(n(3), n(4), n(5)) * k
                add(q)
            end
        end
    elseif cmd == "box" and has(2, 7) then
        box(out, n(2), n(3), n(4), n(5), n(6), n(7), colour(t[8]), material(t[9]))
    elseif cmd == "tube" and has(2, 8) then
        beam(out, Vector3.new(n(2), n(3), n(4)), Vector3.new(n(5), n(6), n(7)), n(8), n(8), colour(t[9]), material(t[10]), true)
    elseif cmd == "curve" and has(2, 3) then
        curve(out, points(6), n(2), n(3), nil, colour(t[4]), material(t[5]))
    elseif cmd == "ribbon" and has(2, 4) then
        curve(out, points(7), n(3), n(4), n(2), colour(t[5]), material(t[6]))
    elseif cmd == "arc" and has(2, 9) then
        arc(out, Vector3.new(n(2), n(3), n(4)), n(5), n(6), n(7), n(8), n(9), t[10], colour(t[11]), material(t[12]))
    elseif cmd == "wheel" and has(2, 7) then
        wheel(out, Vector3.new(n(2), n(3), n(4)), n(5), n(6), n(7), colour(t[8]), colour(t[9]), t[10])
    elseif cmd == "blade" and has(2, 7) then
        blade(out, Vector3.new(n(2), n(3), n(4)), n(5), n(6), n(7), colour(t[8]), material(t[9]))
    elseif cmd == "profile" and has(2, 3) then
        profile(out, points(6), n(2), n(3), colour(t[4]), material(t[5]))
    elseif TYPES[t[1]] then
        for _, p in ipairs(parse(table.concat(t, " "), 1)) do add(p) end
    end
end

local function engineer(text, limit)
    local out = {}
    for line in text:gmatch("[^\r\n]+") do
        local t = {}
        for word in line:gmatch("%S+") do t[#t + 1] = word end
        command(out, t, 0)
    end
    while #out > limit do table.remove(out) end
    return out
end

-- lowest and most forward point of a part (wedges have only 6 corners)
local function extents(p)
    local low, front = math.huge, -math.huge
    for x = -1, 1, 2 do
        for y = -1, 1, 2 do
            for z = -1, 1, 2 do
                if not (p.kind == "Wedge" and y == 1 and z == -1) then
                    local v = p.pos + p.rot:PointToWorldSpace(Vector3.new(x, y, z) * p.size / 2)
                    low, front = math.min(low, v.Y), math.max(front, v.Z)
                end
            end
        end
    end
    return low, front
end

local function verify(sync, batch)
    local function wrong()
        local bad = {}
        for _, e in ipairs(batch.expected) do
            if e.Part.Parent and ((e.Part.Size - e.Size).Magnitude > 0.01 or (e.Part.Position - e.CFrame.Position).Magnitude > 0.01) then
                bad[#bad + 1] = e
            end
        end
        return bad
    end
    task.wait(1)
    local bad = wrong()
    if #bad > 0 then
        try(sync, "SyncResize", bad)
        task.wait(1)
        bad = wrong()
    end
    return #bad
end

---------------- quality pass ----------------
local function bounds(p)
    local r, h = p.rot, p.size / 2
    local x, y, z = r.RightVector, r.UpVector, r.LookVector
    local e = Vector3.new(
        math.abs(x.X) * h.X + math.abs(y.X) * h.Y + math.abs(z.X) * h.Z,
        math.abs(x.Y) * h.X + math.abs(y.Y) * h.Y + math.abs(z.Y) * h.Z,
        math.abs(x.Z) * h.X + math.abs(y.Z) * h.Y + math.abs(z.Z) * h.Z)
    return {lo = p.pos - e, hi = p.pos + e}
end

local function touching(a, b)
    local m = 0.1
    return a.lo.X <= b.hi.X + m and b.lo.X <= a.hi.X + m
        and a.lo.Y <= b.hi.Y + m and b.lo.Y <= a.hi.Y + m
        and a.lo.Z <= b.hi.Z + m and b.lo.Z <= a.hi.Z + m
end

-- drops exact duplicates (flicker) and stray parts that touch nothing
local function clean(parts, existing)
    local unique, seen = {}, {}
    for _, p in ipairs(parts) do
        local u, l = p.rot.UpVector, p.rot.LookVector
        local key = string.format("%s %.2f %.2f %.2f %.2f %.2f %.2f %.2f %.2f %.2f %.2f %.2f %.2f", p.kind,
            p.pos.X, p.pos.Y, p.pos.Z, p.size.X, p.size.Y, p.size.Z, u.X, u.Y, u.Z, l.X, l.Y, l.Z)
        if not seen[key] then
            seen[key] = true
            p.box = bounds(p)
            unique[#unique + 1] = p
        end
    end
    local ground = math.huge
    for _, p in ipairs(unique) do ground = math.min(ground, p.box.lo.Y) end
    for _, b in ipairs(existing) do ground = math.min(ground, b.lo.Y) end

    local kept = {}
    for i, p in ipairs(unique) do
        local joined = #unique == 1 or p.box.lo.Y <= ground + 0.1
        for j, q in ipairs(unique) do
            if joined then break end
            joined = i ~= j and touching(p.box, q.box)
        end
        for _, b in ipairs(existing) do
            if joined then break end
            joined = touching(p.box, b)
        end
        if joined then kept[#kept + 1] = p end
    end
    return kept, #parts - #kept
end

---------------- projects ----------------
local DESIGN_FILE = "f3xai_designs.json"

local function collect(project)
    local used, boxes, sources, entries = 0, {}, {}, {}
    for _, b in ipairs(batches) do
        if b.project == project then
            used += #b.parts
            for _, box in ipairs(b.boxes) do boxes[#boxes + 1] = box end
            for _, src in ipairs(b.sources) do sources[#sources + 1] = src end
            for _, e in ipairs(b.expected) do
                if e.Part.Parent then entries[#entries + 1] = e end
            end
        end
    end
    return used, boxes, sources, entries
end

local function newBatch(player, project)
    local batch = {user = player.UserId, project = project, parts = {}, expected = {}, boxes = {}, sources = {}, dropped = 0}
    batches[#batches + 1] = batch
    return batch
end

local function setOrigin(player, project, parts)
    local low, front = math.huge, 0
    for _, p in ipairs(parts) do
        local l, f = extents(p)
        low, front = math.min(low, l), math.max(front, f)
    end
    project.lift = -low
    project.origin = project.origin or originFor(player, front * project.scale + 10, true)
end

local function place(sync, batch, source, parts)
    local _, existing = collect(batch.project)
    local kept, dropped = clean(parts, existing)
    batch.dropped += dropped
    batch.sources[#batch.sources + 1] = source
    for _, p in ipairs(kept) do batch.boxes[#batch.boxes + 1] = p.box end
    build(sync, kept, batch)
end

local function finish(player, sync, batch)
    if #batch.parts == 0 then
        table.remove(batches, table.find(batches, batch))
        error("no parts were placed (stopped, or F3X refused)")
    end
    local off = verify(sync, batch)
    group(sync, batch)
    reply(player, ("done: %d parts, %d outside 0.01, %d stray removed"):format(#batch.parts, off, batch.dropped))
end

local function design(player, sync, request, base, spot)
    local project = base and base.project
    if not project then
        project = {name = request, building = isBuilding(request), scale = spot and spot.scale or 1, origin = spot and spot.origin}
    end
    local building = project.building
    local system = building and ARCHITECT or ENGINEER .. hint(project.name)
    local expander = building and expand or engineer
    local used, _, sources = collect(project)
    assert(used < MAX_PARTS, "part limit reached")

    local head = "Request: " .. project.name
    local task1 = building and "\nPASS 1, STRUCTURE ONLY: floor slabs, exterior and interior walls with all doors and windows, roof."
        or "\nPASS 1: the complete object with every main shape and mechanism."
    if base then
        task1 = "\nExisting design:\n" .. table.concat(sources, "\n"):sub(1, 5000) .. "\nADD ONLY new commands for: " ..
            request .. (building and " (no new wall openings)" or "")
    end
    local task2 = building and "\nPASS 2, DETAILS ONLY: trim, cornices, columns, porch, steps, rails, chimney, lamps, furniture. No walls. Do not block doors or windows."
        or "\nPASS 2, FINE DETAILS ONLY: bolts, trim lines, cables, pipes, vents, seams, grips, lights, badges, engravings. Attach to existing surfaces; do not repeat what exists."

    reply(player, base and "adding details..." or "designing...")
    local first = chat(system, head .. task1, 5000, "medium")
    local parts = expander(first, MAX_PARTS - used)
    assert(#parts > 0, "AI returned no usable design")
    if not base then setOrigin(player, project, parts) end

    local batch = newBatch(player, project)
    place(sync, batch, first, parts)

    if not base and not stop and #batch.parts < MAX_PARTS then
        notify("Adding details...")
        local ok, err = pcall(function()
            local extra = chat(system, head .. "\nAlready built:\n" .. first:sub(1, 4500) .. task2, 4500, "medium")
            place(sync, batch, extra, expander(extra, MAX_PARTS - #batch.parts))
        end)
        if not ok then warn("[F3X AI] detail pass:", err) end
    end
    finish(player, sync, batch)
end

local function saved()
    local ok, data = pcall(HttpService.JSONDecode, HttpService, readFile(DESIGN_FILE) or "")
    return ok and type(data) == "table" and data or {}
end

local function save(player, project, name)
    assert(writefile, "executor can't write files")
    local _, _, sources = collect(project)
    local all = saved()
    all[name] = {name = project.name, building = project.building, sources = sources}
    writefile(DESIGN_FILE, HttpService:JSONEncode(all))
    reply(player, "saved as " .. name)
end

-- rebuilds a saved design without calling the AI
local function load(player, sync, name)
    local data = saved()[name]
    assert(data, "no saved design called " .. name)
    local project = {name = data.name, building = data.building, scale = 1}
    local expander = data.building and expand or engineer
    local lists, all = {}, {}
    for i, source in ipairs(data.sources) do
        lists[i] = expander(source, MAX_PARTS - #all)
        for _, p in ipairs(lists[i]) do all[#all + 1] = p end
    end
    assert(#all > 0, "saved design is empty")
    setOrigin(player, project, all)
    local batch = newBatch(player, project)
    for i, source in ipairs(data.sources) do
        if stop then break end
        place(sync, batch, source, lists[i])
    end
    finish(player, sync, batch)
end

-- move / rotate / scale the whole build without calling the AI
local function transform(player, sync, project, verb, a, b, c)
    local _, _, _, entries = collect(project)
    local old, new, k = project.origin, project.origin, 1
    if verb == "move" then
        new = old + old:VectorToWorldSpace(Vector3.new(a, b, c))
    elseif verb == "rotate" then
        new = old * CFrame.Angles(0, math.rad(a), 0)
    else
        k = math.clamp(project.scale * a, 0.25, 5) / project.scale
    end
    for _, e in ipairs(entries) do
        local rel = old:ToObjectSpace(e.CFrame)
        e.CFrame = new * CFrame.new(rel.Position * k) * (rel - rel.Position)
        e.Size = scaled(e.Size, k)
    end
    project.origin, project.scale = new, project.scale * k
    for i = 1, #entries, 100 do
        local slice = {}
        for j = i, math.min(i + 99, #entries) do slice[#slice + 1] = entries[j] end
        try(sync, "SyncResize", slice)
        task.wait(0.05)
    end
    reply(player, verb .. " done")
end

---------------- jobs ----------------
local HELP = "!ai <thing> | add/redo <text> | undo | clear | move x y z | rotate deg | scale n | save/load name | designs | status | stop"

local function run(player, verb, rest)
    local admin = rank(player) >= 2
    local index = lastBatch(player.UserId) or (admin and lastBatch())
    local batch = index and batches[index]
    local sync = getSync()

    if verb == "undo" then
        if index then removeAt(sync, index) end
        return reply(player, index and "undone" or "nothing to undo")
    elseif verb == "clear" then
        for i = #batches, 1, -1 do
            if admin or batches[i].user == player.UserId then removeAt(sync, i) end
        end
        return reply(player, "cleared")
    elseif verb == "load" then
        return load(player, sync, rest:lower())
    elseif verb == "build" then
        return design(player, sync, rest)
    end

    assert(batch, "build something first")
    local project = batch.project
    if verb == "add" then
        design(player, sync, rest, batch)
    elseif verb == "save" then
        save(player, project, rest:lower())
    elseif verb == "redo" then
        -- build the new version first, remove the old one only if that worked
        local old = {}
        for _, b in ipairs(batches) do
            if b.project == project then old[#old + 1] = b end
        end
        local request = rest == "" and project.name or (project.name .. ". Changes: " .. rest):sub(1, 400)
        design(player, sync, request, nil, {origin = project.origin, scale = project.scale})
        for _, b in ipairs(old) do
            local i = table.find(batches, b)
            if i then removeAt(sync, i) end
        end
    else
        local v = {}
        for word in rest:gmatch("%S+") do v[#v + 1] = num(word) end
        transform(player, sync, project, verb, v[1], v[2], v[3])
    end
end

local function pump()
    if busy then return end
    busy = true
    task.spawn(function()
        while #queue > 0 do
            local job = table.remove(queue, 1)
            stop, jobUser = false, job.player.UserId
            if job.player.Parent and rank(job.player) >= 1 then
                local ok, err = pcall(run, job.player, job.verb, job.rest)
                if not ok then
                    warn("[F3X AI]", err)
                    notify(err)
                    if job.player ~= LP then say("[AI] " .. job.player.Name .. ": that didn't work") end
                end
            end
        end
        busy, jobUser = false, nil
    end)
end

local function dropJobs(userId)
    for i = #queue, 1, -1 do
        if not userId or queue[i].player.UserId == userId then table.remove(queue, i) end
    end
end

local function classify(arg)
    local word, rest = arg:match("^(%S+)%s*(.*)$")
    local verb = word:lower()
    local numbers, good = 0, true
    for w in rest:gmatch("%S+") do
        if num(w) then numbers += 1 else good = false end
    end
    if verb == "undo" or verb == "clear" or verb == "redo" then
        if verb == "redo" or rest == "" then return verb, rest end
    elseif verb == "add" and rest ~= "" then
        return verb, rest
    elseif (verb == "save" or verb == "load") and rest:match("^[%w_%-]+$") then
        return verb, rest
    elseif good and ((verb == "move" and numbers == 3) or ((verb == "rotate" or verb == "scale") and numbers == 1)) then
        return verb, rest
    end
    return "build", arg
end

local function handle(player, msg)
    if not player or rank(player) < 1 then return end
    msg = msg:gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"'):gsub("&apos;", "'"):gsub("&amp;", "&")
    local cmd, arg = msg:match("^%s*!(%a+)%s*(.-)%s*$")
    if not cmd then return end
    cmd = cmd:lower()
    if MOD[cmd] then return moderate(player, cmd, arg) end
    if cmd ~= "ai" or arg == "" then return end

    local lower = arg:lower()
    if lower == "help" then return reply(player, HELP) end
    if lower == "keys" then
        if player == LP then showKeys() end
        return
    end
    if lower == "panel" then
        if player == LP and ui.show then ui.show() end
        return
    end
    if lower == "status" then
        return reply(player, (busy and "working" or "idle") .. ", " .. #queue .. " queued")
    end
    if lower == "designs" then
        local names = {}
        for name in pairs(saved()) do names[#names + 1] = name end
        return reply(player, #names > 0 and table.concat(names, ", ") or "no saved designs")
    end
    if lower == "stop" then
        local admin = rank(player) >= 2
        dropJobs(not admin and player.UserId or nil)
        if busy and (admin or jobUser == player.UserId) then stop = true end
        return reply(player, "stopping")
    end

    local verb, rest = classify(arg:sub(1, 400))
    if verb == "save" and rank(player) < 2 then return reply(player, "only admins can save") end
    if rank(player) == 1 and (verb == "build" or verb == "add" or verb == "redo" or verb == "load") then
        if os.clock() - (lastUse[player.UserId] or -100) < 20 then return reply(player, "wait 20s between requests") end
        lastUse[player.UserId] = os.clock()
    end
    if #queue >= 5 then return reply(player, "queue is full") end
    queue[#queue + 1] = {player = player, verb = verb, rest = rest}
    if busy then reply(player, "queued #" .. #queue) end
    pump()
end

---------------- start ----------------
if env.F3XAI_STOP then env.F3XAI_STOP() end
env.F3XAI_STOP = function() stop = true dropJobs() end
if env.F3XAI_CONN then env.F3XAI_CONN:Disconnect() end
for _, c in ipairs(env.F3XAI_CONNS or {}) do c:Disconnect() end
env.F3XAI_CONNS = {}
local function hook(signal, fn) table.insert(env.F3XAI_CONNS, signal:Connect(fn)) end

local function showPanel()
    local UserInputService = game:GetService("UserInputService")
    local parent = gethui and gethui() or game:GetService("CoreGui")
    local old = parent:FindFirstChild("F3XAIPanel")
    if old then old:Destroy() end
    local gui = Instance.new("ScreenGui")
    gui.Name, gui.ResetOnSpawn, gui.Parent = "F3XAIPanel", false, parent
    local mint, white = Color3.fromRGB(94, 234, 212), Color3.fromRGB(235, 240, 255)
    local indigo = Color3.fromRGB(55, 58, 110)

    local function make(class, owner, x, y, w, h, props)
        local obj = Instance.new(class)
        obj.Position, obj.Size = UDim2.fromOffset(x, y), UDim2.fromOffset(w, h)
        obj.BorderSizePixel, obj.BackgroundColor3 = 0, indigo
        if class ~= "Frame" then obj.TextColor3, obj.Font, obj.TextSize = white, Enum.Font.Code, 13 end
        for k, v in pairs(props or {}) do obj[k] = v end
        Instance.new("UICorner", obj).CornerRadius = UDim.new(0, 8)
        obj.Parent = owner
        return obj
    end

    local panel = make("Frame", gui, 12, 80, 290, 224, {BackgroundColor3 = Color3.fromRGB(16, 18, 32), BackgroundTransparency = 0.15, Active = true})
    local stroke = Instance.new("UIStroke", panel)
    stroke.Color, stroke.Transparency = mint, 0.5
    local title = make("TextLabel", panel, 10, 4, 230, 30, {Text = "F3X AI | Made by Jordan", BackgroundTransparency = 1, Active = true})
    local mini = make("TextButton", panel, 250, 6, 32, 26, {Text = "-"})
    local body = make("Frame", panel, 10, 36, 270, 180, {BackgroundTransparency = 1})
    ui.status = make("TextLabel", body, 0, 0, 270, 30, {Text = "Ready", BackgroundTransparency = 1, TextWrapped = true, TextSize = 12})
    local track = make("Frame", body, 0, 34, 270, 6)
    ui.bar = make("Frame", track, 0, 0, 0, 6, {BackgroundColor3 = mint})
    local box = make("TextBox", body, 0, 48, 270, 44, {Text = "", PlaceholderText = "red sports bike...", ClearTextOnFocus = false, TextWrapped = true})

    local buttons = {
        {"Build", function() return box.Text end}, {"Add", function() return "add " .. box.Text end},
        {"Redo", function() return "redo " .. box.Text end}, {"Undo", function() return "undo" end},
        {"Stop", function() return "stop" end}, {"Keys", function() return "keys" end},
    }
    for i, b in ipairs(buttons) do
        local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
        local button = make("TextButton", body, col * 92, 100 + row * 40, 86, 34, {Text = b[1]})
        button.Activated:Connect(function() handle(LP, "!ai " .. b[2]()) end)
    end

    local open = true
    mini.Activated:Connect(function()
        open = not open
        body.Visible, mini.Text = open, open and "-" or "+"
        TweenService:Create(panel, TweenInfo.new(0.3, Enum.EasingStyle.Back), {Size = UDim2.fromOffset(290, open and 224 or 38)}):Play()
    end)

    local drag, from, at
    title.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
            drag, from, at = input, input.Position, panel.Position
        end
    end)
    hook(UserInputService.InputChanged, function(input)
        if drag and (input == drag or input.UserInputType == Enum.UserInputType.MouseMovement) then
            local d = input.Position - from
            panel.Position = UDim2.new(at.X.Scale, at.X.Offset + d.X, at.Y.Scale, at.Y.Offset + d.Y)
        end
    end)
    hook(UserInputService.InputEnded, function(input)
        if input == drag or input.UserInputType == Enum.UserInputType.MouseButton1 then drag = nil end
    end)
end
ui.show = showPanel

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
hook(Players.PlayerRemoving, function(p)
    dropJobs(p.UserId)
    if jobUser == p.UserId then stop = true end
end)

loadPerms()
showPanel()
if setKeys(env.GROQ_KEY or readFile(KEY_FILE) or "") == 0 then showKeys() end
notify("v5 loaded, !ai help")
