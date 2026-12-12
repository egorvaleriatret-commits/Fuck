local SHOW_INTRO = true
local ICON = "rbxassetid://10734975692"
local BRUTE = { 58, -58, 86, -86, 0 }
local SWEEP = { 0, 30, -30, 45, -45, 58, -58, 72, -72, 86, -86 }
local WB_HITBOXES = { "head", "chest", "pelvis" }
local HIT_IMAGES = {
    "rbxassetid://6998030202", "rbxassetid://11102622954", "rbxassetid://9776220896",
    "rbxassetid://6998152591", "rbxassetid://6998030955", "rbxassetid://7284437208",
    "rbxassetid://12316920007", "rbxassetid://6449528328",
}

local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

local sw, sh = render.screen_size()

local function clampN(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function norm(a)
    return (a + 180) % 360 - 180
end

local function sgn(v)
    if v >= 0 then return 1 end
    return -1
end

local function angDist(a, b)
    return math.abs(norm(a - b))
end

local function yawVec(deg)
    local r = math.rad(deg)
    return Vector3.new(math.sin(r), 0, math.cos(r))
end

local function bucket(a)
    return math.floor(a / 10 + 0.5)
end

local function lp()
    return entity.get_local_player()
end

local function alive(p)
    return p ~= nil and entity.is_alive(p)
end

local K = {}
local ENM = { tick = -1, list = {}, anyTick = -1, any = false }
local HBC = { tick = -1, map = {} }

local function getEnemies()
    local tc = globals.tickcount()
    if ENM.tick ~= tc then
        ENM.tick = tc
        local ok, list = pcall(entity.get_enemies)
        if ok and type(list) == "table" then
            ENM.list = list
        else
            ENM.list = {}
        end
    end
    return ENM.list
end

local function hitboxPos(p, name)
    if p == lp() then
        return entity.get_player_hitbox_position(p, name)
    end
    local tc = globals.tickcount()
    if HBC.tick ~= tc then
        HBC.tick = tc
        HBC.map = {}
    end
    local row = HBC.map[p]
    if not row then
        row = {}
        HBC.map[p] = row
    end
    local v = row[name]
    if v == nil then
        v = entity.get_player_hitbox_position(p, name) or false
        row[name] = v
    end
    return v or nil
end

K.anyEnemy = function()
    local tc = globals.tickcount()
    if ENM.anyTick ~= tc then
        ENM.anyTick = tc
        ENM.any = false
        for _, e in ipairs(getEnemies()) do
            if alive(e) then
                ENM.any = true
                break
            end
        end
    end
    return ENM.any
end

K.sorted = function(eye)
    local tcN = globals.tickcount()
    local sc = K.sortCache
    if sc and sc.tc == tcN and sc.list then return sc.list end
    local out = {}
    for _, e in ipairs(getEnemies()) do
        if alive(e) then
            local pos = entity.get_player_position(e)
            out[#out + 1] = { e = e, d = pos and (pos - eye).Magnitude or 1e9 }
        end
    end
    table.sort(out, function(a, b) return a.d < b.d end)
    local list = {}
    for i = 1, #out do
        list[i] = out[i].e
    end
    K.sortCache = { tc = tcN, list = list }
    return list
end

local function kbOn(h)
    local v = h:get()
    if type(v) == "boolean" then return v end
    if type(v) == "string" and v ~= "" then return input.is_key_down(v) end
    return false
end

local function eyePos()
    local ok, v = pcall(function() return client.eye_position() end)
    if ok and v then return v end
    local me = lp()
    if me then
        local ok2, h = pcall(entity.get_player_hitbox_position, me, "head")
        if ok2 then return h end
    end
    return nil
end

local function dmgInfo(from, p, hitbox)
    local ok, d, wb, walls = pcall(rage.get_damage, from, p, hitbox)
    if ok and type(d) == "number" then return d, wb == true, walls or 0 end
    return 0, false, 0
end

local function dmgTo(from, p, hitbox)
    local d = dmgInfo(from, p, hitbox)
    return d
end

local function clear(from, to, who)
    local frac, ent = trace.line(from, to)
    if frac >= 0.99 then return true end
    if ent ~= nil and who ~= nil then
        if ent == who then return true end
        local s = entity.get_player_slot(who)
        if s ~= nil and ent == s then return true end
        local ok, ch = pcall(function() return who.Character end)
        if ok and ch ~= nil and ent == ch then return true end
    end
    return false
end

local function hum()
    local p = lp()
    local c = p and p.Character
    if not c then return nil end
    return c:FindFirstChildOfClass("Humanoid")
end

local function rootPart()
    local p = lp()
    local c = p and p.Character
    if not c then return nil end
    return c:FindFirstChild("HumanoidRootPart")
end

local function isScout()
    local w = weapon.get_active()
    return w ~= nil and (w.id == "Scout" or w.name == "SSG 08")
end

local function predictEye(eye, ticks)
    if not eye or ticks <= 0 then return nil end
    local me = lp()
    if not me then return nil end
    local ok, fut = pcall(movement.predict_position, me, ticks)
    if not ok or not fut then return nil end
    local now = entity.get_player_position(me)
    if not now then return nil end
    return eye + (fut - now)
end

local S = { stopped = false, walk = 16, lagOff = false, aaWas = false, resWas = false,
            hbWas = false, fhWas = false, wasDead = true, hp = 100, holdTo = -100 }
local A = { inv = false, lastFlip = 0, phase = 0, nextHold = 0, mod = nil, reactUntil = 0,
            shiftLast = -100, nmPresent = false, def = false, ovr = false, manual = nil,
            owner = "AA", jdir = false, jnext = 0, spin = 0, five = 0, wasShift = false, flipInv = false }
local T = { on = false, who = nil, last = -100 }
local IQ = { target = nil, last = -100, dtLast = -100 }
local ADT = { last = -100 }
local NM = { last = -1000 }
local UW = { holdTo = -100, scan = -100, last = -100, active = false, live = false, target = nil }
local FG = { list = {}, evading = false, last = -100, words = {}, wordsKey = nil, dirty = false, scanning = false, started = false }
local GH = { on = false, phase = 0 }
local FS = { yaw = nil, tick = -100 }
local LB = { target = 0, side = false, phase = false }
local DTA = { state = 0, was = false, since = 0, last = 0, side = false }
local PN = { active = false, tick = -100, cache = false }
local PK = { origin = nil, was = false, ret = false }
local FB = { baim = false, safe = false }
local HSND = { key = "" }
local PRIO = { tick = -100 }
local R = {}
local RG = { md = nil, hc = nil }
local H = { img = nil, t = -100 }
local C = { key = "" }
local HT = {}
local I = {}

local ERR = { seen = {}, count = 0 }
local PF = { t = {} }
local GR = {}
local NAMEDB = {}

K.mute = {}

local function safe(name, fn, ...)
    local mu = K.mute[name]
    local timing = K.perfOn
    local t0 = (timing or mu) and globals.realtime() or 0
    if mu and t0 < mu.untilT then return nil end
    local ok, res = pcall(fn, ...)
    if timing then
        local dt = (globals.realtime() - t0) * 1000
        PF.t[name] = (PF.t[name] or dt) * 0.9 + dt * 0.1
    end
    if ok then
        if mu and mu.n > 0 and t0 - mu.last > 5 then mu.n = 0 end
        return res
    end
    t0 = globals.realtime()
    ERR.count = ERR.count + 1
    if not ERR.seen[name] then
        ERR.seen[name] = true
        pcall(client.log, "[gpt.win] module error [" .. name .. "]: " .. tostring(res))
    end
    if not mu then
        mu = { n = 0, last = t0, untilT = 0 }
        K.mute[name] = mu
    end
    if t0 - mu.last > 5 then mu.n = 0 end
    mu.n = mu.n + 1
    mu.last = t0
    if mu.n >= 30 then
        mu.untilT = t0 + 3
        mu.n = 0
    end
    return nil
end

do
    local okL, d = pcall(database.read, "gptwin_learn")
    if okL and type(d) == "table" then
        if type(d.gr) == "table" then GR = d.gr end
        if type(d.names) == "table" then NAMEDB = d.names end
    end
end

local function stateOf(slot)
    local st = R[slot]
    if not st then
        st = { miss = 0, stage = 1, mem = {}, memN = {}, lastOff = 0, lastState = "Stand",
               smart = false, smartTick = -100, nm = false, hist = {}, sampTick = -100,
               jit = 0, free = 0, freeTick = -100, bad = {}, fired = {}, firedN = 0,
               stat = {}, rstat = {}, par = {}, lastHit = nil, lastMiss = nil, conf = 100, reason = "-",
               sgn = {}, class = "unknown", period = nil, mag = 58, named = false, name = nil }
        R[slot] = st
    end
    return st
end

local function zeroVel()
    local r = rootPart()
    if r then
        local v = r.AssemblyLinearVelocity
        if math.abs(v.X) > 0.05 or math.abs(v.Z) > 0.05 then
            r.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
        end
    end
end

local function stopOn()
    local h = hum()
    if h and not S.stopped then
        local w = h.WalkSpeed
        if w and w > 0 then S.walk = w end
        h.WalkSpeed = 0
        S.stopped = true
    end
    if S.stopped then zeroVel() end
end

local function stopOff()
    if S.stopped then
        local h = hum()
        if h then h.WalkSpeed = S.walk end
        S.stopped = false
    end
end

local wmBg = Drawing.new("Square")
wmBg.Size = Vector2.new(150, 18)
wmBg.Position = Vector2.new(12, 100)
wmBg.Color = Color3.fromRGB(255, 105, 180)
wmBg.Filled = true
wmBg.Rounding = 4
wmBg.Transparency = 0.6
wmBg.Visible = true

local wmText = Drawing.new("Text")
wmText.Text = "femboy gpt win 🖤"
wmText.Size = 11
wmText.Position = Vector2.new(20, 102)
wmText.Color = Color3.fromRGB(255, 255, 255)
wmText.Outline = true
wmText.OutlineColor = Color3.fromRGB(0, 0, 0)
wmText.Visible = true

local indBg = Drawing.new("Square")
indBg.Size = Vector2.new(130, 46)
indBg.Position = Vector2.new(12, 125)
indBg.Color = Color3.fromRGB(20, 20, 25)
indBg.Filled = true
indBg.Rounding = 6
indBg.Transparency = 0.6
indBg.Visible = false

local indText = Drawing.new("Text")
indText.Size = 13
indText.Position = Vector2.new(20, 132)
indText.Color = Color3.fromRGB(255, 255, 255)
indText.Outline = true
indText.OutlineColor = Color3.fromRGB(0, 0, 0)
indText.Visible = false

if SHOW_INTRO then
    I.bg = Drawing.new("Square")
    I.bg.Size = Vector2.new(sw, sh)
    I.bg.Position = Vector2.new(0, 0)
    I.bg.Color = Color3.fromRGB(0, 0, 0)
    I.bg.Transparency = 0.5
    I.bg.Filled = true
    I.bg.Visible = true

    I.text = Drawing.new("Text")
    I.text.Text = ""
    I.text.Size = 40
    I.text.Center = true
    I.text.Outline = true
    I.text.OutlineColor = Color3.fromRGB(0, 0, 0)
    I.text.Color = Color3.fromRGB(255, 105, 180)
    I.text.Transparency = 1
    I.text.Visible = true
    I.text.Position = Vector2.new(sw / 2, sh / 2 - 50)

    task.spawn(function()
        local text = "FEMBOY GPT WIN"
        for i = 1, #text do
            if not I.text then return end
            I.text.Text = string.sub(text, 1, i)
            task.wait(0.06)
        end
        task.wait(0.8)
        for i = 1, 20 do
            if not I.text then return end
            I.text.Transparency = 1 - (i / 20)
            I.bg.Transparency = 0.5 * (1 - (i / 20))
            task.wait(0.03)
        end
        if I.text then I.text:Remove(); I.text = nil end
        if I.bg then I.bg:Remove(); I.bg = nil end
    end)
end

local UI = {}
local applyPreset = nil
local saveCfg = nil
local loadCfg = nil
local resetAll = nil

K.cm = { tabs = {}, open = false }

K.cmTab = function(name, icon)
    local tab = menu.new_tab(name, icon)
    local rec = { name = (string.gsub(name, "^gpt%.win%s*", "")), secs = {} }
    K.cm.tabs[#K.cm.tabs + 1] = rec
    local proxy = {}
    setmetatable(proxy, {
        __index = function(_, k)
            local f = tab[k]
            if type(f) == "function" then
                return function(_, ...) return f(tab, ...) end
            end
            return f
        end,
    })
    proxy.new_section = function(_, title, ...)
        local sec = tab:new_section(title, ...)
        local side = ...
        local srec = { title = title, side = side == "Right" and "Right" or "Left", items = {} }
        rec.secs[#rec.secs + 1] = srec
        local sp = {}
        setmetatable(sp, {
            __index = function(_, k)
                local f = sec[k]
                if type(f) == "function" then
                    return function(_, ...) return f(sec, ...) end
                end
                return f
            end,
        })
        local function push(it)
            srec.items[#srec.items + 1] = it
        end
        sp.new_toggle = function(_, nm, ...)
            local h = sec:new_toggle(nm, ...)
            push({ kind = "toggle", name = nm, h = h })
            return h
        end
        sp.new_slider = function(_, nm, mn, mx, ...)
            local h = sec:new_slider(nm, mn, mx, ...)
            local _, dec, suf = ...
            push({ kind = "slider", name = nm, h = h, min = mn, max = mx, dec = dec or 0, suf = suf or "" })
            return h
        end
        sp.new_combobox = function(_, nm, opts, ...)
            local h = sec:new_combobox(nm, opts, ...)
            push({ kind = "combo", name = nm, h = h, opts = opts })
            return h
        end
        sp.new_keybind = function(_, nm, ...)
            local h = sec:new_keybind(nm, ...)
            push({ kind = "key", name = nm, h = h })
            return h
        end
        sp.new_textbox = function(_, nm, ...)
            local h = sec:new_textbox(nm, ...)
            push({ kind = "text", name = nm, h = h })
            return h
        end
        sp.new_button = function(_, nm, cb)
            local h = sec:new_button(nm, cb)
            push({ kind = "button", name = nm, h = h, cb = cb })
            return h
        end
        sp.new_label = function(_, txt)
            local h = sec:new_label(txt)
            push({ kind = "label", name = txt, h = h })
            return h
        end
        return sp
    end
    return proxy
end

local tR = K.cmTab("gpt.win Rage", ICON)
local tA = K.cmTab("gpt.win AA", ICON)
local tS = K.cmTab("gpt.win Resolver", ICON)
local tE = K.cmTab("gpt.win Exploits", ICON)

local sIq = tR:new_section("Instant Stop", "Left")
UI.iqOn = sIq:new_toggle("Instant Stop on Lethal", true)
UI.iqDt = sIq:new_toggle("Counter DT on Lethal", true)
UI.autoStop = sIq:new_toggle("Auto Peek Stop on Visible Target", true)
UI.stopHold = sIq:new_slider("Sticky Stop Hold", 0, 32, 6, 0, "t")
UI.earlyStop = sIq:new_slider("Early Stop Predict", 0, 8, 3, 0, "t")
sIq:new_button("Restore Move", function() stopOff() end)

local sFh = tR:new_section("Force Hit", "Left")
UI.fhOn = sFh:new_toggle("Enable Force Hit", false)
UI.fhKey = sFh:new_keybind("Force Hit Key", "Hold", "F")
UI.fhAngle = sFh:new_slider("Yaw Force", -180, 180, 180, 0, "°")

local sDt = tR:new_section("Auto DoubleTap", "Right")
UI.autoDt = sDt:new_toggle("Auto DoubleTap", false)
UI.autoDtKey = sDt:new_keybind("AutoDT Key", "Always", "T")
UI.autoDtGap = sDt:new_slider("Min Gap", 2, 32, 2, 0, "t")

local sJs = tR:new_section("Jump Scout", "Right")
UI.jsOn = sJs:new_toggle("Jump Scout (air hitchance)", true)
UI.jsHC = sJs:new_slider("Air Hitchance", 1, 100, 45, 0, "%")

local sEx = tR:new_section("Extra", "Right")
UI.tagOn = sEx:new_toggle("Enable Clantag", true)
UI.tagText = sEx:new_textbox("Clantag text", "gptwin", "gptwin")
UI.tagAnim = sEx:new_combobox("Clantag animation", { "Static", "Marquee", "Typewriter" }, "Static")

local sCf = tR:new_section("Config", "Right")
UI.cfgSlot = sCf:new_combobox("Config Slot", { "1", "2", "3", "4", "5" }, "1")
UI.autoCfg = sCf:new_toggle("Auto Save/Load Config Slot", false)
UI.autoSave = sCf:new_toggle("Periodic Auto-Save", false)
UI.autoSaveInt = sCf:new_slider("Auto-Save Interval", 30, 600, 120, 0, "s")
sCf:new_button("Save Config", function() if saveCfg then saveCfg() end end)
sCf:new_button("Load Config", function() if loadCfg then loadCfg() end end)
sCf:new_button("Reset All", function() if resetAll then resetAll() end end)

local sCm = tR:new_section("Custom Menu", "Right")
UI.cmKey = sCm:new_combobox("Custom Menu Key", { "RightShift", "Insert", "RightControl", "End", "Delete", "Home" }, "RightShift")
UI.cmAccent = sCm:new_combobox("Custom Menu Accent", { "Pink", "Crimson", "Violet", "Cyan", "Mint" }, "Pink")
UI.cmMode = sCm:new_combobox("Custom Menu Layout", { "Auto", "Mobile", "Desktop" }, "Auto")
UI.cmScale = sCm:new_combobox("Custom Menu Scale", { "Auto", "100%", "85%", "70%", "60%" }, "Auto")
UI.cmBtn = sCm:new_toggle("Show Open Button (touch)", true)
UI.liteMode = sCm:new_toggle("Lite Mode (visuals at half rate)", true)
sCm:new_button("Open Custom Menu", function() if K.cm.setOpen then K.cm.setOpen(true) end end)

local sAc = tA:new_section("God Mode AA", "Left")
UI.aaOn = sAc:new_toggle("Enable Lua AA", true)
UI.preset = sAc:new_combobox("Preset", { "Default", "Aggressive", "Defensive", "Low delta", "Unpredictable", "Freestanding" }, "Default", function(v)
    if applyPreset then applyPreset(v) end
end)
UI.yawBase = sAc:new_combobox("Yaw Base", { "Menu", "Backward", "Sideways", "Forward", "Custom" }, "Menu")
UI.yawCustom = sAc:new_slider("Custom Yaw", -180, 180, 180, 0, "°")
UI.pitch = sAc:new_combobox("Pitch", { "Menu", "Down", "Up", "Zero", "Random", "Fake Up", "Fake Zero" }, "Fake Zero")
UI.desync = sAc:new_slider("Desync Limit", 30, 86, 86, 0, "°")
UI.sideMode = sAc:new_combobox("Side Mode", { "Static", "Jitter", "Random", "Drift", "LBY", "Phase", "Per Shift" }, "Random")
UI.invertKey = sAc:new_keybind("Invert Key (Static)", "Toggle", "V")
UI.jitterTicks = sAc:new_slider("Side Flip Interval", 1, 16, 2, 0, "t")
UI.driftAmp = sAc:new_slider("Smooth Drift Amplitude", 0, 45, 15, 0, "°")
UI.yawMod = sAc:new_combobox("Yaw Modifier", { "None", "Spin", "3-Way", "5-Way", "Sway", "Light Speed" }, "None")
UI.ext = sAc:new_slider("Extended Angles (0 = menu)", -100, 100, 0, 0, "%")
UI.fakePitchAngle = sAc:new_slider("Fake Pitch Angle (0 = menu)", -20, 20, 0, 0, "°")

local sJt = tA:new_section("Jitter", "Left")
UI.jitMode = sJt:new_combobox("Jitter Mode", { "Off", "Tick Jitter", "Irregular", "Desync-Synced", "Spin", "Random", "5-Way" }, "Off")
UI.jitAmt = sJt:new_slider("Jitter Amount", 0, 180, 60, 0, "°")
UI.jitSpin = sJt:new_slider("Spin Speed", 1, 720, 200, 0, "°/s")
UI.lbyMin = sJt:new_slider("LBY Interval Min", 30, 400, 60, 0, "ms")
UI.lbyMax = sJt:new_slider("LBY Interval Max", 30, 500, 250, 0, "ms")

local sDs = tA:new_section("Desync Engine", "Left")
UI.dsOn = sDs:new_toggle("Desync Engine", true)
UI.dsMode = sDs:new_combobox("Desync Mode", { "Chaos Mix", "Pendulum", "Fibonacci", "Breathing", "Anti-Brute", "LBY Break", "Asymmetric" }, "Chaos Mix")
UI.dsMin = sDs:new_slider("Min Limit", 10, 86, 24, 0, "°")
UI.dsMax = sDs:new_slider("Max Limit", 10, 86, 86, 0, "°")
UI.dsSpeed = sDs:new_slider("Wave Speed", 1, 20, 6, 0, "")
UI.dsMixTime = sDs:new_slider("Chaos Mix Switch", 1, 10, 3, 0, "s")
UI.dsUnchoke = sDs:new_toggle("Unchoke On Flip", true)
UI.dsRoll = sDs:new_toggle("Synced Extended Roll", true)
UI.dsRollAmt = sDs:new_slider("Roll Amount", 0, 100, 55, 0, "%")
UI.dsProf = sDs:new_toggle("Movement Profiles", true)
UI.dsMoveMax = sDs:new_slider("Max Limit Moving", 10, 86, 72, 0, "°")
UI.dsAirMax = sDs:new_slider("Max Limit In Air", 10, 86, 58, 0, "°")
UI.dsDuckMax = sDs:new_slider("Max Limit Ducking", 10, 86, 80, 0, "°")
UI.dsMoveSpeed = sDs:new_slider("Wave Speed Moving", 1, 20, 9, 0, "")

local sFl = tA:new_section("Fake Lag", "Left")
UI.lag = sFl:new_toggle("Fake Lag", true)
UI.lagLimit = sFl:new_slider("Choke Limit", 0, 14, 14, 0, "t")
UI.lagVar = sFl:new_slider("Variability", 0, 100, 0, 0, "%")
UI.adaptLag = sFl:new_toggle("Adaptive Choke (by movement state)", true)
UI.lagStand = sFl:new_slider("Choke Standing", 0, 14, 8, 0, "t")
UI.lagMove = sFl:new_slider("Choke Moving", 0, 14, 14, 0, "t")
UI.lagAir = sFl:new_slider("Choke In Air", 0, 14, 14, 0, "t")
UI.idleLag = sFl:new_toggle("Disable Lag With No Enemies", true)

local sFs = tA:new_section("Freestanding", "Left")
UI.fsOn = sFs:new_toggle("Enable Freestanding", false)
UI.fsKey = sFs:new_keybind("Freestanding Key", "Hold", "B")
UI.fsRadius = sFs:new_slider("Threat Radius", 100, 2000, 800, 0, " st")
UI.fsSteps = sFs:new_slider("Yaw Steps", 5, 45, 20, 0, "°")
UI.fsNear = sFs:new_toggle("Prefer Near Cover", true)

local sMn = tA:new_section("Manual AA", "Left")
UI.manOn = sMn:new_toggle("Manual AA", false)
UI.manL = sMn:new_keybind("Manual Left", "Hold", "X")
UI.manR = sMn:new_keybind("Manual Right", "Hold", "C")
UI.manB = sMn:new_keybind("Manual Back", "Hold", "N")

local sDf = tA:new_section("Defensive / Anti-Miss", "Right")
UI.defensive = sDf:new_toggle("Defensive AA (on threat)", true)
UI.defPeriod = sDf:new_slider("Flick Every", 2, 14, 6, 0, "t")
UI.defShift = sDf:new_toggle("Defensive Tickbase Shift", false)
UI.reactive = sDf:new_toggle("Reactive on Damage", true)
UI.reactHold = sDf:new_slider("Reactive Hold", 8, 128, 32, 0, "t")
UI.threatRange = sDf:new_slider("Threat Range", 50, 1000, 300, 0, " st")
UI.antiMiss = sDf:new_toggle("Anti-Miss", true)
UI.antiMissKey = sDf:new_keybind("Anti-Miss Key", "Always", "H")
UI.amSwing = sDf:new_slider("Anti-Miss Yaw Swing", 0, 180, 45, 0, "°")
UI.amUnchoke = sDf:new_slider("Anti-Miss Unchoke Every", 1, 14, 3, 0, "t")
UI.survOn = sDf:new_toggle("Survival Mode (low HP)", true)
UI.survHp = sDf:new_slider("Survival HP", 5, 100, 35, 0, "")
UI.survVar = sDf:new_slider("Survival Lag Variability", 0, 100, 60, 0, "%")
UI.survFlick = sDf:new_slider("Survival Flick Every", 2, 12, 4, 0, "t")

local sPn = tA:new_section("Panic Mode", "Right")
UI.panicOn = sPn:new_toggle("Panic Mode", true)
UI.panicAim = sPn:new_toggle("Aim Check (enemy looks at you)", true)
UI.panicCone = sPn:new_slider("Panic Cone", 5, 90, 30, 0, "°")
UI.panicExt = sPn:new_slider("Panic Body Lean", 0, 100, 60, 0, "%")
UI.panicUnchoke = sPn:new_toggle("Panic Unchoke", true)

local sDd = tA:new_section("DT Defense", "Right")
UI.dtdOn = sDd:new_toggle("Defensive DT", false)
UI.dtdKey = sDd:new_keybind("Defensive DT Key", "Always", "J")
UI.dtdPattern = sDd:new_combobox("DT Pattern", { "Alternate", "Random", "Left Only", "Right Only" }, "Alternate")
UI.dtdPitch = sDd:new_slider("DT Pitch Flick", 0, 89, 89, 0, "°")
UI.dtdYaw = sDd:new_slider("DT Yaw Flick", 0, 180, 120, 0, "°")
UI.dtdInt = sDd:new_slider("DT Flick Interval", 0, 200, 30, 0, "ms")
UI.dtdUnchoke = sDd:new_toggle("DT Unchoke On Shift End", true)

local sCh = tA:new_section("Chaos AA", "Right")
UI.chaos = sCh:new_toggle("Chaos AA", false)
UI.chaosChoke = sCh:new_slider("Chaos Choke", 1, 14, 14, 0, "t")
UI.chaosJitter = sCh:new_slider("Chaos Yaw Jitter", 0, 180, 60, 0, "°")
UI.pixelShift = sCh:new_toggle("Pixel Shift (moves your character)", false)
UI.pixelMag = sCh:new_slider("Pixel Shift Size", 0.02, 0.5, 0.1, 2, "")

local sRs = tS:new_section("Resolver v4", "Left")
UI.resOn = sRs:new_toggle("Enable Resolver", true)
UI.resMode = sRs:new_combobox("Mode", { "Stock", "Animstate", "Brute", "Custom gpt win", "Anti-Nightmare" }, "Custom gpt win")
UI.baimAfter = sRs:new_slider("Body After Misses", 1, 5, 2, 0, " misses")
UI.smartBaim = sRs:new_toggle("Smart BAim (lethal on body)", true)
UI.stateMem = sRs:new_toggle("State Memory", true)
UI.lbyPrio = sRs:new_toggle("LBY Priority (standing)", true)
UI.safePeek = sRs:new_toggle("Safe Peek (freestanding side hint)", true)
UI.jitDetect = sRs:new_toggle("Jitter Detection", true)
UI.jitLimit = sRs:new_slider("Jitter Threshold", 20, 120, 55, 0, "°")
UI.banTime = sRs:new_slider("Missed Angle Penalty Time", 1, 10, 4, 0, "s")
UI.forcePitch = sRs:new_toggle("Force Enemy Pitch Down", false)
UI.noOcc = sRs:new_toggle("No-Occlusion (release baim behind walls)", true)
UI.scanHB = sRs:new_toggle("Scan Head/Chest/Pelvis", false)
UI.autoPitch = sRs:new_toggle("Auto Pitch Cycle (after 2 misses)", true)

local sLr = tS:new_section("Learning", "Left")
UI.learn = sLr:new_toggle("Learn From Hits/Misses", true)
UI.learnRate = sLr:new_slider("Learn Rate", 1, 100, 35, 0, "%")
UI.minConf = sLr:new_slider("Min Confidence", 0, 100, 40, 0, "%")
UI.lbyW = sLr:new_slider("LBY Prior Weight", 0, 100, 60, 0, "%")
UI.visW = sLr:new_slider("Visual Weight", 0, 100, 40, 0, "%")
UI.aggr = sLr:new_toggle("Aggressive Sweep", false)
UI.resHud = sLr:new_toggle("Resolver HUD (over enemies)", true)
UI.dbgOn = sLr:new_toggle("Resolver Debug Candidates", false)
sLr:new_button("Reset Learning", function()
    for k in pairs(R) do R[k] = nil end
    print("[gpt.win] resolver learning reset")
end)

local sNm = tS:new_section("Anti-Nightmare", "Right")
UI.nmKey = sNm:new_textbox("Keyword in clantag/name", "nightmare", "nightmare")
UI.nmRes = sNm:new_toggle("Nightmare Resolver Profile", true)
UI.nmAA = sNm:new_toggle("Defensive AA vs Nightmare", true)

local sV5 = tS:new_section("Resolver v5", "Right")
UI.v5On = sV5:new_toggle("Resolver v5 Engine", true)
UI.v5Markov = sV5:new_toggle("Pattern Predictor (Markov)", true)
UI.v5Lby = sV5:new_toggle("LBY Timer Tracker", true)
UI.v5Vel = sV5:new_toggle("Strafe Acceleration Solver", true)
UI.v5Spin = sV5:new_toggle("Spin / Flick Detector", true)
UI.v5Vote = sV5:new_toggle("Ensemble Voting", true)
UI.v5Lock = sV5:new_toggle("Hit Streak Lock", true)
UI.v5Ladder = sV5:new_toggle("Adaptive Miss Ladder", true)
UI.v5Step = sV5:new_slider("Fallback Sweep Step", 10, 45, 22, 0, "°")
UI.v5Decay = sV5:new_slider("Memory Decay", 5, 120, 40, 0, "s")
UI.v5Peek = sV5:new_toggle("Fresh Peek Safety", true)
UI.v5Pitch = sV5:new_toggle("Adaptive Pitch Solver", true)
UI.v5Hb = sV5:new_toggle("Hitbox Fallback After 3 Misses", true)
UI.v5Lod = sV5:new_toggle("Distance LOD (performance)", true)
UI.v5LodDist = sV5:new_slider("LOD Distance", 100, 600, 260, 0, " st")
UI.v5PeekTicks = sV5:new_slider("Fresh Peek Window", 2, 24, 8, 0, "t")

do
    local sRp = tS:new_section("Resolver Tuning", "Left")
    UI.resPreset = sRp:new_combobox("Resolver Preset", { "Balanced", "Aggressive", "Safe", "Jitter Hunter", "Brute Focus" }, "Balanced", function(v)
        if K.applyResPreset then K.applyResPreset(v) end
    end)
    UI.tunerOn = sRp:new_toggle("Auto Tuner (adapts to accuracy)", true)
    UI.tunerWindow = sRp:new_slider("Tuner Window", 6, 30, 12, 0, " shots")
    UI.tunerLow = sRp:new_slider("Raise Effort Below", 10, 60, 35, 0, "%")
    UI.tunerHigh = sRp:new_slider("Relax Effort Above", 40, 95, 70, 0, "%")
    sRp:new_button("Dump Resolver State", function()
        if K.dump then K.dump() end
    end)
end

local sUw = tE:new_section("Ultra Wallbang", "Left")
UI.uwOn = sUw:new_toggle("Ultra Wallbang", true)
UI.uwKey = sUw:new_keybind("Ultra Wallbang Key", "Always", "G")
UI.uwMin = sUw:new_slider("Wallbang Min Damage", 1, 100, 1, 0, "")
UI.uwHC = sUw:new_slider("Wallbang Hitchance", 1, 100, 20, 0, "%")
UI.uwHold = sUw:new_slider("Freeze Hold", 1, 48, 14, 0, "t")
UI.uwShift = sUw:new_toggle("Force DT Shift on Wallbang", true)
UI.uwPredict = sUw:new_slider("Peek Predict Ticks", 0, 16, 6, 0, "t")
UI.uwArm = sUw:new_slider("Arm Stop Ticks", 0, 8, 4, 0, "t")

local sFg = tE:new_section("Anti-Fire (Molotov)", "Left")
UI.fgOn = sFg:new_toggle("Anti-Fire", true)
UI.fgWords = sFg:new_textbox("Hazard keywords", "molotov,inferno,flames,incendiary", "molotov,inferno,flames,incendiary")
UI.fgRadius = sFg:new_slider("Danger Radius", 4, 40, 14, 0, " st")
UI.fgMode = sFg:new_combobox("Evade Mode", { "Push Out", "Teleport Out" }, "Push Out")
UI.fgSpeed = sFg:new_slider("Push Speed", 16, 80, 40, 0, "")

local sGh = tE:new_section("Ghost Mode", "Right")
UI.ghOn = sGh:new_toggle("Ghost Mode", false)
UI.ghKey = sGh:new_keybind("Ghost Key", "Hold", "Z")
UI.ghChoke = sGh:new_slider("Ghost Choke", 2, 14, 14, 0, "t")
UI.ghFlush = sGh:new_slider("Ghost Flush Every", 2, 28, 12, 0, "t")
UI.ghSway = sGh:new_slider("Ghost Sway", 0, 0.4, 0.06, 2, "")

local sEt = tE:new_section("Exploits", "Right")
UI.chokeTp = sEt:new_toggle("Choke Teleport", false)
UI.chokeTpTicks = sEt:new_slider("Teleport Every", 4, 28, 14, 0, "t")

local sPh = tE:new_section("Phobia Exploits", "Left")
UI.phTrap = sPh:new_toggle("Standing Step Trap", false)
UI.phLatch = sPh:new_toggle("Desync Latch Freeze", false)
UI.phPose = sPh:new_toggle("Manual Desync Pose", false)
UI.phPoseL = sPh:new_slider("Pose Left", 0, 86, 86, 0, "deg")
UI.phPoseR = sPh:new_slider("Pose Right", 0, 86, 86, 0, "deg")
UI.phPitch = sPh:new_toggle("Pitch Lock", false)
UI.phPitchDir = sPh:new_combobox("Pitch Lock Side", {"Down", "Up", "Zero"}, "Down")
UI.phLand = sPh:new_toggle("Landing Fake", false)
UI.phAir = sPh:new_toggle("Air Lag TP", false)
UI.phFlick = sPh:new_toggle("Fake Flick", false)
UI.phFlickMode = sPh:new_combobox("Fake Flick Mode", {"Fast", "Slow"}, "Fast")
UI.phApex = sPh:new_toggle("Apex Shift (Air)", false)
UI.phBrk = sPh:new_toggle("Defensive Breaker", false)
UI.phDorm = sPh:new_toggle("Dormant Aimbot", false)
UI.phDormHold = sPh:new_slider("Dormant Hold", 1, 10, 4, 0, "s")
UI.phDormMark = sPh:new_toggle("Dormant Marker", true)

local sHv = tE:new_section("Visuals", "Right")
UI.hitOn = sHv:new_toggle("Enable Hit Images", false)
UI.hitDur = sHv:new_slider("Duration", 0.1, 1.0, 0.4, 1, "s")
UI.indOn = sHv:new_toggle("Indicators", true)
UI.wmOn = sHv:new_toggle("Watermark", true)
UI.kbOn = sHv:new_toggle("Keybind List", true)
UI.perfOn = sHv:new_toggle("Performance HUD", false)
UI.statOn = sHv:new_toggle("Statistics Panel", true)
UI.roundNote = sHv:new_toggle("Round Summary Notification", true)
UI.logHud = sHv:new_toggle("On-screen Shot Log", true)
UI.logMax = sHv:new_slider("Shot Log Lines", 2, 10, 6, 0, "")
UI.logTime = sHv:new_slider("Shot Log Time", 2, 15, 6, 0, "s")
sHv:new_button("Reset Statistics", function()
    K.stat.hits = 0
    K.stat.misses = 0
    K.stat.byMiss = {}
    K.stat.log = {}
    print("[gpt.win] statistics reset")
end)

local sOv = tR:new_section("Overrides", "Left")
UI.fbOn = sOv:new_toggle("Force Body Aim Key", true)
UI.fbKey = sOv:new_keybind("Force Body Aim", "Hold", "Y")
UI.fsafeOn = sOv:new_toggle("Force Safe Point Key", true)
UI.fsafeKey = sOv:new_keybind("Force Safe Point", "Hold", "U")
UI.mdOn = sOv:new_toggle("Min Damage Override", false)
UI.mdKey = sOv:new_keybind("Min Damage Key", "Hold", "M")
UI.mdVal = sOv:new_slider("Override Damage", 1, 100, 10, 0, "")
UI.killOn = sOv:new_toggle("Panic Off Key (release all overrides)", true)
UI.killKey = sOv:new_keybind("Panic Off", "Hold", "O")
UI.prioOn = sOv:new_toggle("Priority: Lowest HP Target", false)

do
    local sSr = tR:new_section("Smart Rage", "Left")
    UI.amdOn = sSr:new_toggle("Adaptive Min Damage (HP aware)", false)
    UI.amdMax = sSr:new_slider("Adaptive Max Damage", 1, 100, 80, 0, "")
    UI.dhcOn = sSr:new_toggle("Distance Hitchance", false)
    UI.dhcNear = sSr:new_slider("Close Range Hitchance", 1, 100, 35, 0, "%")
    UI.dhcFar = sSr:new_slider("Far Range Hitchance", 1, 100, 70, 0, "%")
    UI.dhcRange = sSr:new_slider("Far Range Distance", 30, 400, 120, 0, " st")
    UI.wpOn = sSr:new_toggle("Weapon Profiles", false)
    UI.wpSniperMd = sSr:new_slider("Sniper Min Damage", 1, 100, 60, 0, "")
    UI.wpSniperHc = sSr:new_slider("Sniper Hitchance", 1, 100, 65, 0, "%")
    UI.wpPistolMd = sSr:new_slider("Pistol Min Damage", 1, 100, 30, 0, "")
    UI.wpPistolHc = sSr:new_slider("Pistol Hitchance", 1, 100, 55, 0, "%")
end

local sSt = tE:new_section("Shot Tricks", "Left")
UI.hsOn = sSt:new_toggle("Hide Shots", false)
UI.hsTicks = sSt:new_slider("Hide Shots Ticks", 2, 14, 8, 0, "t")
UI.shotFlip = sSt:new_toggle("Flip Desync After Shot", true)
UI.peekOn = sSt:new_toggle("Auto Peek Return", false)
UI.peekKey = sSt:new_keybind("Auto Peek Key", "Hold", "K")
UI.peekSpeed = sSt:new_slider("Return Speed", 0.1, 1, 0.5, 2, "")
UI.peekUnchoke = sSt:new_toggle("Unchoke On Visible Target", false)

local sLc = tE:new_section("LC / Teleport", "Right")
UI.lcOn = sLc:new_toggle("Break LC While Moving", false)
UI.lcSpeed = sLc:new_slider("Min Speed", 5, 40, 14, 0, "")
UI.lcTicks = sLc:new_slider("Teleport Every", 2, 24, 8, 0, "t")
UI.ptOn = sLc:new_toggle("Panic Teleport (low HP)", false)
UI.ptHp = sLc:new_slider("Panic HP", 5, 100, 40, 0, "")
UI.ptTicks = sLc:new_slider("Panic Teleport Every", 2, 24, 6, 0, "t")

local sMs = tE:new_section("Misc", "Right")
UI.hsndOn = sMs:new_toggle("Custom Hitsound", false)
UI.hsnd = sMs:new_combobox("Hitsound", { "skeet", "neverlose", "bell", "bubble", "pop", "ding", "sparkle", "laser", "bip", "punch", "crack", "bite", "bonk", "arcade", "metallic", "zap", "click", "coin", "glass", "retro", "hit", "fatality" }, "skeet")
UI.logOn = sMs:new_toggle("Shot Logs", true)

do
    local sR6 = tS:new_section("Resolver v6", "Right")
    UI.r6On = sR6:new_toggle("Resolver v6 Engine", true)
    UI.r6Med = sR6:new_toggle("Median Desync Filter", true)
    UI.r6Bias = sR6:new_toggle("Anim Bias Calibration", true)
    UI.r6Flip = sR6:new_toggle("Shot-Flip Predictor (DT)", true)
    UI.r6State = sR6:new_toggle("Per-State Family Stats", true)
    UI.r6Duck = sR6:new_toggle("Duck Delta Correction", true)
    UI.r6Choke = sR6:new_toggle("Enemy Choke Detector", true)
    UI.r6Hb = sR6:new_toggle("Hitbox Accuracy Adapter", true)
    UI.r6Calib = sR6:new_toggle("Confidence Calibration", true)
    UI.r6Weight = sR6:new_slider("v6 Candidate Weight", 20, 150, 100, 0, "%")
    UI.r6Win = sR6:new_slider("Median Window", 3, 9, 5, 0, " samples")
    UI.r6Hbmin = sR6:new_slider("Hitbox Adapter Min Shots", 3, 12, 5, 0, "")

    local sX = tE:new_section("Exploits+", "Left")
    UI.xBurst = sX:new_toggle("Peek Defensive Burst", false)
    UI.xBurstCd = sX:new_slider("Burst Cooldown", 1, 10, 3, 1, "s")
    UI.xPulse = sX:new_toggle("DT Pulse (idle shift)", false)
    UI.xPulseInt = sX:new_slider("Pulse Interval", 2, 20, 6, 0, "s")
    UI.xAir = sX:new_toggle("Air Stop (scout)", false)
    UI.xStrafe = sX:new_toggle("Micro-Strafe Jitter", false)
    UI.xStrafeAmp = sX:new_slider("Strafe Jitter Angle", 5, 60, 25, 0, "°")
    UI.xStrafeInt = sX:new_slider("Strafe Jitter Interval", 2, 24, 6, 0, "t")
    UI.xJiggle = sX:new_toggle("Jiggle Peek Bait (on threat)", false)
    UI.xJiggleInt = sX:new_slider("Jiggle Interval", 3, 24, 8, 0, "t")
    UI.xJiggleSpeed = sX:new_slider("Jiggle Speed", 4, 30, 12, 0, "")
    UI.xRetreat = sX:new_toggle("Auto Retreat (low HP)", false)
    UI.xRetreatHp = sX:new_slider("Retreat HP", 5, 60, 30, 0, "")
    UI.xRetreatSpeed = sX:new_slider("Retreat Speed", 16, 60, 30, 0, "")
    UI.xSpread = sX:new_toggle("Spread Guard (stop after spread misses)", true)
    UI.xSpreadHold = sX:new_slider("Spread Guard Hold", 4, 48, 20, 0, "t")

    local sX2 = tE:new_section("AA Exploits", "Right")
    UI.xRecharge = sX2:new_toggle("DT Recharge Manager", false)
    UI.xRechargeLag = sX2:new_slider("Choke While Recharging", 0, 14, 2, 0, "t")
    UI.xShotPitch = sX2:new_toggle("Pitch Flip After Shot", false)
    UI.xShotTicks = sX2:new_slider("Pitch Flip Ticks", 2, 16, 6, 0, "t")
    UI.xOverload = sX2:new_toggle("Desync Overload", false)
    UI.xOverEvery = sX2:new_slider("Overload Every", 2, 32, 8, 0, "t")
    UI.xShield = sX2:new_toggle("Jitter Shield on Threat", false)
    UI.xShieldAmp = sX2:new_slider("Shield Yaw Amount", 5, 90, 40, 0, "°")
    UI.xAutoFh = sX2:new_toggle("Auto Force Hit (low HP + misses)", false)
    UI.xAutoFhMiss = sX2:new_slider("Auto FH Misses", 2, 8, 3, 0, "")
    UI.xAutoFhHp = sX2:new_slider("Auto FH Max HP", 10, 100, 60, 0, "")
end

do
    local sR7 = tS:new_section("Resolver v7", "Left")
    UI.r7On = sR7:new_toggle("Resolver v7 Extras", true)
    UI.r7Cluster = sR7:new_toggle("Hit Cluster Lock", true)
    UI.r7ClusterSpan = sR7:new_slider("Cluster Max Spread", 4, 30, 14, 0, "°")
    UI.r7Mirror = sR7:new_toggle("Miss Mirror", true)
    UI.r7Stand = sR7:new_toggle("Standing Zero Bias", true)
    UI.r7Weight = sR7:new_slider("v7 Candidate Weight", 20, 150, 100, 0, "%")

    local sX3 = tE:new_section("Exploits++", "Right")
    UI.x2Lag = sX3:new_toggle("Lag Burst on Threat", false)
    UI.x2LagTicks = sX3:new_slider("Lag Burst Ticks", 4, 40, 14, 0, "t")
    UI.x2Stand = sX3:new_toggle("Standing Micro-Jitter", false)
    UI.x2StandAmp = sX3:new_slider("Micro-Jitter Amount", 2, 40, 12, 0, "°")
    UI.x2Pitch = sX3:new_toggle("Random Pitch on Threat", false)
    UI.x2Inv = sX3:new_toggle("Invert On Damage Taken", false)
    UI.x2InvHold = sX3:new_slider("Invert Hold", 2, 40, 12, 0, "t")
end

do
    local sR8 = tS:new_section("Resolver v8 (Dreamkall)", "Right")
    UI.r8On = sR8:new_toggle("Resolver v8 Engine", true)
    UI.r8Stock = sR8:new_toggle("Stock Resolver Side Hint", true)
    UI.r8Jit = sR8:new_toggle("Jitter Cycle Predictor", true)
    UI.r8Extrap = sR8:new_toggle("Yaw Rate Extrapolation", true)
    UI.r8Move = sR8:new_toggle("Torso / Last-Move Delta", true)
    UI.r8Lc = sR8:new_toggle("Break-LC Detector", true)
    UI.r8Def = sR8:new_toggle("Defensive Detector + Brute", true)
    UI.r8Offset = sR8:new_slider("Default Offset", 20, 86, 58, 0, "°")
    UI.r8Weight = sR8:new_slider("v8 Candidate Weight", 20, 150, 100, 0, "%")

    local sD = tE:new_section("Defensive Dodge", "Left")
    UI.dgOn = sD:new_toggle("Defensive Shift (DT Dodge)", false)
    UI.dgPeek = sD:new_toggle("Dodge On Enemy Peek", true)
    UI.dgHurt = sD:new_toggle("Dodge On Damage Taken", true)
    UI.dgLoop = sD:new_toggle("Auto-Cycle When Exposed", false)
    UI.dgKey = sD:new_keybind("Manual Dodge Pulse", "Hold", "V")
    UI.dgChoke = sD:new_slider("Post-Shift Choke Window", 80, 320, 200, 0, "ms")
    UI.dgCharge = sD:new_slider("Min DT Charge To Shift", 10, 14, 12, 0, "t")
    UI.dgRange = sD:new_slider("Exposure Range", 40, 300, 160, 0, "st")

    local sP = tE:new_section("AI Peek", "Right")
    UI.aiOn = sP:new_toggle("AI Peek", false)
    UI.aiKey = sP:new_keybind("AI Peek Bind", "Hold", "LeftAlt")
    UI.aiDist = sP:new_slider("Max Peek Distance", 3, 22, 10, 0, "st")
    UI.aiStep = sP:new_slider("Scan Step", 1, 4, 2, 0, "st")
    UI.aiMin = sP:new_slider("Min Damage", 1, 100, 15, 0, "")
    UI.aiHead = sP:new_toggle("Head Only", true)
    UI.aiSpeed = sP:new_slider("Move Speed", 0.2, 3, 1.2, 1, "st/t")
    UI.aiWait = sP:new_toggle("Wait For DT 2nd Shot", true)
    UI.aiBrake = sP:new_toggle("Counter-Strafe Brake", true)
    UI.aiRefine = sP:new_toggle("Binary Edge Refine", true)
    UI.aiTele = sP:new_toggle("DT Teleport On Retreat", true)
end

do
    local sR = tE:new_section("Rage v12", "Left")
    UI.v12Bm = sR:new_toggle("Body Aim Below HP", false)
    UI.v12BmHp = sR:new_slider("Body Aim HP Limit", 1, 100, 40, 0, " hp")
    UI.v12Prof = sR:new_toggle("Hitbox Damage Profile", false)
    UI.v12PHead = sR:new_slider("Head Min Damage", 1, 100, 60, 0, "")
    UI.v12PChest = sR:new_slider("Chest Min Damage", 1, 100, 35, 0, "")
    UI.v12PPelvis = sR:new_slider("Pelvis Min Damage", 1, 100, 35, 0, "")
    UI.v12PLimbs = sR:new_slider("Arms / Legs Min Damage", 1, 100, 20, 0, "")
    UI.v12Prune = sR:new_toggle("Smart Hitbox Pruning", false)
    UI.v12PruneMin = sR:new_slider("Prune Below Damage", 1, 100, 20, 0, "")
    UI.v12Tsel = sR:new_combobox("Target Selection", { "Menu", "Highest damage", "Near crosshair", "Best hitchance", "Cycle" }, "Menu")

    local sZ = tE:new_section("Zeus v12", "Left")
    UI.v12Zeus = sZ:new_toggle("Zeus Profile", false)
    UI.v12ZMd = sZ:new_slider("Zeus Min Damage", 1, 100, 1, 0, "")
    UI.v12ZHc = sZ:new_slider("Zeus Hitchance", 1, 100, 60, 0, "%")
    UI.v12ZRange = sZ:new_slider("Zeus Range", 4, 30, 12, 0, " st")

    local sV = tE:new_section("Visuals v12", "Right")
    UI.v12Hm = sV:new_toggle("2D Hitmarker", false)
    UI.v12Dn = sV:new_toggle("Floating Damage Numbers", false)
    UI.v12Sc = sV:new_toggle("Custom Scope Lines", false)
    UI.v12ScLen = sV:new_slider("Scope Line Length", 20, 400, 140, 0, "px")
    UI.v12ScGap = sV:new_slider("Scope Center Gap", 0, 60, 10, 0, "px")
end

do
    local sR9 = tS:new_section("Resolver v9", "Right")
    UI.r9On = sR9:new_toggle("Resolver v9 Layer", true)
    UI.r9Phase = sR9:new_toggle("Tick Phase Predictor", true)
    UI.r9Commit = sR9:new_toggle("Commit Mode (random AA)", true)
    UI.r9Fresh = sR9:new_toggle("Ignore Duplicate Frames", true)
    UI.r9Weight = sR9:new_slider("v9 Weight", 20, 150, 100, 0, "%")
end

do
    local sE = tE:new_section("ESP v13", "Left")
    UI.v13Esp = sE:new_toggle("Enemy ESP", false)
    UI.v13EBox = sE:new_toggle("Boxes", true)
    UI.v13EName = sE:new_toggle("Names", true)
    UI.v13EHp = sE:new_toggle("Health Bar", true)
    UI.v13EWpn = sE:new_toggle("Weapon", true)
    UI.v13EDist = sE:new_toggle("Distance", true)
    UI.v13ERes = sE:new_toggle("Resolver Tag", true)
    UI.v13EMax = sE:new_slider("ESP Max Distance", 50, 1500, 600, 0, " st")

    local sRd = tE:new_section("Radar / Arrows v13", "Right")
    UI.v13Rad = sRd:new_toggle("Radar", false)
    UI.v13RadSize = sRd:new_slider("Radar Size", 80, 260, 150, 0, "px")
    UI.v13RadRange = sRd:new_slider("Radar Range", 40, 600, 180, 0, " st")
    UI.v13Arrow = sRd:new_toggle("Off-screen Arrows", false)
    UI.v13ArrowR = sRd:new_slider("Arrow Radius", 80, 500, 240, 0, "px")
    UI.v13Lines = sRd:new_toggle("Shot Lines", false)
    UI.v13LineT = sRd:new_slider("Shot Line Time", 0.2, 2, 0.8, 1, "s")
    UI.v13Tl = sRd:new_toggle("Shot Timeline", false)

    local sMv = tE:new_section("Movement v13", "Left")
    UI.v13Bhop = sMv:new_toggle("Auto Jump (hold Space)", false)
    UI.v13Slow = sMv:new_toggle("Slow Walk", false)
    UI.v13SlowKey = sMv:new_keybind("Slow Walk Key", "Hold", "LeftShift")
    UI.v13SlowSpd = sMv:new_slider("Slow Walk Speed", 2, 16, 6, 0, "")

    local sAi = tA:new_section("Adaptive AA v13", "Right")
    UI.v13Ai = sAi:new_toggle("Adaptive AA (learns best preset)", false)
    UI.v13AiWin = sAi:new_slider("Evaluation Window", 8, 90, 20, 0, "s")
    UI.v13AiEps = sAi:new_slider("Exploration", 0, 60, 20, 0, "%")

    local sCf = tR:new_section("Config Share v13", "Right")
    UI.v13Cfg = sCf:new_textbox("Config String", "paste here", "")
    sCf:new_button("Export To String", function() if K.v13Export then K.v13Export() end end)
    sCf:new_button("Import From String", function() if K.v13Import then K.v13Import() end end)
end

do
    local sI = tS:new_section("Inspector v14", "Left")
    UI.v14Insp = sI:new_toggle("Candidate Inspector", false)
    UI.v14Heat = sI:new_toggle("Angle Heatmap", false)
    UI.v14Prof = sI:new_toggle("Performance Profiler", false)
    UI.v14Feed = sI:new_toggle("Hit / Miss Feed", false)
    UI.v14FeedT = sI:new_slider("Feed Lifetime", 1, 10, 4, 0, "s")
end

do
    local sQ = tE:new_section("Visual Control v15", "Left")
    UI.v15Panic = sQ:new_keybind("Hide All Visuals Key", "Toggle", "Delete")
    sQ:new_button("Preset: Legit Visuals", function() if K.v15Preset then K.v15Preset("legit") end end)
    sQ:new_button("Preset: Full Visuals", function() if K.v15Preset then K.v15Preset("full") end end)
    sQ:new_button("Preset: All Off", function() if K.v15Preset then K.v15Preset("off") end end)
    sQ:new_button("Print Session Summary", function() if K.v15Summary then K.v15Summary() end end)
end

do
    local sL = tE:new_section("Lag & Peek v16", "Left")
    UI.v16Lag = sL:new_toggle("Enemy Lag Tracker", true)
    UI.v16Ghost = sL:new_toggle("Peek Prediction Marker", false)
    UI.v16Min = sL:new_slider("Show Marker From Choke", 2, 14, 3, 0, "t")
    UI.v16Toast = sL:new_toggle("Notification Center", false)
    UI.v16ToastT = sL:new_slider("Notification Time", 1, 8, 3, 0, "s")
end

do
    local sRm = tS:new_section("Resolver Mode", "Left")
    UI.rMode = sRm:new_combobox("Resolver Mode", { "Classic", "Smart", "Hybrid", "Full" }, "Classic")
    UI.rCap = sRm:new_slider("Hybrid Cap For New Candidates", 40, 100, 70, 0, "")
    UI.rProven = sRm:new_slider("Proven Hit Rate To Lift Cap", 50, 90, 62, 0, "%")

    local sIf = tE:new_section("Instant Fire", "Left")
    UI.instOn = sIf:new_toggle("Instant Fire (no resolver delay)", false)
    UI.instNoSafe = sIf:new_toggle("Skip Safe/Unsure Holds", true)
    UI.instUnchoke = sIf:new_toggle("Unchoke When Target Visible", true)
    UI.instHc = sIf:new_slider("Hitchance While Instant", 1, 100, 35, 0, "%")
    UI.instDmg = sIf:new_slider("Min Visible Damage", 1, 50, 1, 0, "")
end

do
    local sR10 = tS:new_section("Resolver v10 Engine", "Left")
    UI.r10On = sR10:new_toggle("Resolver v10 Ensemble", true)
    UI.r10Ngram = sR10:new_toggle("Sequence Predictor (n-gram)", true)
    UI.r10Period = sR10:new_toggle("Period Detector", true)
    UI.r10Events = sR10:new_toggle("Event Flip Models (peek / move)", true)
    UI.r10Mag = sR10:new_toggle("Magnitude Model Per State", true)
    UI.r10Hedge = sR10:new_toggle("Online Predictor Weights", true)
    UI.r10Rel = sR10:new_toggle("Reliability Reweighting", true)
    UI.r10Explore = sR10:new_toggle("Exploration (anti-adaptive)", true)
    UI.r10Lock = sR10:new_toggle("Verified Hit Lock", true)
    UI.r10Dead = sR10:new_slider("Sign Dead Zone", 4, 20, 8, 0, "°")
    UI.r10Eta = sR10:new_slider("Weight Learning Rate", 1, 40, 12, 0, "%")
    UI.r10Gap = sR10:new_slider("Exploration Score Gap", 2, 20, 7, 0, "")
    UI.r10LockT = sR10:new_slider("Lock Time", 2, 15, 6, 0, "s")
    UI.r10Gain = sR10:new_slider("Reliability Gain", 0, 200, 80, 0, "%")
    UI.r10Prior = sR10:new_slider("Reliability Prior Strength", 2, 20, 6, 0, "")
    UI.r10Decay = sR10:new_slider("Statistics Decay", 90, 100, 98, 0, "%")
    UI.r10Votes = sR10:new_slider("Vote Candidates Weight", 20, 150, 100, 0, "%")
    UI.r10Save = sR10:new_toggle("Persist v10 Learning", true)
    sR10:new_button("Dump v10 State", function() if K.r10Dump then K.r10Dump() end end)
    sR10:new_button("Reset v10 Learning", function() if K.r10Reset then K.r10Reset() end end)
end

local PRESETS = {
    Default = {
        yawBase = "Menu", pitch = "Fake Zero", desync = 86, sideMode = "Random", jitMode = "Off", jitAmt = 0,
        lag = true, lagLimit = 14, lagVar = 0, panicOn = true, panicCone = 30, panicExt = 60,
        dtdOn = false, dtdPattern = "Alternate", dtdPitch = 89, dtdYaw = 120, dtdInt = 30, fsOn = false,
    },
    Aggressive = {
        yawBase = "Backward", pitch = "Down", desync = 86, sideMode = "Random", jitMode = "Random", jitAmt = 120,
        lag = true, lagLimit = 14, lagVar = 80, panicOn = true, panicCone = 30, panicExt = 70,
        dtdOn = true, dtdPattern = "Random", dtdPitch = 89, dtdYaw = 160, dtdInt = 20, fsOn = false,
    },
    Defensive = {
        yawBase = "Backward", pitch = "Fake Zero", desync = 58, sideMode = "Per Shift", jitMode = "Desync-Synced", jitAmt = 90,
        lag = true, lagLimit = 10, lagVar = 60, panicOn = true, panicCone = 20, panicExt = 60,
        dtdOn = true, dtdPattern = "Alternate", dtdPitch = 89, dtdYaw = 120, dtdInt = 35, fsOn = true,
    },
    ["Low delta"] = {
        yawBase = "Backward", pitch = "Down", desync = 30, sideMode = "LBY", jitMode = "Irregular", jitAmt = 45,
        lag = true, lagLimit = 6, lagVar = 40, panicOn = true, panicCone = 25, panicExt = 40,
        dtdOn = false, dtdPattern = "Alternate", dtdPitch = 45, dtdYaw = 60, dtdInt = 50, fsOn = true,
    },
    Unpredictable = {
        yawBase = "Sideways", pitch = "Fake Up", desync = 86, sideMode = "Phase", jitMode = "Random", jitAmt = 160,
        lag = true, lagLimit = 12, lagVar = 100, panicOn = true, panicCone = 35, panicExt = 80,
        dtdOn = true, dtdPattern = "Random", dtdPitch = 89, dtdYaw = 180, dtdInt = 15, fsOn = false,
    },
    Freestanding = {
        yawBase = "Backward", pitch = "Fake Zero", desync = 86, sideMode = "Per Shift", jitMode = "Desync-Synced", jitAmt = 60,
        lag = true, lagLimit = 10, lagVar = 60, panicOn = true, panicCone = 25, panicExt = 50,
        dtdOn = true, dtdPattern = "Alternate", dtdPitch = 89, dtdYaw = 120, dtdInt = 35, fsOn = true,
    },
}

local CFG_SKIP = {
    fhKey = true, autoDtKey = true, invertKey = true, antiMissKey = true, uwKey = true, ghKey = true,
    fsKey = true, manL = true, manR = true, manB = true, dtdKey = true, preset = true, cfgSlot = true,
    fbKey = true, fsafeKey = true, mdKey = true, peekKey = true, resPreset = true, killKey = true,
}

local function syncClantag()
    local want = ""
    if UI.tagOn:get() then want = UI.tagText:get() or "" end
    local anim = string.lower(UI.tagAnim:get() or "static")
    local key = want .. "|" .. anim
    if key == C.key then return end
    C.key = key
    if want == "" then
        pcall(clantag.reset)
    else
        pcall(clantag.set, want, anim, 0.3)
    end
end

local function onHit()
    if not UI.hitOn:get() then return end
    local now = globals.curtime()
    if now - H.t < UI.hitDur:get() then return end
    H.t = now
    if H.img then
        local old = H.img
        pcall(function() old:Remove() end)
        H.img = nil
    end
    local w2, h2 = render.screen_size()
    local ok, img = pcall(render.image, w2 / 2 - 200, h2 / 2 - 200, 400, 400,
        HIT_IMAGES[math.random(1, #HIT_IMAGES)], color(255, 255, 255), 0, 100)
    if ok then H.img = img end
end

local function updateThreat(tc)
    if tc - T.last < 2 then return end
    T.last = tc
    T.on = false
    T.who = nil
    local info = aa.get_info()
    local head = info and info.server_head_pos
    if not head then return end
    local range = UI.threatRange:get()
    for _, e in ipairs(getEnemies()) do
        if alive(e) then
            local hp = hitboxPos(e, "head")
            if hp and (hp - head).Magnitude < range then
                local frac = trace.line(hp, head)
                if frac >= 0.98 then
                    T.on = true
                    T.who = e
                    break
                end
            end
        end
    end
end

local function isNightmare(p)
    local kw = string.lower(UI.nmKey:get() or "")
    if kw == "" then return false end
    local ok, name = pcall(clantag.format, p)
    if not ok or type(name) ~= "string" then return false end
    return string.find(string.lower(name), kw, 1, true) ~= nil
end

local function refreshNm(tc)
    if tc - NM.last < 64 then return end
    NM.last = tc
    local any = false
    for _, p in ipairs(getEnemies()) do
        if alive(p) then
            local st = stateOf(entity.get_player_slot(p) or p)
            st.nm = isNightmare(p)
            if st.nm then any = true end
        end
    end
    A.nmPresent = any
end

local function hazardWords()
    local txt = string.lower(UI.fgWords:get() or "")
    if FG.wordsKey ~= txt then
        FG.wordsKey = txt
        local words = {}
        for w in string.gmatch(txt, "[^,%s]+") do
            words[#words + 1] = w
        end
        FG.words = words
        FG.dirty = true
    end
    return FG.words
end

local function hazardMatch(o, words, mine)
    local nm = string.lower(o.Name)
    for _, w in ipairs(words) do
        if string.find(nm, w, 1, true) then
            if mine and o:IsDescendantOf(mine) then return false end
            return o:IsA("BasePart") or o:IsA("Fire") or o:IsA("ParticleEmitter")
                or o:IsA("Attachment") or o:IsA("Model")
        end
    end
    return false
end

local function startScan()
    if FG.scanning then return end
    FG.scanning = true
    FG.dirty = false
    task.spawn(function()
        local words = hazardWords()
        FG.list = {}
        if #words > 0 then
            local ok, all = pcall(function() return workspace:GetDescendants() end)
            if ok and type(all) == "table" then
                local me = lp()
                local mine = me and me.Character
                local n = #all
                local i = 1
                while i <= n do
                    local last = math.min(i + 249, n)
                    local from = i
                    pcall(function()
                        for j = from, last do
                            if #FG.list >= 48 then return end
                            local o = all[j]
                            if hazardMatch(o, words, mine) then
                                FG.list[#FG.list + 1] = o
                            end
                        end
                    end)
                    i = last + 1
                    task.wait()
                end
            end
        end
        FG.scanning = false
    end)
end

pcall(function()
    workspace.DescendantAdded:Connect(function(o)
        if not UI.fgOn:get() or #FG.list >= 48 then return end
        local words = hazardWords()
        if #words == 0 then return end
        local me = lp()
        local mine = me and me.Character
        local ok, good = pcall(hazardMatch, o, words, mine)
        if ok and good then FG.list[#FG.list + 1] = o end
    end)
end)

local function hazardInfo(o)
    local ok, pos, extra = pcall(function()
        if o:IsA("BasePart") then
            return o.Position, math.max(o.Size.X, o.Size.Z) / 2
        end
        if o:IsA("Model") then
            local cf, size = o:GetBoundingBox()
            return cf.Position, math.max(size.X, size.Z) / 2
        end
        if o:IsA("Attachment") then
            return o.WorldPosition, 0
        end
        local par = o.Parent
        if par and par:IsA("BasePart") then
            return par.Position, math.max(par.Size.X, par.Size.Z) / 2
        end
        if par and par:IsA("Attachment") then
            return par.WorldPosition, 0
        end
        return nil, 0
    end)
    if ok then return pos, extra or 0 end
    return nil, 0
end

local function fireGuard(tc)
    if not UI.fgOn:get() then
        FG.evading = false
        return false
    end
    hazardWords()
    if (FG.dirty or not FG.started) and not FG.scanning then
        FG.started = true
        startScan()
    end
    if #FG.list == 0 then
        FG.evading = false
        return false
    end
    if tc % 2 == 1 and FG.evading then return true end
    if not FG.evading and tc % 3 ~= 0 then return false end
    local hrp = rootPart()
    if not hrp then
        FG.evading = false
        return false
    end
    local pos = hrp.Position
    local rad = UI.fgRadius:get()
    local nowT = globals.curtime()
    K.fireBurn(nowT)
    local boosting = nowT < K.fire.boost
    if boosting then rad = rad * 1.6 end
    local push = Vector3.new(0, 0, 0)
    local bestFlat, bestD, bestRad = nil, 1e9, rad
    for i = #FG.list, 1, -1 do
        local o = FG.list[i]
        local okp, par = pcall(function() return o.Parent end)
        if not okp or par == nil then
            table.remove(FG.list, i)
        else
            local hp, extra = hazardInfo(o)
            if hp then
                local flat = Vector3.new(pos.X - hp.X, 0, pos.Z - hp.Z)
                local d = flat.Magnitude
                local r2 = rad + extra
                if d < r2 and math.abs(pos.Y - hp.Y) < 14 then
                    if d > 0.05 then push = push + flat.Unit * (r2 - d) end
                    if d < bestD then
                        bestFlat, bestD, bestRad = flat, d, r2
                    end
                end
            end
        end
    end
    if not bestFlat then
        FG.evading = false
        return false
    end
    FG.evading = true
    local dir = Vector3.new(1, 0, 0)
    if push.Magnitude > 0.05 then
        dir = push.Unit
    elseif bestFlat.Magnitude > 0.05 then
        dir = bestFlat.Unit
    end
    dir = K.escape(pos, dir)
    if UI.fgMode:get() == "Teleport Out" or boosting then
        if tc - FG.last >= 6 then
            FG.last = tc
            pcall(function() hrp.CFrame = hrp.CFrame + dir * (bestRad - bestD + 2) end)
        end
    else
        local sp = UI.fgSpeed:get()
        pcall(function()
            local v = hrp.AssemblyLinearVelocity
            hrp.AssemblyLinearVelocity = Vector3.new(dir.X * sp, v.Y, dir.Z * sp)
        end)
    end
    return true
end

local function ultraWallbang(tc, eye)
    if not (UI.uwOn:get() and kbOn(UI.uwKey)) or not eye then
        UW.active = false
        UW.live = false
        UW.target = nil
        return false
    end
    if tc - UW.scan >= 3 then
        UW.scan = tc
        local need = UI.uwMin:get()
        local arm = math.min(UI.uwArm:get(), UI.uwPredict:get())
        local points = {}
        local steps = {}
        local t = 2
        while t <= arm do
            local pe = predictEye(eye, t)
            if pe then
                points[t] = pe
                steps[#steps + 1] = t
            end
            t = t + 2
        end
        local foundE, bestT = nil, nil
        for _, e in ipairs(K.sorted(eye)) do
            if alive(e) then
                for _, hb in ipairs(WB_HITBOXES) do
                    if dmgInfo(eye, e, hb) >= need then
                        foundE, bestT = e, 0
                        break
                    end
                end
                if bestT == 0 then break end
                for _, tt in ipairs(steps) do
                    if bestT == nil or tt < bestT then
                        for _, hb in ipairs(WB_HITBOXES) do
                            if dmgInfo(points[tt], e, hb) >= need then
                                foundE, bestT = e, tt
                                break
                            end
                        end
                    end
                end
            end
        end
        if foundE then
            UW.holdTo = tc + UI.uwHold:get()
            UW.target = foundE
            UW.live = (bestT == 0)
        end
    end
    if UW.target and not alive(UW.target) then
        UW.target = nil
        UW.holdTo = -100
    end
    UW.active = tc < UW.holdTo
    if not UW.active then UW.live = false end
    if UW.active and UW.live and UI.uwShift:get() and tc - UW.last >= 3
        and rage.is_double_tap_charged()
        and not rage.is_double_tap_shifting() then
        UW.last = tc
        pcall(rage.shift_ticks, 14, true)
        aa.unchoke()
    end
    return UW.active
end

local function resetAAState()
    pcall(aa.reset)
    A.mod = nil
    S.lagOff = false
end

local function applyModifier(name)
    if A.mod == name then return end
    A.mod = name
    if name == "None" then
        aa.override_yaw_modifier("Disabled")
    elseif name == "Spin" or name == "3-Way" or name == "5-Way" then
        aa.override_yaw_modifier(name)
    elseif name == "Sway" then
        aa.override_yaw_modifier(function(t, base) return math.sin(t * 0.2) * 35 end)
    elseif name == "Light Speed" then
        aa.override_yaw_modifier(function(t, base) return (t % 2 == 0) and 180 or -180 end)
    end
end

local function pixelShift(mag)
    local hrp = rootPart()
    if not hrp then return end
    local o = Vector3.new(math.random(-100, 100) / 100 * mag,
                          math.random(-50, 50) / 100 * mag,
                          math.random(-100, 100) / 100 * mag)
    pcall(function() hrp.CFrame = hrp.CFrame + o end)
end

local function ghostSway()
    local hrp = rootPart()
    if not hrp then return end
    local mag = UI.ghSway:get()
    GH.phase = GH.phase + 0.35
    local o = Vector3.new(math.sin(GH.phase) * mag, 0, math.cos(GH.phase * 0.8) * mag)
    pcall(function() hrp.CFrame = hrp.CFrame:Lerp(hrp.CFrame + o, 0.6) end)
end

local function lbyTick(now)
    if now < LB.target then return end
    LB.side = not LB.side
    if not LB.side then LB.phase = not LB.phase end
    local lo = UI.lbyMin:get() / 1000
    local hi = math.max(lo, UI.lbyMax:get() / 1000)
    LB.target = now + lo + math.random() * (hi - lo)
end

local function jitterValue(tc, inv)
    local mode = UI.jitMode:get()
    local amt = UI.jitAmt:get()
    if mode == "Off" or amt == 0 then return 0 end
    if mode == "Tick Jitter" then
        A.jdir = not A.jdir
        return A.jdir and amt or -amt
    elseif mode == "Irregular" then
        if tc >= A.jnext then
            A.jdir = not A.jdir
            A.jnext = tc + (tc % 4) + 1
        end
        local k = 0.5 + math.random() * 0.5
        return A.jdir and amt * k or -(amt * k)
    elseif mode == "Desync-Synced" then
        return inv and amt or -amt
    elseif mode == "Spin" then
        A.spin = (A.spin + UI.jitSpin:get() * globals.frametime()) % 360
        return A.spin
    elseif mode == "5-Way" then
        A.five = (A.five + 1) % 5
        return ({ -amt, -amt / 2, 0, amt / 2, amt })[A.five + 1]
    elseif mode == "Random" then
        return (math.random() * 2 - 1) * amt
    end
    return 0
end

local function baseYawValue()
    local m = UI.yawBase:get()
    if m == "Backward" then return 180 end
    if m == "Sideways" then return 90 end
    if m == "Forward" then return 0 end
    if m == "Custom" then return UI.yawCustom:get() end
    return nil
end

local function updateManual()
    if not UI.manOn:get() then
        A.manual = nil
    elseif kbOn(UI.manL) then
        A.manual = "Left"
    elseif kbOn(UI.manR) then
        A.manual = "Right"
    elseif kbOn(UI.manB) then
        A.manual = "Back"
    else
        A.manual = nil
    end
end

local function fsExposure(yaw, heads, head)
    local from = head + yawVec(yaw) * 2
    local count = 0
    local near = math.huge
    for _, h in ipairs(heads) do
        local f = trace.line(from, h)
        if f < 1 then
            count = count + 1
            local d = f * (from - h).Magnitude
            if d < near then near = d end
        end
    end
    local score = count * 100
    if UI.fsNear:get() and count > 0 then
        score = score + math.max(0, 200 - near) * 0.3
    end
    return score
end

local function freestandYaw(tc)
    if tc - FS.tick < 4 then return FS.yaw end
    FS.tick = tc
    FS.yaw = nil
    local info = aa.get_info()
    local head = info and info.server_head_pos
    local me = lp()
    local mypos = me and entity.get_player_position(me)
    if not head or not mypos then return nil end
    local radius = UI.fsRadius:get()
    local heads = {}
    for _, e in ipairs(getEnemies()) do
        if alive(e) then
            local hp = hitboxPos(e, "head")
            local pos = entity.get_player_position(e)
            if hp and pos and (pos - mypos).Magnitude <= radius then
                heads[#heads + 1] = hp
            end
        end
    end
    if #heads == 0 then return nil end
    local step = math.max(5, UI.fsSteps:get())
    local bestS, bestY = 0, nil
    local y = -180
    while y <= 180 - step do
        local sc = fsExposure(y, heads, head)
        if sc > bestS then
            bestS = sc
            bestY = y
        end
        y = y + step
    end
    FS.yaw = bestY
    return bestY
end

local function aimThreat(tc)
    if tc - PN.tick < 2 then return PN.cache end
    PN.tick = tc
    PN.cache = false
    local me = lp()
    local head = me and hitboxPos(me, "head")
    if not head then return false end
    local cone = UI.panicCone:get()
    local aimCheck = UI.panicAim:get()
    for _, e in ipairs(getEnemies()) do
        if alive(e) then
            local eh = hitboxPos(e, "head")
            if eh then
                local frac = trace.line(eh, head)
                if frac >= 0.98 then
                    local dist = (eh - head).Magnitude
                    if not aimCheck or dist < 60 then
                        PN.cache = true
                        break
                    end
                    local _, yaw = entity.get_player_angles_deg(e)
                    if yaw then
                        local d = head - eh
                        local bearing = math.deg(atan2(d.X, d.Z))
                        local c2 = cone * clampN(500 / math.max(dist, 1), 0.5, 2)
                        if angDist(bearing, yaw) <= math.min(c2, 89) then
                            PN.cache = true
                            break
                        end
                    end
                end
            end
        end
    end
    return PN.cache
end

local function dtdSide()
    local pat = UI.dtdPattern:get()
    if pat == "Left Only" then return false end
    if pat == "Right Only" then return true end
    if pat == "Random" then return math.random() > 0.5 end
    return not DTA.side
end

local function dtdUpdate(now)
    if not UI.dtdOn:get() or not kbOn(UI.dtdKey) then
        DTA.state = 0
        DTA.was = false
        return false
    end
    local sh = rage.is_double_tap_shifting()
    if DTA.was and not sh and DTA.state == 1 then
        if UI.dtdUnchoke:get() then pcall(aa.unchoke) end
        DTA.state = 2
        DTA.since = now
    end
    DTA.was = sh
    if DTA.state == 2 and now - DTA.since >= 0.25 then DTA.state = 0 end
    if DTA.state == 0 and sh then
        DTA.state = 1
        DTA.last = 0
    end
    if DTA.state == 1 then
        local iv = math.max(UI.dtdInt:get() / 1000, 0.008)
        if now - DTA.last >= iv then
            DTA.side = dtdSide()
            DTA.last = now
        end
        return true
    end
    return false
end

local DS_FIB = { 1, 2, 3, 5, 8, 13, 8, 5, 3, 2 }
local DS_MODES = { "Pendulum", "Fibonacci", "Breathing", "Anti-Brute", "LBY Break", "Asymmetric" }

local function dsState()
    local D = A.ds
    if not D then
        D = { phase = 0, inv = false, fib = 1, fibNext = 0, hp = 100, hits = { [true] = 0, [false] = 0 },
              ladder = 0, holdTo = 0, burst = 0, lbySide = false, tri = 1, mix = nil, mixTo = 0,
              lastSet = nil, asymNext = 0, mode = "-" }
        A.ds = D
    end
    return D
end

local function dsRun(mode, P, D, tc, now, lo, hi, speed)
    local span = hi - lo
    local before = D.inv
    if mode == "Pendulum" then
        D.phase = D.phase + speed * 0.03
        local s = math.sin(D.phase)
        D.inv = s > 0
        P.limit = lo + span * math.sqrt(math.abs(s))
    elseif mode == "Fibonacci" then
        if tc >= D.fibNext then
            D.inv = not D.inv
            D.fib = (D.fib % #DS_FIB) + 1
            D.fibNext = tc + DS_FIB[D.fib]
        end
        P.limit = lo + span * (0.4 + 0.6 * DS_FIB[D.fib] / 13)
    elseif mode == "Breathing" then
        D.phase = D.phase + speed * 0.04
        local tri = math.abs(((D.phase / math.pi) % 2) - 1)
        if tri < 0.1 and D.tri >= 0.1 then
            D.inv = not D.inv
        end
        D.tri = tri
        P.limit = lo + span * tri
    elseif mode == "Anti-Brute" then
        if S.hp < D.hp then
            D.hits[D.inv] = D.hits[D.inv] + 1
            D.ladder = (D.ladder + 1) % 3
            D.inv = not D.inv
            D.holdTo = now + 0.4 + math.random() * 0.8
        elseif now >= D.holdTo then
            local pref = D.hits[true] <= D.hits[false]
            if math.random() < 0.65 then
                D.inv = pref
            else
                D.inv = not D.inv
            end
            D.holdTo = now + 0.3 + math.random() * 1.1
        end
        local rung = ({ 1.0, 0.68, 0.4 })[D.ladder + 1]
        P.limit = lo + span * rung + (math.random() * 2 - 1) * 4
    elseif mode == "LBY Break" then
        lbyTick(now)
        if LB.side ~= D.lbySide then
            D.lbySide = LB.side
            D.burst = 3
        end
        if D.burst > 0 then
            D.burst = D.burst - 1
            D.inv = not D.inv
            P.limit = (D.burst % 2 == 0) and hi or lo
        else
            D.inv = LB.phase
            P.limit = hi
        end
    elseif mode == "Asymmetric" then
        if tc >= D.asymNext then
            D.inv = not D.inv
            D.asymNext = tc + math.random(2, 4)
        end
        P.limit = D.inv and hi or (lo + span * 0.45)
    end
    P.inv = D.inv
    return D.inv ~= before
end

local function dsPlan(P, tc, now)
    local D = dsState()
    if D.lastSet ~= nil and A.inv ~= D.lastSet then
        D.inv = A.inv
    end
    local lo = clampN(UI.dsMin:get(), 10, 86)
    local hi = clampN(UI.dsMax:get(), 10, 86)
    if lo > hi then lo, hi = hi, lo end
    local speed = UI.dsSpeed:get()
    if UI.dsProf:get() then
        local okM, mst = pcall(movement.get_state, lp())
        if okM and type(mst) == "string" then
            if mst == "InAir" then
                hi = math.min(hi, UI.dsAirMax:get())
            elseif mst == "Running" then
                hi = math.min(hi, UI.dsMoveMax:get())
                speed = UI.dsMoveSpeed:get()
            elseif mst == "Crouching" then
                hi = math.min(hi, UI.dsDuckMax:get())
            end
        end
        if lo > hi then lo = math.max(10, hi - 10) end
    end
    local mode = UI.dsMode:get()
    if mode == "Chaos Mix" then
        if not D.mix or now >= D.mixTo then
            D.mix = DS_MODES[math.random(1, #DS_MODES)]
            D.mixTo = now + UI.dsMixTime:get() * (0.7 + math.random() * 0.6)
        end
        mode = D.mix
    end
    local flipped = dsRun(mode, P, D, tc, now, lo, hi, speed)
    P.limit = clampN(P.limit, 10, 86)
    if flipped and UI.dsUnchoke:get() then
        P.unchoke = true
    end
    if UI.dsRoll:get() and P.ext == nil then
        local amt = UI.dsRollAmt:get()
        P.ext = (P.inv and 1 or -1) * amt * (0.6 + 0.4 * math.sin(now * 9))
    end
    D.hp = S.hp
    D.mode = mode
    D.lastSet = P.inv
    A.inv = P.inv
end

local function planAA(tc, now)
    local P = {
        pitch = nil, fakePitch = nil, fakePitchAngle = nil, ext = nil,
        yaw = 0, inv = nil, limit = UI.desync:get(),
        lagOn = UI.lag:get(), lagLimit = UI.lagLimit:get(), lagVar = UI.lagVar:get(),
        unchoke = false, teleport = false, shift = false, ghost = false,
        base = nil, baseMode = "camera", ovr = false,
    }

    if UI.adaptLag:get() then
        local okM, mst = pcall(movement.get_state, lp())
        if okM and type(mst) == "string" then
            if mst == "InAir" then
                P.lagLimit = UI.lagAir:get()
            elseif mst == "Running" then
                P.lagLimit = UI.lagMove:get()
            else
                P.lagLimit = UI.lagStand:get()
            end
        end
    end

    local pm = UI.pitch:get()
    if pm == "Down" or pm == "Up" or pm == "Zero" then
        P.pitch = pm
    elseif pm == "Fake Up" then
        P.pitch = "Down"; P.fakePitch = "Up"
    elseif pm == "Fake Zero" then
        P.pitch = "Down"; P.fakePitch = "Zero"
    elseif pm == "Random" then
        P.pitch = math.random(-89, 89)
    end
    local fa = UI.fakePitchAngle:get()
    if fa ~= 0 then P.fakePitchAngle = fa end
    local ex = UI.ext:get()
    if ex ~= 0 then P.ext = ex end

    local sm = UI.sideMode:get()
    if sm == "LBY" or sm == "Phase" then lbyTick(now) end
    if sm == "Static" then
        P.inv = kbOn(UI.invertKey)
    elseif sm == "Jitter" then
        if tc - A.lastFlip >= UI.jitterTicks:get() then
            A.lastFlip = tc
            A.inv = not A.inv
        end
        P.inv = A.inv
    elseif sm == "Random" then
        if tc % 2 == 0 then A.inv = (math.random(1, 2) == 1) end
        P.inv = A.inv
    elseif sm == "Drift" then
        A.phase = A.phase + 0.1
        P.yaw = math.sin(A.phase) * UI.driftAmp:get()
        if now >= A.nextHold then
            A.inv = not A.inv
            A.nextHold = now + 1 + math.random() * 2
        end
        P.inv = A.inv
    elseif sm == "LBY" then
        A.inv = LB.side
        P.inv = A.inv
    elseif sm == "Phase" then
        A.inv = LB.phase
        P.inv = A.inv
    elseif sm == "Per Shift" then
        local shifting = rage.is_double_tap_shifting()
        if shifting and not A.wasShift then A.inv = (math.random() > 0.5) end
        A.wasShift = shifting
        P.inv = A.inv
    end

    if UI.dsOn:get() then
        dsPlan(P, tc, now)
    end

    if A.flipInv then
        A.flipInv = false
        A.inv = not A.inv
        P.inv = A.inv
        P.unchoke = true
    end

    P.yaw = P.yaw + jitterValue(tc, P.inv)

    if UI.chaos:get() then
        P.lagOn = true
        P.lagLimit = UI.chaosChoke:get()
        P.lagVar = 100
        if tc % 2 == 0 then A.inv = (math.random(1, 2) == 1) end
        P.inv = A.inv
        P.yaw = P.yaw + math.sin(now * 50) * UI.chaosJitter:get()
        if math.random(1, 5) == 1 then P.unchoke = true end
        if UI.pixelShift:get() and tc % 2 == 0 then P.shift = true end
    end

    local dtd = dtdUpdate(now)
    updateManual()
    local fsYaw = nil
    if A.manual then
        P.ovr = true
        P.baseMode = "camera"
        if A.manual == "Left" then P.base = -90
        elseif A.manual == "Right" then P.base = 90
        else P.base = 180 end
    elseif UI.fsOn:get() and kbOn(UI.fsKey) and not dtd then
        fsYaw = freestandYaw(tc)
        if fsYaw then
            P.ovr = true
            P.base = fsYaw
            P.baseMode = "world"
        end
    end
    if not P.ovr then
        local bv = baseYawValue()
        if bv then
            P.ovr = true
            P.base = bv
            P.baseMode = "camera"
        end
    end

    local reactive = tc < A.reactUntil
    local nmThreat = A.nmPresent and UI.nmAA:get()

    local panic = UI.panicOn:get() and not dtd and aimThreat(tc)
    PN.active = panic and true or false
    if panic then
        P.ext = UI.panicExt:get() * (A.inv and 1 or -1)
        if UI.panicUnchoke:get() and tc % 2 == 0 then P.unchoke = true end
    end

    if dtd then
        local fl = UI.dtdPitch:get()
        if fl > 0 then
            P.pitch = DTA.side and fl or -fl
            P.fakePitch = nil
        end
        local yf = UI.dtdYaw:get()
        if yf > 0 then
            P.yaw = P.yaw + (DTA.side and yf or -yf)
        end
    end

    if UI.antiMiss:get() and kbOn(UI.antiMissKey) and (T.on or reactive) then
        A.inv = not A.inv
        P.inv = A.inv
        local swing = UI.amSwing:get()
        P.yaw = P.yaw + ((tc % 2 == 0) and swing or -swing)
        if tc % UI.amUnchoke:get() == 0 then P.unchoke = true end
    end

    local defOn = UI.defensive:get() and (T.on or reactive or nmThreat)
    A.def = defOn and true or false
    if defOn then
        P.lagOn = true
        P.lagLimit = 14
        P.lagVar = 0
        if tc % UI.defPeriod:get() == 0 then
            P.pitch = (math.random(1, 2) == 1) and 89 or -89
            P.yaw = P.yaw + ((math.random(1, 2) == 1) and 180 or -180)
            P.ext = math.random(-100, 100)
            P.unchoke = true
            if UI.defShift:get() and now - A.shiftLast > 1.0 and rage.is_double_tap_charged() then
                A.shiftLast = now
                pcall(rage.shift_ticks, 14)
            end
        end
    end

    if UI.ghOn:get() and kbOn(UI.ghKey) then
        GH.on = true
        P.ghost = true
        P.lagOn = true
        P.lagLimit = UI.ghChoke:get()
        P.lagVar = 0
        if tc % UI.ghFlush:get() == 0 then P.unchoke = true end
    else
        GH.on = false
    end

    if UI.chokeTp:get() and tc % UI.chokeTpTicks:get() == 0 then
        P.teleport = true
        P.unchoke = true
    end

    if UI.lcOn:get() then
        local okS, sp = pcall(movement.get_speed, lp())
        if okS and type(sp) == "number" and sp > UI.lcSpeed:get() and tc % UI.lcTicks:get() == 0 then
            P.teleport = true
            P.unchoke = true
        end
    end
    if UI.ptOn:get() and panic and S.hp <= UI.ptHp:get() and tc % UI.ptTicks:get() == 0 then
        P.teleport = true
        P.unchoke = true
    end

    if UI.survOn:get() and S.hp <= UI.survHp:get() and K.anyEnemy() then
        P.lagOn = true
        P.lagLimit = 14
        P.lagVar = UI.survVar:get()
        P.limit = 86
        if T.on or tc < A.reactUntil then
            if tc % UI.survFlick:get() == 0 then
                P.ext = math.random(-100, 100)
                P.unchoke = true
            end
            P.yaw = P.yaw + ((tc % 2 == 0) and 90 or -90)
        end
    end

    if UI.idleLag:get() and not K.anyEnemy() then
        P.lagOn = false
        P.unchoke = false
        P.teleport = false
    end

    if dtd then
        A.owner = "DT"
    elseif A.manual then
        A.owner = "MANUAL"
    elseif fsYaw then
        A.owner = "FREESTAND"
    elseif panic then
        A.owner = "PANIC"
    else
        A.owner = "AA"
    end

    return P
end

local function applyAA(P)
    if P.ovr ~= A.ovr then
        if A.ovr and not P.ovr then resetAAState() end
        A.ovr = P.ovr
    end
    applyModifier(UI.yawMod:get())
    aa.override_body_yaw(true)
    aa.override_desync_limits(P.limit, P.limit)
    if P.inv ~= nil then aa.override_inverter(P.inv) end
    if P.ovr then
        aa.override_yaw(norm(P.base + P.yaw), P.baseMode)
        aa.override_yaw_offset(0)
    else
        aa.override_yaw_offset(P.yaw, true)
    end
    aa.override_pitch(P.pitch)
    aa.override_fake_pitch(P.fakePitch)
    aa.override_fake_pitch_angle(P.fakePitchAngle)
    aa.override_extended_angles(P.ext)

    if P.lagOn and not S.stopped then
        aa.override_fake_lag(true)
        aa.override_fake_lag_limit(P.lagLimit)
        aa.override_fake_lag_variability(P.lagVar)
        S.lagOff = false
    elseif not S.lagOff then
        S.lagOff = true
        aa.override_fake_lag(false)
        if aa.is_fake_lag_choking() then aa.flush_choked() end
    end

    if P.unchoke and not S.lagOff then aa.unchoke() end
    if P.teleport then aa.force_teleport() end
    if P.shift then pixelShift(UI.pixelMag:get()) end
    if P.ghost and not S.stopped then ghostSway() end
end

local function applyRage(md, hc)
    if md == nil and hc == nil then
        if RG.md ~= nil or RG.hc ~= nil then
            rage.reset()
            RG.md = nil
            RG.hc = nil
            FB.baim = false
            FB.safe = false
        end
        return
    end
    if md ~= nil and md ~= RG.md then
        RG.md = md
        rage.override_min_damage(md)
    end
    if hc ~= nil and hc ~= RG.hc then
        RG.hc = hc
        rage.override_hitchance(hc)
    end
end

local function findLethal(eye)
    for _, e in ipairs(getEnemies()) do
        if alive(e) then
            local hp = entity.get_player_health(e) or 100
            local dh = dmgTo(eye, e, "head")
            local dc = dmgTo(eye, e, "chest")
            if dh >= hp or dc >= hp then return e end
        end
    end
    return nil
end

local function stopLogic(tc, eye, uwOn, evading)
    local want = false
    if UI.iqOn:get() and eye then
        if tc - IQ.last >= 3 then
            IQ.last = tc
            IQ.target = findLethal(eye)
        end
        if IQ.target and not alive(IQ.target) then IQ.target = nil end
        if IQ.target then
            want = true
            if UI.iqDt:get() and tc - IQ.dtLast >= 4 and rage.is_double_tap_charged() then
                IQ.dtLast = tc
                pcall(rage.shift_ticks, 14, true)
            end
        end
    else
        IQ.target = nil
    end

    if not want and uwOn then want = true end

    if not want and UI.autoStop:get() and eye then
        local t = rage.get_target()
        if t and t.player then
            local ep = entity.get_player_position(t.player)
            if ep and clear(eye, ep, t.player) then want = true end
        end
    end

    if not want and UI.earlyStop:get() > 0 and eye then
        local t = rage.get_target()
        if t and t.player then
            local pe = predictEye(eye, UI.earlyStop:get())
            local ep = entity.get_player_position(t.player)
            if pe and ep and clear(pe, ep, t.player) then want = true end
        end
    end

    if want then S.holdTo = tc + UI.stopHold:get() end
    if tc < S.holdTo then want = true end
    if evading then want = false end

    if want then stopOn() else stopOff() end
    return IQ.target ~= nil
end

local function applyForce()
    local b = UI.fbOn:get() and kbOn(UI.fbKey) or false
    local sp = UI.fsafeOn:get() and kbOn(UI.fsafeKey) or false
    if b ~= FB.baim then
        FB.baim = b
        pcall(rage.override_force_baim, b)
    end
    if sp ~= FB.safe then
        FB.safe = sp
        pcall(rage.override_force_safe_point, sp)
    end
end

local function syncHitsound()
    local want = ""
    if UI.hsndOn:get() then want = tostring(UI.hsnd:get() or "") end
    if want == HSND.key then return end
    HSND.key = want
    if want == "" then
        pcall(sounds.reset_hitsound)
    else
        pcall(sounds.override_hitsound, want, 1.0, 1.0)
    end
end

local function updatePriority(tc)
    if not UI.prioOn:get() then return end
    if tc - PRIO.tick < 8 then return end
    PRIO.tick = tc
    local list = getEnemies()
    local best, bh = nil, 1e9
    for _, e in ipairs(list) do
        if alive(e) then
            local h = entity.get_player_health(e) or 100
            if h < bh then
                best, bh = e, h
            end
        end
    end
    for _, e in ipairs(list) do
        if alive(e) then pcall(plist.set, e, "High priority", e == best) end
    end
end

local function peekAssist()
    local hrp = rootPart()
    if not (UI.peekOn:get() and kbOn(UI.peekKey)) or not hrp then
        PK.origin = nil
        PK.was = false
        PK.ret = false
        return false
    end
    if not PK.was then
        PK.was = true
        PK.origin = hrp.Position
    end
    if PK.ret and PK.origin then
        local d = PK.origin - hrp.Position
        if d.Magnitude < 1.2 then
            PK.ret = false
        else
            pcall(function() hrp.CFrame = hrp.CFrame + d * UI.peekSpeed:get() end)
        end
    end
    return PK.ret
end

local function groupOf(r)
    r = r or "-"
    if string.find(r, "lby", 1, true) then return "lby" end
    if string.find(r, "last_hit", 1, true) then return "last_hit" end
    if string.find(r, "anti_miss", 1, true) then return "anti_miss" end
    if string.find(r, "free", 1, true) then return "free" end
    if string.find(r, "nm", 1, true) then return "nm" end
    if r == "v+58" or r == "v-58" or r == "v+86" or r == "v-86" or r == "visual" then return "visual" end
    return r
end

local function bump(tbl, key, hit)
    local s = tbl[key]
    if not s then
        s = { h = 0, m = 0 }
        tbl[key] = s
    end
    if hit then s.h = s.h + 1 else s.m = s.m + 1 end
end

local function sampleHistory(st, tc, vis)
    if tc - st.sampTick < 2 then return end
    st.sampTick = tc
    local h = st.hist
    h[#h + 1] = vis
    if #h > 8 then table.remove(h, 1) end
    local n = #h
    if n >= 3 then
        local sum = 0
        for i = 2, n do
            sum = sum + math.abs(norm(h[i] - h[i - 1]))
        end
        st.jit = sum / (n - 1)
    end
end

local function freeSide(st, tc, eye, p)
    if tc - st.freeTick < 4 then return st.free end
    st.freeTick = tc
    st.free = 0
    if not eye then return 0 end
    local head = hitboxPos(p, "head")
    if not head then return 0 end
    local dir = head - eye
    local flat = Vector3.new(dir.X, 0, dir.Z)
    if flat.Magnitude < 0.01 then return 0 end
    local unit = flat.Unit
    local right = Vector3.new(unit.Z, 0, -unit.X)
    local rOpen = clear(eye, head + right * 1.2, p)
    local lOpen = clear(eye, head - right * 1.2, p)
    if rOpen and not lOpen then
        st.free = 1
    elseif lOpen and not rOpen then
        st.free = -1
    end
    return st.free
end

local function pushBad(st, a, tc)
    local b = st.bad
    b[#b + 1] = { a = a, t = tc }
    if #b > 8 then table.remove(b, 1) end
end

local function isBad(st, a, tc, span)
    for _, r in ipairs(st.bad) do
        if tc - r.t < span and math.abs(r.a - a) < 8 then return true end
    end
    return false
end

local function globalPrior(g)
    local s = GR[g]
    if not s then return 0.5 end
    return (s.h + 1) / (s.h + s.m + 2)
end

local function classify(st, tc, animOff)
    if st.clsTick == tc then return end
    st.clsTick = tc
    local v = 0
    if animOff >= 8 then
        v = 1
    elseif animOff <= -8 then
        v = -1
    end
    local h = st.sgn
    h[#h + 1] = v
    if #h > 16 then table.remove(h, 1) end
    st.mag = st.mag * 0.9 + math.abs(animOff) * 0.1
    local n = #h
    if n < 8 then
        st.class = "unknown"
        st.period = nil
        return
    end
    local flips = 0
    for i = 2, n do
        if h[i] ~= h[i - 1] then flips = flips + 1 end
    end
    local per = nil
    for P = 1, 6 do
        local okp = true
        for i = P + 1, n do
            if h[i] ~= h[i - P] then
                okp = false
                break
            end
        end
        if okp then
            per = P
            break
        end
    end
    if per == 1 then
        st.class = "static"
        st.period = nil
    elseif per then
        st.class = "jitter"
        st.period = per
    elseif flips / (n - 1) > 0.35 then
        st.class = "random"
        st.period = nil
    else
        st.class = "unknown"
        st.period = nil
    end
end

local function scoreCandidates(st, p, tc, vis, animOff, an, inf, speed, free, profile, stateKey)
    local list = {}

    local function add(off, reason, base)
        if type(off) ~= "number" then return end
        off = clampN(norm(off), -86, 86)
        for _, c in ipairs(list) do
            if math.abs(c.off - off) < 3 then
                if base > c.score then
                    c.score = base
                    c.reason = reason
                end
                return
            end
        end
        list[#list + 1] = { off = off, reason = reason, score = base }
    end

    local sg = 1
    if math.abs(animOff) >= 10 then
        sg = sgn(animOff)
    elseif free ~= 0 then
        sg = free
    end

    if profile then
        add(sg * 86, "nm86", 90)
        add(-sg * 86, "nm-86", 70)
        add(sg * 58, "nm58", 60)
        add(-sg * 58, "nm-58", 50)
    else
        add(0, "visual", 25)
        add(58, "v+58", 55)
        add(-58, "v-58", 55)
        add(86, "v+86", 40)
        add(-86, "v-86", 40)
        add(animOff, "anim", 62)

        local okL, lbyDeg = pcall(entity.get_player_lby_deg, p)
        if not okL or type(lbyDeg) ~= "number" then lbyDeg = inf.lby end
        if type(lbyDeg) == "number" then
            add(norm(lbyDeg - vis), "lby", 60)
            local okT, twist = pcall(entity.get_player_twist_deg, p)
            if okT and type(twist) == "number" then
                add(norm(lbyDeg + twist - vis), "lby+tw", 65)
                add(norm(lbyDeg - twist - vis), "lby-tw", 65)
            end
        end
        do
            local okX, tw = pcall(entity.get_player_twist_deg, p)
            if okX and type(tw) == "number" and tw == tw then
                if type(speed) == "number" and speed > 1.2 then
                    add(0, "mv0", 94)
                elseif math.abs(tw) >= 7 then
                    add(-tw, "twx", 96)
                elseif math.abs(animOff) < 9 then
                    add(0, "nodes", 80)
                end
            end
        end
        if type(an.goal_feet_yaw) == "number" then add(norm(an.goal_feet_yaw - vis), "feet", 55) end
        if type(an.torso_yaw) == "number" then add(norm(an.torso_yaw - vis), "torso", 50) end

        if free ~= 0 then
            add(free * 58, "free58", 58)
            add(free * 86, "free86", 50)
        end

        add(-animOff, "anim_inv", 35)
        if speed > 20 and inf.velocity ~= nil then
            local okV, sd = pcall(function()
                local dir = yawVec(vis)
                return inf.velocity.X * dir.Z - inf.velocity.Z * dir.X
            end)
            if okV and type(sd) == "number" and math.abs(sd) > 2 then
                add(sgn(sd) * 58, "strafe", 58)
            end
        end

        if st.class == "jitter" and st.period then
            local pr = st.sgn[#st.sgn + 1 - st.period]
            if pr and pr ~= 0 then add(pr * clampN(st.mag, 30, 86), "period", 90) end
        end

        if UI.aggr:get() then
            for _, v in ipairs(SWEEP) do add(v, "sweep", 30) end
        end
    end

    if UI.stateMem:get() then
        local m = st.mem[stateKey]
        if m ~= nil and (st.memN[stateKey] or 0) >= 1 then add(m, "memory", 85) end
    end
    if st.lastHit ~= nil then
        add(st.lastHit, "last_hit", 80)
        add(st.lastHit - 15, "last_hit-15", 55)
        add(st.lastHit + 15, "last_hit+15", 55)
        add(st.lastHit - 30, "last_hit-30", 40)
        add(st.lastHit + 30, "last_hit+30", 40)
    end
    if st.lastMiss ~= nil then
        add(-st.lastMiss, "anti_miss", 60)
        add(-st.lastMiss - 30, "anti_miss-30", 45)
        add(-st.lastMiss + 30, "anti_miss+30", 45)
    end

    if st.jit >= UI.jitLimit:get() then
        local pv = st.par[tc % 2]
        if pv ~= nil then add(pv, "parity", 88) end
    end

    local span = UI.banTime:get() * 64
    local learn = UI.learn:get()
    local rate = UI.learnRate:get() / 50
    local still = UI.lbyPrio:get() and speed < 5
    local moving = speed > 20
    local lbyW = UI.lbyW:get() * 0.5
    local visW = UI.visW:get() * 0.5

    for _, c in ipairs(list) do
        if learn then
            local g = groupOf(c.reason)
            local gp = globalPrior(g)
            local rs = st.rstat[g]
            local rp = gp
            if rs then rp = (rs.h + 4 * gp) / (rs.h + rs.m + 4) end
            c.score = c.score + (rp - 0.5) * 60 * rate
            local sb = st.stat[bucket(c.off)]
            if sb then
                local pb = (sb.h + 2 * rp) / (sb.h + sb.m + 2)
                c.score = c.score + (pb - 0.5) * 60 * rate
            end
        end
        if isBad(st, c.off, tc, span) then c.score = c.score - 70 end
        if still and string.find(c.reason, "lby", 1, true) then c.score = c.score + lbyW end
        if moving and (c.reason == "visual" or c.reason == "anim" or c.reason == "feet") then
            c.score = c.score + visW
        end
    end

    table.sort(list, function(a, b) return a.score > b.score end)
    return list
end

local V5_FAMILY = {
    lby = "lby", ["lby+tw"] = "lby", ["lby-tw"] = "lby", lbywin = "lby",
    anim = "anim", feet = "anim", torso = "anim", anim_inv = "inv",
    memory = "hist", last_hit = "hist", ["last_hit-15"] = "hist", ["last_hit+15"] = "hist",
    ["last_hit-30"] = "hist", ["last_hit+30"] = "hist", lock = "hist",
    period = "pat", parity = "pat", mk = "pat",
    strafe = "vel", vel = "vel",
    free58 = "free", free86 = "free",
    spin0 = "spin", flick = "spin",
}

local function v5Family(r)
    return V5_FAMILY[r] or r
end

local function v5State(st)
    local V = st.v5
    if not V then
        V = {
            seq = {}, trans = {}, trackTick = -1,
            lbyVal = nil, lbyAt = nil, lbyGap = 1.1, lbyWin = false,
            lastVis = nil, dVis = 0, spinAcc = 0, spin = false, flickAt = -100,
            sideVel = 0, acc = 0, lastSd = nil,
            lock = nil, lockN = 0, lockLast = nil, hitStreak = 0, hitAt = -100,
            missByReason = {}, memT = {}, air = false, tag = "-",
            pitchHist = {}, pitchBad = false, pitchNow = nil,
            pitchStat = { [1] = { h = 0, m = 0 }, [2] = { h = 0, m = 0 } },
        }
        st.v5 = V
    end
    return V
end

local function v5Sign(a)
    if a >= 8 then return 1 end
    if a <= -8 then return -1 end
    return 0
end

local function v5Learn(V)
    local seq = V.seq
    local n = #seq
    if n < 3 then return end
    local key = (seq[n - 2] + 1) * 3 + (seq[n - 1] + 1)
    local row = V.trans[key]
    if not row then
        row = { 0, 0, 0 }
        V.trans[key] = row
    end
    local idx = seq[n] + 2
    row[idx] = row[idx] + 1
    if row[1] + row[2] + row[3] > 40 then
        row[1] = row[1] * 0.5
        row[2] = row[2] * 0.5
        row[3] = row[3] * 0.5
    end
end

local function v5Predict(V)
    local seq = V.seq
    local n = #seq
    if n < 3 then return nil, 0 end
    local key = (seq[n - 1] + 1) * 3 + (seq[n] + 1)
    local row = V.trans[key]
    if not row then return nil, 0 end
    local total = row[1] + row[2] + row[3]
    if total < 4 then return nil, 0 end
    local best = 1
    for i = 2, 3 do
        if row[i] > row[best] then best = i end
    end
    return best - 2, row[best] / total
end

local function v5Track(st, p, inf, tc, now, vis, animOff, speed, stateKey)
    local V = v5State(st)
    if V.trackTick == tc then return V end
    V.trackTick = tc

    local seq = V.seq
    seq[#seq + 1] = v5Sign(animOff)
    if #seq > 48 then table.remove(seq, 1) end
    v5Learn(V)

    if V.lastVis ~= nil then
        local d = norm(vis - V.lastVis)
        V.dVis = d
        if math.abs(d) > 110 then V.flickAt = tc end
        local push = 0
        if math.abs(d) > 12 then push = d end
        V.spinAcc = V.spinAcc * 0.85 + push
        V.spin = math.abs(V.spinAcc) > 120
    end
    V.lastVis = vis

    local okL, lby = pcall(entity.get_player_lby_deg, p)
    if okL and type(lby) == "number" then
        if speed < 5 then
            if V.lbyVal ~= nil and angDist(lby, V.lbyVal) > 1 then
                if V.lbyAt then
                    local gap = now - V.lbyAt
                    if gap > 0.5 and gap < 2 then
                        V.lbyGap = V.lbyGap * 0.7 + gap * 0.3
                    end
                end
                V.lbyAt = now
            end
        else
            V.lbyAt = nil
        end
        V.lbyVal = lby
    end
    V.lbyWin = false
    if speed < 5 and V.lbyAt then
        local phase = (now - V.lbyAt) % V.lbyGap
        if phase < 0.12 or phase > V.lbyGap - 0.06 then
            V.lbyWin = true
        end
    end

    local okV, sd = pcall(function()
        local dir = yawVec(vis)
        return inf.velocity.X * dir.Z - inf.velocity.Z * dir.X
    end)
    if okV and type(sd) == "number" then
        if V.lastSd ~= nil then
            V.acc = V.acc * 0.6 + (sd - V.lastSd) * 0.4
        end
        V.lastSd = sd
        V.sideVel = sd
    end

    local decay = UI.v5Decay:get()
    for k, t in pairs(V.memT) do
        if now - t > decay then
            st.mem[k] = nil
            st.memN[k] = 0
            V.memT[k] = nil
        end
    end

    local sk = string.lower(tostring(stateKey))
    V.air = string.find(sk, "jump", 1, true) ~= nil
        or string.find(sk, "air", 1, true) ~= nil
        or string.find(sk, "fall", 1, true) ~= nil
    return V
end

local function v5Enhance(list, st, p, tc, now, vis, animOff, inf, speed, stateKey, profile)
    if profile then return list end
    local V = v5State(st)
    local span = UI.banTime:get() * 64
    local learn = UI.learn:get()
    local rate = UI.learnRate:get() / 50

    local function adjust(c)
        if learn then
            local g = groupOf(c.reason)
            local gp = globalPrior(g)
            local rs = st.rstat[g]
            local rp = gp
            if rs then rp = (rs.h + 4 * gp) / (rs.h + rs.m + 4) end
            c.score = c.score + (rp - 0.5) * 60 * rate
            local sb = st.stat[bucket(c.off)]
            if sb then
                local pb = (sb.h + 2 * rp) / (sb.h + sb.m + 2)
                c.score = c.score + (pb - 0.5) * 60 * rate
            end
        end
        if isBad(st, c.off, tc, span) then c.score = c.score - 70 end
    end

    local function add(off, reason, base)
        if type(off) ~= "number" then return end
        off = clampN(norm(off), -86, 86)
        local c = { off = off, reason = reason, score = base, sup = 0 }
        adjust(c)
        for _, e in ipairs(list) do
            if math.abs(e.off - off) < 3 then
                if c.score > e.score then
                    e.score = c.score
                    e.reason = reason
                end
                return
            end
        end
        list[#list + 1] = c
    end

    if UI.v5Lock:get() and V.lock ~= nil and V.lockN >= 2 then
        add(V.lock, "lock", 105)
    end

    if UI.v5Markov:get() then
        local sg, pr = v5Predict(V)
        if sg ~= nil and sg ~= 0 and pr >= 0.55 then
            add(sg * clampN(st.mag, 30, 86), "mk", 60 + pr * 40)
        end
    end

    if UI.v5Lby:get() and V.lbyWin and V.lbyVal ~= nil then
        add(norm(V.lbyVal - vis), "lbywin", 96)
    end

    if UI.v5Vel:get() and speed > 20 and math.abs(V.acc) > 3 then
        add(sgn(V.acc) * 58, "vel", 64)
    end

    if UI.v5Spin:get() then
        if V.spin then
            add(0, "spin0", 70)
        end
        if tc - V.flickAt < 6 then
            add(animOff, "flick", 75)
        end
    end

    if st.miss >= 3 then
        local step = UI.v5Step:get()
        local shift = (st.miss * 37) % step
        local a = -86 + shift
        while a <= 86 do
            add(a, "v5sweep", 40)
            a = a + step
        end
    end

    if UI.v5Vote:get() then
        for i = 1, #list do
            local a = list[i]
            a.sup = 0
            for j = 1, #list do
                if i ~= j then
                    local b = list[j]
                    if angDist(a.off, b.off) < 10 and v5Family(a.reason) ~= v5Family(b.reason) then
                        a.sup = a.sup + 1
                    end
                end
            end
            a.score = a.score + 5 * math.min(a.sup, 3)
        end
    end

    if V.air then
        for _, c in ipairs(list) do
            local f = v5Family(c.reason)
            if f == "lby" then
                c.score = c.score - 15
            elseif f == "anim" then
                c.score = c.score + 10
            end
        end
    end

    table.sort(list, function(a, b) return a.score > b.score end)
    local top = list[1]
    if top then
        V.tag = tostring(top.reason) .. "/" .. tostring(top.sup or 0)
    end
    return list
end

local function v5Ladder(st, baim, safe, pitch, conf, tc)
    local V = v5State(st)
    local m = st.miss
    if UI.v5Peek:get() and K.peekFresh(st, tc) then
        safe = true
    end
    if V.spin or (tc - V.flickAt < 6) then
        baim = true
        safe = true
    end
    if m >= 1 and conf < 55 then safe = true end
    if m >= 2 then baim = true end
    if m >= 3 then
        safe = true
        if pitch == nil then pitch = ({ -89, 89 })[(m % 2) + 1] end
    end
    if m >= 5 then
        baim = true
        safe = true
        pitch = 0
    end
    if UI.v5Lock:get() and V.lock ~= nil and V.lockN >= 2 and m == 0 and conf >= 70 and not st.smart and not V.spin then
        baim = false
        safe = false
    end
    return baim, safe, pitch
end

K.pitchScan = function(V, ep)
    if type(ep) ~= "number" then
        V.pitchBad = false
        return
    end
    local h = V.pitchHist
    h[#h + 1] = ep
    if #h > 8 then table.remove(h, 1) end
    local swing = 0
    for i = 2, #h do
        local d = math.abs(h[i] - h[i - 1])
        if d > swing then swing = d end
    end
    V.pitchBad = math.abs(ep) > 89.5 or swing > 60
end

K.pitchPick = function(V)
    local a = V.pitchStat[1]
    local b = V.pitchStat[2]
    local ra = (a.h + 1) / (a.h + a.m + 2)
    local rb = (b.h + 1) / (b.h + b.m + 2)
    if rb > ra then return 89 end
    return -89
end

K.pitchLearn = function(V, hit)
    local idx = nil
    if V.pitchNow == -89 then
        idx = 1
    elseif V.pitchNow == 89 then
        idx = 2
    end
    if not idx then return end
    local s = V.pitchStat[idx]
    if hit then s.h = s.h + 1 else s.m = s.m + 1 end
end

K.hbFallback = function(st, p, profile)
    local want = UI.v5On:get() and UI.v5Hb:get() and not profile and st.miss >= 3
    if want and not st.hbFb then
        st.hbFb = true
        pcall(plist.set, p, "Override hitboxes", { "chest", "pelvis" })
    elseif not want and st.hbFb then
        st.hbFb = false
        pcall(plist.set, p, "Override hitboxes", { "head", "chest", "pelvis" })
    end
end

K.lodSkip = function(p, eye, tc, fh)
    if fh or not eye or not UI.v5Lod:get() then return false end
    local pos = entity.get_player_position(p)
    if not pos then return false end
    if (pos - eye).Magnitude <= UI.v5LodDist:get() then return false end
    local t = rage.get_target()
    if t and t.player == p then return false end
    return (tc + (entity.get_player_slot(p) or 0)) % 2 ~= 0
end

K.v5Hit = function(st, off, state)
    if not UI.v5On:get() then return end
    local V = v5State(st)
    local now = globals.curtime()
    V.hitAt = now
    V.hitStreak = V.hitStreak + 1
    K.pitchLearn(V, true)
    if off ~= nil then
        if V.lockLast ~= nil and angDist(V.lockLast, off) < 7 then
            V.lockN = V.lockN + 1
        else
            V.lockN = 1
        end
        V.lockLast = off
        V.lock = off
        V.memT[state or "Stand"] = now
    end
end

K.v5Miss = function(st, e)
    if not UI.v5On:get() then return end
    local V = v5State(st)
    local r = (e and e.reason) or "resolver"
    V.missByReason[r] = (V.missByReason[r] or 0) + 1
    if r == "resolver" then
        V.hitStreak = 0
        V.lockN = 0
        V.lock = nil
        K.pitchLearn(V, false)
    end
end

K.v5Round = function(st)
    st.hbFb = nil
    local V = st.v5
    if not V then return end
    V.lock = nil
    V.lockN = 0
    V.lockLast = nil
    V.hitStreak = 0
    V.lbyAt = nil
    V.lbyVal = nil
    V.flickAt = -100
    V.spinAcc = 0
    V.spin = false
    V.lastVis = nil
    V.lastSd = nil
    V.memT = {}
    V.peekAt = nil
    V.seen = false
    V.pitchHist = {}
    V.pitchBad = false
    V.pitchNow = nil
end

K.autoSaveAt = nil
K.autoSaveTick = function(now)
    if not UI.autoSave:get() then
        K.autoSaveAt = nil
        return
    end
    if not K.autoSaveAt then
        K.autoSaveAt = now
        return
    end
    if now - K.autoSaveAt < UI.autoSaveInt:get() then return end
    K.autoSaveAt = now
    pcall(saveCfg)
end

K.selfTest = function()
    local need = {
        { "rage", rage, { "shift_ticks", "get_target", "get_damage", "override_min_damage", "override_hitchance", "is_double_tap_charged", "reset" } },
        { "aa", aa, { "override_yaw", "override_pitch", "override_inverter", "override_desync_limits", "unchoke", "reset", "get_info" } },
        { "plist", plist, { "set", "reset_all" } },
        { "entity", entity, { "get_enemies", "get_anim_state", "get_info", "get_player_position", "get_player_hitbox_position", "get_local_player" } },
        { "trace", trace, { "line" } },
        { "client", client, { "set_event_callback", "eye_position", "log" } },
        { "globals", globals, { "tickcount", "curtime", "realtime" } },
    }
    local missing = {}
    for _, grp in ipairs(need) do
        for _, fname in ipairs(grp[3]) do
            if type(grp[2]) ~= "table" or grp[2][fname] == nil then
                missing[#missing + 1] = grp[1] .. "." .. fname
            end
        end
    end
    if #missing > 0 then
        print("[gpt.win] missing API: " .. table.concat(missing, ", "))
    else
        print("[gpt.win] self-test ok")
    end
    return missing
end

------------------------------------------------------------------------
-- v12: body-aim by HP, per-hitbox profile, hitbox pruning, zeus, target selection, visuals
------------------------------------------------------------------------
K.v12 = {
    bm = { on = false, tick = -100, forced = {} },
    pf = { on = false, tick = -100 },
    pr = { on = false, key = "", tick = -100, set = -1000 },
    ts = { mode = "Menu" },
    hm = { t = -10, lines = nil },
    dn = { list = {}, texts = {} },
    sc = { lines = nil },
}

-- 1) принудительный body aim, когда у врага мало HP
K.v12Bm = function(tc)
    local B = K.v12.bm
    if not UI.v12Bm:get() then
        if B.on then
            B.on = false
            for _, p in pairs(B.forced) do pcall(plist.set, p, "Force body aim", false) end
            B.forced = {}
        end
        return
    end
    B.on = true
    if tc - B.tick < 4 then return end
    B.tick = tc
    local lim = UI.v12BmHp:get()
    for _, p in ipairs(getEnemies()) do
        if alive(p) then
            local slot = entity.get_player_slot(p) or p
            local want = (entity.get_player_health(p) or 100) <= lim
            if want ~= (B.forced[slot] ~= nil) then
                pcall(plist.set, p, "Force body aim", want)
                B.forced[slot] = want and p or nil
            end
        end
    end
end

-- 2) отдельный min damage на каждую часть тела
K.v12Profile = function(tc)
    local P = K.v12.pf
    if not UI.v12Prof:get() then
        if P.on then
            P.on = false
            pcall(rage.reset)
            RG.md = nil
            RG.hc = nil
        end
        return
    end
    P.on = true
    if tc - P.tick < 32 then return end
    P.tick = tc
    local limbs = UI.v12PLimbs:get()
    pcall(rage.override_hitbox_min_damage, "head", UI.v12PHead:get())
    pcall(rage.override_hitbox_min_damage, "chest", UI.v12PChest:get())
    pcall(rage.override_hitbox_min_damage, "pelvis", UI.v12PPelvis:get())
    pcall(rage.override_hitbox_min_damage, "arms", limbs)
    pcall(rage.override_hitbox_min_damage, "legs", limbs)
end

-- 3) убираем хитбоксы, по которым реальный урон по текущей цели ниже порога
K.v12Prune = function(tc, eye)
    local X = K.v12.pr
    if not UI.v12Prune:get() then
        if X.on then
            X.on = false
            X.key = ""
            pcall(rage.reset)
            RG.md = nil
            RG.hc = nil
        end
        return
    end
    X.on = true
    if tc - X.tick < 8 or not eye then return end
    X.tick = tc
    local t = rage.get_target()
    if not t or not t.player or not alive(t.player) then return end
    local keep = {}
    local best, bestD = "chest", -1
    for _, part in ipairs({ "head", "chest", "pelvis" }) do
        local d = dmgTo(eye, t.player, part)
        if d > bestD then
            best = part
            bestD = d
        end
        if d >= UI.v12PruneMin:get() then keep[#keep + 1] = part end
    end
    if #keep == 0 then keep[1] = best end
    local key = table.concat(keep, ",")
    if key ~= X.key or tc - X.set > 32 then
        X.key = key
        X.set = tc
        pcall(rage.override_hitboxes, keep)
    end
end

-- 4) режим выбора цели
K.v12Target = function()
    local S2 = K.v12.ts
    local mode = UI.v12Tsel:get()
    if mode == S2.mode then return end
    S2.mode = mode
    if mode == "Menu" then
        pcall(rage.reset)
        RG.md = nil
        RG.hc = nil
        K.v12.pf.tick = -100
        K.v12.pr.set = -1000
    else
        pcall(rage.override_target_selection, mode)
    end
end

K.v12Tick = function(tc, eye)
    safe("v12bm", K.v12Bm, tc)
    safe("v12pf", K.v12Profile, tc)
    safe("v12pr", K.v12Prune, tc, eye)
    safe("v12ts", K.v12Target)
end

-- 5) Zeus: стреляем только вплотную, иначе блокируем выстрел
K.v12Zeus = function(eye)
    if not UI.v12Zeus:get() or not eye then return nil end
    local w = weapon.get_active()
    if not w then return nil end
    local nm = string.lower(tostring(w.name or "") .. " " .. tostring(w.id or ""))
    if not (string.find(nm, "zeus", 1, true) or string.find(nm, "taser", 1, true)) then return nil end
    local t = rage.get_target()
    if not t or not t.player then return nil end
    local pos = entity.get_player_position(t.player)
    if not pos then return nil end
    if (pos - eye).Magnitude > UI.v12ZRange:get() then
        return { md = 101, hc = UI.v12ZHc:get() }
    end
    return { md = UI.v12ZMd:get(), hc = UI.v12ZHc:get() }
end

------------------------------------------------------------------------
-- v12 visuals
------------------------------------------------------------------------
K.v12Hit = function(e)
    if not e then return end
    local now = globals.curtime()
    K.v12.hm.t = now
    if UI.v12Dn:get() then
        local who = e.player or e.target
        local pos = who ~= nil and entity.get_player_hitbox_position(who, e.hitbox or "chest") or nil
        if pos then
            local L = K.v12.dn.list
            L[#L + 1] = { pos = pos, t = now, dmg = tonumber(e.damage) or 0 }
            if #L > 6 then table.remove(L, 1) end
        end
    end
end

K.v12Lines = function(n)
    local out = {}
    for i = 1, n do
        local l = Drawing.new("Line")
        l.Thickness = 2
        l.Color = Color3.fromRGB(255, 255, 255)
        l.Visible = false
        out[i] = l
    end
    return out
end

K.v12Paint = function()
    local V = K.v12
    local sw2, sh2 = render.screen_size()
    local cx, cy = sw2 / 2, sh2 / 2
    local now = globals.curtime()

    -- hitmarker
    if UI.v12Hm:get() then
        if not V.hm.lines then V.hm.lines = K.v12Lines(4) end
        local age = now - V.hm.t
        local show = age >= 0 and age < 0.35
        local a = show and (1 - age / 0.35) or 0
        local dirs = { { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }
        for i, l in ipairs(V.hm.lines) do
            l.Visible = show
            if show then
                local d = dirs[i]
                l.From = Vector2.new(cx + d[1] * 4, cy + d[2] * 4)
                l.To = Vector2.new(cx + d[1] * 11, cy + d[2] * 11)
                l.Transparency = a
            end
        end
    elseif V.hm.lines then
        for _, l in ipairs(V.hm.lines) do l.Visible = false end
    end

    -- damage numbers
    local L = V.dn.list
    for i = #L, 1, -1 do
        if now - L[i].t > 1.2 then table.remove(L, i) end
    end
    for i = 1, 6 do
        local t = V.dn.texts[i]
        if not t then
            t = Drawing.new("Text")
            t.Size = 15
            t.Center = true
            t.Outline = true
            t.OutlineColor = Color3.fromRGB(0, 0, 0)
            t.Visible = false
            V.dn.texts[i] = t
        end
        local d = UI.v12Dn:get() and L[i] or nil
        if d then
            local age = now - d.t
            local x, y, on = render.world_to_screen(d.pos + Vector3.new(0, age * 2.0, 0))
            if on then
                t.Text = "-" .. tostring(math.floor(d.dmg + 0.5))
                t.Position = Vector2.new(x, y)
                t.Color = d.dmg >= 90 and Color3.fromRGB(255, 90, 100) or Color3.fromRGB(255, 255, 255)
                t.Transparency = 1 - age / 1.2
                t.Visible = true
            else
                t.Visible = false
            end
        else
            t.Visible = false
        end
    end

    -- scope lines
    local scoped = false
    if UI.v12Sc:get() then
        local w = weapon.get_active()
        scoped = w ~= nil and w.is_scoped == true
    end
    if scoped then
        if not V.sc.lines then V.sc.lines = K.v12Lines(4) end
        local len, gap = UI.v12ScLen:get(), UI.v12ScGap:get()
        local seg = {
            { cx - gap - len, cy, cx - gap, cy }, { cx + gap, cy, cx + gap + len, cy },
            { cx, cy - gap - len, cx, cy - gap }, { cx, cy + gap, cx, cy + gap + len },
        }
        for i, l in ipairs(V.sc.lines) do
            l.From = Vector2.new(seg[i][1], seg[i][2])
            l.To = Vector2.new(seg[i][3], seg[i][4])
            l.Visible = true
        end
    elseif V.sc.lines then
        for _, l in ipairs(V.sc.lines) do l.Visible = false end
    end
end

K.v12Shutdown = function()
    for _, p in pairs(K.v12.bm.forced) do pcall(plist.set, p, "Force body aim", false) end
    for _, set in ipairs({ K.v12.hm.lines, K.v12.sc.lines, K.v12.dn.texts }) do
        for _, d in pairs(set or {}) do pcall(function() d:Remove() end) end
    end
end

------------------------------------------------------------------------
-- Resolver v9: предсказатель по фазе тика + commit-режим для random AA
------------------------------------------------------------------------
K.r9State = function(st)
    local W = st.v9
    if not W then
        W = { ph = {}, phN = {}, signs = {}, prev = nil, dup = 0, mag = 58, cmtSide = 1, fresh = false, lastTc = -1 }
        for P = 2, 6 do
            W.ph[P] = {}
            W.phN[P] = {}
            for i = 1, P do
                W.ph[P][i] = 0
                W.phN[P][i] = 0
            end
        end
        st.v9 = W
    end
    return W
end

K.r9Sign = function(v)
    if v >= 6 then return 1 end
    if v <= -6 then return -1 end
    return 0
end

-- true, если кадр новый (fake lag врага шлёт повторы одного и того же состояния)
K.r9Track = function(W, vis, feet, animOff, tc)
    if W.lastTc == tc then return W.fresh end
    W.lastTc = tc
    local pr = W.prev
    local same = UI.r9Fresh:get() and pr ~= nil and pr[1] == vis and pr[2] == feet and pr[3] == animOff
    W.prev = { vis, feet, animOff }
    if same then W.dup = W.dup + 1 else W.dup = 0 end
    W.fresh = not (same and (W.dup % 16) ~= 0)
    if not W.fresh then return false end

    local s = K.r9Sign(animOff)
    local a = math.abs(animOff)
    if a >= 8 then W.mag = W.mag * 0.85 + a * 0.15 end
    for P = 2, 6 do
        local slot = tc % P + 1
        local n = W.phN[P][slot]
        if n == 0 then W.ph[P][slot] = s else W.ph[P][slot] = W.ph[P][slot] + (s - W.ph[P][slot]) * 0.3 end
        W.phN[P][slot] = n + 1
    end
    local sg = W.signs
    sg[#sg + 1] = s
    if #sg > 24 then table.remove(sg, 1) end
    return true
end

-- лучший период P, у которого все остатки tc % P стабильно дают один знак
K.r9Phase = function(W, tc, k)
    local bestP, bestC = nil, 0
    for P = 2, 6 do
        local sum, used = 0, 0
        for i = 1, P do
            if W.phN[P][i] >= 2 then
                sum = sum + math.abs(W.ph[P][i])
                used = used + 1
            end
        end
        if used == P and sum / P > bestC + 0.001 then
            bestC = sum / P
            bestP = P
        end
    end
    if not bestP or bestC < 0.7 then return 0, bestC end
    local v = W.ph[bestP][(tc + k) % bestP + 1]
    if v > 0.2 then return 1, bestC end
    if v < -0.2 then return -1, bestC end
    return 0, bestC
end

K.r9FlipRate = function(W)
    local sg = W.signs
    local n = #sg
    if n < 12 then return 0 end
    local f = 0
    for i = 2, n do
        if sg[i] ~= sg[i - 1] then f = f + 1 end
    end
    return f / (n - 1)
end

K.r9Lat = function()
    local ok, l = pcall(client.latency)
    local ti = globals.tickinterval()
    if not ok or type(l) ~= "number" or type(ti) ~= "number" or ti <= 0 then return 3 end
    return math.max(1, math.min(16, math.floor(l / ti + 0.5) + 1))
end

K.r9Enhance = function(list, st, p, tc, now, vis, animOff, inf, speed, stateKey, profile)
    if profile or not UI.r9On:get() then return list end
    local an = st.anNow
    local feet = an and an.goal_feet_yaw or nil
    local W = K.r9State(st)
    local fresh = K.r9Track(W, vis, feet, animOff, tc)
    local w = UI.r9Weight:get() / 100
    local mag = math.max(30, math.min(86, W.mag))
    local added = false

    local ps, pc = 0, 0
    if UI.r9Phase:get() then
        ps, pc = K.r9Phase(W, tc, K.r9Lat())
        if ps ~= 0 then
            K.r8Add(list, st, tc, ps * mag, "phs", 80 + 20 * pc, w)
            added = true
        end
    end

    -- random AA: бессмысленно прыгать между углами, держим одну сторону
    if UI.r9Commit:get() and not added and K.r9FlipRate(W) > 0.4 and pc < 0.7 then
        local best, bv = W.cmtSide, -1
        for _, sd in ipairs({ W.cmtSide, -W.cmtSide }) do
            local s2 = st.stat[bucket(sd * mag)]
            local v = ((s2 and s2.h or 0) + 1) / ((s2 and (s2.h + s2.m) or 0) + 2)
            if v > bv + 0.02 then
                bv = v
                best = sd
            end
        end
        W.cmtSide = best
        K.r8Add(list, st, tc, best * mag, "cmt", 160, w)
    end

    table.sort(list, function(a, b) return a.score > b.score end)
    return list
end

------------------------------------------------------------------------
-- v13: ESP, radar, arrows, shot lines, timeline, movement, adaptive AA, config share
------------------------------------------------------------------------
K.v13 = {
    esp = {}, rad = { dots = {} }, arr = { lines = {} }, sl = { list = {}, lines = {} },
    tl = { list = {}, sq = {}, bg = nil }, walk = { saved = nil, on = false },
    ai = { arm = nil, armT = 0, dmg = 0, hp = nil, stats = {}, names = nil, on = false },
}

K.v13Cam = function()
    local ok, cam = pcall(function() return workspace.CurrentCamera end)
    if ok and cam ~= nil then return cam end
    return nil
end

-- вектор врага в пространстве камеры: x вправо, z вперёд
K.v13CamRel = function(rel)
    local cam = K.v13Cam()
    if cam then
        local ok, v = pcall(function() return cam.CFrame:VectorToObjectSpace(rel) end)
        if ok and v ~= nil then return v.X, -v.Z end
    end
    local okA, pitch, yaw = pcall(client.get_camera_angles_deg)
    if okA and type(yaw) == "number" then
        local f = yawVec(yaw)
        local r = yawVec(yaw + 90)
        return rel:Dot(r), rel:Dot(f)
    end
    return rel.X, rel.Z
end

K.v13Sq = function(filled, thick)
    local s = Drawing.new("Square")
    s.Filled = filled
    s.Thickness = thick or 1
    s.Visible = false
    return s
end

K.v13Tx = function(size)
    local t = Drawing.new("Text")
    t.Size = size or 12
    t.Center = true
    t.Outline = true
    t.OutlineColor = Color3.fromRGB(0, 0, 0)
    t.Visible = false
    return t
end

------------------------------------------------------------------------
-- ESP
------------------------------------------------------------------------
K.v13EspObj = function(slot)
    local E = K.v13.esp[slot]
    if not E then
        E = {
            shadow = K.v13Sq(false, 3), box = K.v13Sq(false, 1), hpBg = K.v13Sq(true), hp = K.v13Sq(true),
            name = K.v13Tx(13), wpn = K.v13Tx(11), dist = K.v13Tx(11), res = K.v13Tx(11),
        }
        E.shadow.Color = Color3.fromRGB(0, 0, 0)
        E.shadow.Transparency = 0.5
        E.hpBg.Color = Color3.fromRGB(0, 0, 0)
        E.hpBg.Transparency = 0.6
        K.v13.esp[slot] = E
    end
    return E
end

K.v13EspHide = function(E)
    for _, d in pairs(E) do d.Visible = false end
end

K.v13Esp = function(eye)
    local V = K.v13.esp
    for _, E in pairs(V) do K.v13EspHide(E) end
    if not UI.v13Esp:get() then return end
    local me = lp()
    if not alive(me) then return end
    local maxD = UI.v13EMax:get()
    local myPos = entity.get_player_position(me)

    for _, p in ipairs(getEnemies()) do
        if alive(p) then
            local pos = entity.get_player_position(p)
            local head = entity.get_player_hitbox_position(p, "head")
            if pos and head and myPos and (pos - myPos).Magnitude <= maxD then
                local x1, y1, on1 = render.world_to_screen(head + Vector3.new(0, 0.9, 0))
                local x2, y2, on2 = render.world_to_screen(pos - Vector3.new(0, 2.9, 0))
                if on1 and on2 then
                    local slot = entity.get_player_slot(p) or p
                    local E = K.v13EspObj(slot)
                    local h = math.max(8, y2 - y1)
                    local w = h * 0.5
                    local cx = (x1 + x2) / 2
                    local left, top = cx - w / 2, y1
                    local inf = entity.get_info(p) or {}
                    local visible = eye ~= nil and clear(eye, head, p)
                    local col = visible and Color3.fromRGB(255, 90, 100) or Color3.fromRGB(255, 255, 255)
                    if T.who == p then col = Color3.fromRGB(255, 200, 60) end

                    if UI.v13EBox:get() then
                        E.shadow.Position = Vector2.new(left, top)
                        E.shadow.Size = Vector2.new(w, h)
                        E.shadow.Visible = true
                        E.box.Position = Vector2.new(left, top)
                        E.box.Size = Vector2.new(w, h)
                        E.box.Color = col
                        E.box.Visible = true
                    end
                    if UI.v13EHp:get() then
                        local hp = clampN((inf.health or entity.get_player_health(p) or 100) / 100, 0, 1)
                        E.hpBg.Position = Vector2.new(left - 6, top - 1)
                        E.hpBg.Size = Vector2.new(4, h + 2)
                        E.hpBg.Visible = true
                        E.hp.Position = Vector2.new(left - 5, top + h * (1 - hp))
                        E.hp.Size = Vector2.new(2, h * hp)
                        E.hp.Color = Color3.fromRGB(math.floor(255 * (1 - hp)), math.floor(255 * hp), 60)
                        E.hp.Visible = true
                    end
                    local ty = top - 15
                    if UI.v13EName:get() then
                        E.name.Text = tostring(inf.name or slot)
                        E.name.Position = Vector2.new(cx, ty)
                        E.name.Color = col
                        E.name.Visible = true
                    end
                    local by = top + h + 2
                    if UI.v13EWpn:get() then
                        E.wpn.Text = tostring(inf.weapon_name or "")
                        E.wpn.Position = Vector2.new(cx, by)
                        E.wpn.Color = Color3.fromRGB(210, 210, 210)
                        E.wpn.Visible = true
                        by = by + 12
                    end
                    if UI.v13EDist:get() then
                        E.dist.Text = string.format("%d st", math.floor((pos - myPos).Magnitude + 0.5))
                        E.dist.Position = Vector2.new(cx, by)
                        E.dist.Color = Color3.fromRGB(170, 170, 170)
                        E.dist.Visible = true
                        by = by + 12
                    end
                    if UI.v13ERes:get() then
                        local st = R[slot]
                        if st then
                            E.res.Text = string.format("%s %+d %d%%", tostring(st.class or "?"),
                                math.floor((st.lastOff or 0) + 0.5), math.floor((st.conf or 0) + 0.5))
                            E.res.Position = Vector2.new(cx, by)
                            E.res.Color = (st.conf or 0) >= 60 and Color3.fromRGB(120, 255, 150) or Color3.fromRGB(255, 130, 130)
                            E.res.Visible = true
                        end
                    end
                end
            end
        end
    end
end

------------------------------------------------------------------------
-- radar + off-screen arrows
------------------------------------------------------------------------
K.v13Radar = function()
    local R2 = K.v13.rad
    if not R2.bg then
        R2.bg = K.v13Sq(true)
        R2.bg.Color = Color3.fromRGB(15, 15, 20)
        R2.bg.Transparency = 0.55
        R2.me = Drawing.new("Circle")
        R2.me.Radius = 3
        R2.me.Filled = true
        R2.me.Color = Color3.fromRGB(255, 105, 180)
        R2.me.Visible = false
    end
    for _, d in ipairs(R2.dots) do d.Visible = false end
    local me = lp()
    if not UI.v13Rad:get() or not alive(me) then
        R2.bg.Visible = false
        R2.me.Visible = false
        return
    end
    local size = UI.v13RadSize:get()
    local range = UI.v13RadRange:get()
    local x0, y0 = sw - size - 20, 20
    local cx, cy = x0 + size / 2, y0 + size / 2
    R2.bg.Position = Vector2.new(x0, y0)
    R2.bg.Size = Vector2.new(size, size)
    R2.bg.Visible = true
    R2.me.Position = Vector2.new(cx, cy)
    R2.me.Visible = true
    local myPos = entity.get_player_position(me)
    if not myPos then return end
    local i = 0
    for _, p in ipairs(getEnemies()) do
        local pos = alive(p) and entity.get_player_position(p) or nil
        if pos then
            local rx, rf = K.v13CamRel(pos - myPos)
            local scale = (size / 2 - 4) / range
            local dx = clampN(rx * scale, -size / 2 + 4, size / 2 - 4)
            local dy = clampN(-rf * scale, -size / 2 + 4, size / 2 - 4)
            i = i + 1
            local d = R2.dots[i]
            if not d then
                d = Drawing.new("Circle")
                d.Radius = 3
                d.Filled = true
                d.Visible = false
                R2.dots[i] = d
            end
            d.Position = Vector2.new(cx + dx, cy + dy)
            d.Color = (T.who == p) and Color3.fromRGB(255, 200, 60) or Color3.fromRGB(255, 90, 100)
            d.Visible = true
        end
    end
end

K.v13Arrows = function()
    local A2 = K.v13.arr
    for _, l in ipairs(A2.lines) do l.Visible = false end
    local me = lp()
    if not UI.v13Arrow:get() or not alive(me) then return end
    local myPos = entity.get_player_position(me)
    if not myPos then return end
    local cx, cy = sw / 2, sh / 2
    local radius = UI.v13ArrowR:get()
    local n = 0
    for _, p in ipairs(getEnemies()) do
        local pos = alive(p) and entity.get_player_position(p) or nil
        if pos then
            local _, _, on = render.world_to_screen(pos)
            if not on then
                local rx, rf = K.v13CamRel(pos - myPos)
                local ang = math.atan2(rx, rf)
                local px, py = cx + math.sin(ang) * radius, cy - math.cos(ang) * radius
                for k = 1, 2 do
                    n = n + 1
                    local l = A2.lines[n]
                    if not l then
                        l = Drawing.new("Line")
                        l.Thickness = 2
                        l.Visible = false
                        A2.lines[n] = l
                    end
                    local side = (k == 1) and 0.45 or -0.45
                    l.From = Vector2.new(px, py)
                    l.To = Vector2.new(px - math.sin(ang + side) * 14, py + math.cos(ang + side) * 14)
                    l.Color = (T.who == p) and Color3.fromRGB(255, 200, 60) or Color3.fromRGB(255, 90, 100)
                    l.Visible = true
                end
            end
        end
    end
end

------------------------------------------------------------------------
-- shot lines + shot timeline
------------------------------------------------------------------------
K.v13Fire = function(e)
    if not e or not UI.v13Lines:get() then return end
    local who = e.player or e.target
    local pos = who ~= nil and entity.get_player_hitbox_position(who, e.hitbox or "chest") or nil
    if not pos then return end
    local L = K.v13.sl.list
    L[#L + 1] = { to = pos, t = globals.curtime() }
    if #L > 6 then table.remove(L, 1) end
end

K.v13Result = function(kind)
    local L = K.v13.tl.list
    L[#L + 1] = kind
    if #L > 30 then table.remove(L, 1) end
end

K.v13Lines = function()
    local S2 = K.v13.sl
    local L = S2.list
    local now = globals.curtime()
    local life = UI.v13LineT:get()
    for i = #L, 1, -1 do
        if now - L[i].t > life then table.remove(L, i) end
    end
    for i = 1, 6 do
        local l = S2.lines[i]
        if not l then
            l = Drawing.new("Line")
            l.Thickness = 1
            l.Color = Color3.fromRGB(255, 105, 180)
            l.Visible = false
            S2.lines[i] = l
        end
        local d = UI.v13Lines:get() and L[i] or nil
        if d then
            local x, y, on = render.world_to_screen(d.to)
            if on then
                l.From = Vector2.new(sw / 2, sh * 0.88)
                l.To = Vector2.new(x, y)
                l.Transparency = 1 - (now - d.t) / life
                l.Visible = true
            else
                l.Visible = false
            end
        else
            l.Visible = false
        end
    end
end

K.v13Timeline = function()
    local Tl = K.v13.tl
    if not Tl.bg then
        Tl.bg = K.v13Sq(true)
        Tl.bg.Color = Color3.fromRGB(15, 15, 20)
        Tl.bg.Transparency = 0.55
        for i = 1, 30 do Tl.sq[i] = K.v13Sq(true) end
    end
    local on = UI.v13Tl:get()
    Tl.bg.Visible = on
    local colors = {
        hit = Color3.fromRGB(110, 255, 150), resolver = Color3.fromRGB(255, 100, 120),
        spread = Color3.fromRGB(255, 190, 80), occlusion = Color3.fromRGB(150, 150, 160),
        other = Color3.fromRGB(120, 120, 130),
    }
    local x0, y0 = sw / 2 - 95, sh - 36
    Tl.bg.Position = Vector2.new(x0 - 6, y0 - 6)
    Tl.bg.Size = Vector2.new(30 * 6 + 10, 24)
    for i = 1, 30 do
        local s = Tl.sq[i]
        local kind = Tl.list[#Tl.list - 30 + i]
        if on and kind then
            s.Position = Vector2.new(x0 + (i - 1) * 6, y0)
            s.Size = Vector2.new(5, 12)
            s.Color = colors[kind] or colors.other
            s.Visible = true
        else
            s.Visible = false
        end
    end
end

------------------------------------------------------------------------
-- movement
------------------------------------------------------------------------
K.v13Move = function(me)
    if UI.v13Bhop:get() and not S.stopped and input.is_key_down("Space") then
        local ok, ground = pcall(movement.is_grounded, me)
        if ok and ground then
            local h = hum()
            if h then pcall(function() h.Jump = true end) end
        end
    end

    local W = K.v13.walk
    local want = UI.v13Slow:get() and kbOn(UI.v13SlowKey) and not S.stopped
    local h = hum()
    if want and h then
        if not W.on then
            W.on = true
            W.saved = h.WalkSpeed
        end
        h.WalkSpeed = UI.v13SlowSpd:get()
    elseif W.on then
        W.on = false
        if h and W.saved and not S.stopped then h.WalkSpeed = W.saved end
        W.saved = nil
    end
end

------------------------------------------------------------------------
-- adaptive AA: epsilon-greedy по пресетам, награда = меньше полученного урона в секунду
------------------------------------------------------------------------
K.v13AiNames = function()
    local A2 = K.v13.ai
    if not A2.names then
        A2.names = {}
        for name in pairs(PRESETS) do A2.names[#A2.names + 1] = name end
        table.sort(A2.names)
    end
    return A2.names
end

K.v13AiPick = function()
    local A2 = K.v13.ai
    local names = K.v13AiNames()
    local untried = {}
    for _, n in ipairs(names) do
        if not A2.stats[n] then untried[#untried + 1] = n end
    end
    if #untried > 0 then return untried[math.random(#untried)] end
    if math.random() < UI.v13AiEps:get() / 100 then return names[math.random(#names)] end
    local best, bv = names[1], 1e9
    for _, n in ipairs(names) do
        local s = A2.stats[n]
        local v = s.dmg / math.max(1, s.time)
        if v < bv then
            bv = v
            best = n
        end
    end
    return best
end

K.v13AiTick = function(me, now)
    local A2 = K.v13.ai
    if not UI.v13Ai:get() then
        A2.on = false
        A2.hp = nil
        return
    end
    local hp = entity.get_player_health(me) or 100
    if A2.hp and hp < A2.hp then A2.dmg = A2.dmg + (A2.hp - hp) end
    A2.hp = hp
    if not A2.on then
        A2.on = true
        A2.armT = now
        A2.dmg = 0
    end
    if now - A2.armT < UI.v13AiWin:get() then return end
    -- окно закончилось: засчитываем только если рядом были враги
    if A2.arm and K.anyEnemy() then
        local s = A2.stats[A2.arm]
        if not s then
            s = { dmg = 0, time = 0 }
            A2.stats[A2.arm] = s
        end
        s.dmg = s.dmg + A2.dmg
        s.time = s.time + (now - A2.armT)
    end
    A2.arm = K.v13AiPick()
    A2.armT = now
    A2.dmg = 0
    pcall(applyPreset, A2.arm)
end

------------------------------------------------------------------------
-- config share
------------------------------------------------------------------------
K.v13Enc = function(v)
    local t = type(v)
    local body
    if t == "boolean" then
        return v and "b1" or "b0"
    elseif t == "number" then
        return "n" .. tostring(v)
    end
    body = tostring(v)
    body = string.gsub(body, "[;=%%]", function(c) return string.format("%%%02X", string.byte(c)) end)
    return "s" .. body
end

K.v13Dec = function(s)
    local tag, body = string.sub(s, 1, 1), string.sub(s, 2)
    if tag == "b" then return body == "1" end
    if tag == "n" then return tonumber(body) end
    body = string.gsub(body, "%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)
    return body
end

K.v13Export = function()
    local keys = {}
    for k, el in pairs(UI) do
        if not CFG_SKIP[k] and k ~= "v13Cfg" then keys[#keys + 1] = k end
    end
    table.sort(keys)
    local parts = {}
    for _, k in ipairs(keys) do
        local ok, v = pcall(UI[k].get, UI[k])
        if ok and (type(v) == "boolean" or type(v) == "number" or type(v) == "string") then
            parts[#parts + 1] = k .. "=" .. K.v13Enc(v)
        end
    end
    local str = table.concat(parts, ";")
    pcall(UI.v13Cfg.set, UI.v13Cfg, str, true)
    print(string.format("[gpt.win] config exported: %d values, %d chars (copy it from the Config String box)", #parts, #str))
end

K.v13Import = function()
    local str = UI.v13Cfg:get() or ""
    if str == "" then
        print("[gpt.win] config string is empty")
        return
    end
    local n = 0
    for pair in string.gmatch(str, "[^;]+") do
        local k, v = string.match(pair, "^([%w_]+)=(.+)$")
        local el = k and UI[k]
        if el and not CFG_SKIP[k] and k ~= "v13Cfg" then
            local val = K.v13Dec(v)
            if val ~= nil and pcall(el.set, el, val, true) then n = n + 1 end
        end
    end
    print(string.format("[gpt.win] config imported: %d values applied", n))
end

------------------------------------------------------------------------
-- drivers
------------------------------------------------------------------------
K.v13Tick = function(tc, now, me)
    safe("v13move", K.v13Move, me)
    safe("v13ai", K.v13AiTick, me, now)
end

K.v13Paint = function()
    local eye = eyePos()
    safe("v13esp", K.v13Esp, eye)
    safe("v13radar", K.v13Radar)
    safe("v13arrow", K.v13Arrows)
    safe("v13lines", K.v13Lines)
    safe("v13tl", K.v13Timeline)
end

K.v13Shutdown = function()
    local W = K.v13.walk
    if W.on then
        local h = hum()
        if h and W.saved then h.WalkSpeed = W.saved end
        W.on = false
    end
    local all = {}
    for _, E in pairs(K.v13.esp) do for _, d in pairs(E) do all[#all + 1] = d end end
    for _, d in ipairs(K.v13.rad.dots) do all[#all + 1] = d end
    for _, d in ipairs(K.v13.arr.lines) do all[#all + 1] = d end
    for _, d in ipairs(K.v13.sl.lines) do all[#all + 1] = d end
    for _, d in ipairs(K.v13.tl.sq) do all[#all + 1] = d end
    all[#all + 1] = K.v13.rad.bg
    all[#all + 1] = K.v13.rad.me
    all[#all + 1] = K.v13.tl.bg
    for _, d in ipairs(all) do pcall(function() d:Remove() end) end
end

------------------------------------------------------------------------
-- v14: candidate inspector, angle heatmap, profiler, hit feed
------------------------------------------------------------------------
K.v14 = {
    insp = { bg = nil, head = nil, rows = {}, bars = {} },
    heat = { bg = nil, bars = {}, lbl = nil },
    prof = { bg = nil, txt = nil },
    feed = { list = {}, texts = {} },
}

K.v14Focus = function()
    local me = lp()
    if not alive(me) then return nil end
    local myPos = entity.get_player_position(me)
    local best, bd = nil, 1e9
    for _, p in ipairs(getEnemies()) do
        if alive(p) then
            local pos = entity.get_player_position(p)
            local d = (myPos and pos) and (pos - myPos).Magnitude or 1e8
            if d < bd then
                bd = d
                best = p
            end
        end
    end
    if not best then return nil end
    local slot = entity.get_player_slot(best) or best
    return R[slot], best, slot
end

K.v14Bg = function()
    local b = Drawing.new("Square")
    b.Filled = true
    b.Color = Color3.fromRGB(15, 15, 20)
    b.Transparency = 0.6
    b.Rounding = 6
    b.Visible = false
    return b
end

K.v14Txt = function(size, center)
    local t = Drawing.new("Text")
    t.Size = size or 12
    t.Center = center == true
    t.Outline = true
    t.OutlineColor = Color3.fromRGB(0, 0, 0)
    t.Color = Color3.fromRGB(255, 255, 255)
    t.Visible = false
    return t
end

-- 1) инспектор: топ кандидатов с барами очков
K.v14Inspector = function(st, slot)
    local I = K.v14.insp
    if not I.bg then
        I.bg = K.v14Bg()
        I.head = K.v14Txt(12)
        for i = 1, 8 do
            I.rows[i] = K.v14Txt(11)
            I.bars[i] = K.v13Sq(true)
        end
    end
    local on = UI.v14Insp:get() and st ~= nil and st.v14List ~= nil
    I.bg.Visible = on
    I.head.Visible = on
    for i = 1, 8 do
        I.rows[i].Visible = false
        I.bars[i].Visible = false
    end
    if not on then return end

    local x0, y0 = 12, sh * 0.30
    I.bg.Position = Vector2.new(x0 - 6, y0 - 6)
    I.bg.Size = Vector2.new(250, 20 + 8 * 16 + 10)
    I.head.Text = string.format("slot %s | %s | conf %d%% | miss %d", tostring(slot), tostring(st.class or "?"),
        math.floor((st.conf or 0) + 0.5), st.miss or 0)
    I.head.Position = Vector2.new(x0, y0)
    I.head.Visible = true
    local list = st.v14List
    local top = (list[1] and list[1].score) or 1
    for i = 1, math.min(8, #list) do
        local c = list[i]
        local y = y0 + 20 + (i - 1) * 16
        local row, bar = I.rows[i], I.bars[i]
        row.Text = string.format("%-9s %+4d  %3d", tostring(c.reason), math.floor(c.off + 0.5), math.floor(c.score + 0.5))
        row.Position = Vector2.new(x0, y)
        row.Color = (i == 1) and Color3.fromRGB(120, 255, 150) or Color3.fromRGB(235, 235, 235)
        row.Visible = true
        bar.Position = Vector2.new(x0 + 150, y + 2)
        bar.Size = Vector2.new(math.max(2, clampN(c.score / math.max(top, 1), 0, 1) * 90), 8)
        bar.Color = (i == 1) and Color3.fromRGB(120, 255, 150) or Color3.fromRGB(255, 105, 180)
        bar.Visible = true
    end
end

-- 2) heatmap: доля попаданий по корзинам углов (по 10 градусов) для ближайшего врага
K.v14Heatmap = function(st)
    local H = K.v14.heat
    if not H.bg then
        H.bg = K.v14Bg()
        H.lbl = K.v14Txt(11)
        for i = 1, 19 do H.bars[i] = K.v13Sq(true) end
    end
    local on = UI.v14Heat:get() and st ~= nil
    H.bg.Visible = on
    H.lbl.Visible = on
    for i = 1, 19 do H.bars[i].Visible = false end
    if not on then return end

    local x0, y0 = 12, sh * 0.30 + 170
    H.bg.Position = Vector2.new(x0 - 6, y0 - 6)
    H.bg.Size = Vector2.new(19 * 12 + 14, 82)
    H.lbl.Text = "hit rate by offset (-90 .. +90)"
    H.lbl.Position = Vector2.new(x0, y0)
    H.lbl.Visible = true
    for i = 1, 19 do
        local b = i - 10
        local s = st.stat[b]
        if s and (s.h + s.m) > 0 then
            local rate = s.h / (s.h + s.m)
            local h = math.max(2, rate * 44)
            local bar = H.bars[i]
            bar.Position = Vector2.new(x0 + (i - 1) * 12, y0 + 64 - h)
            bar.Size = Vector2.new(10, h)
            local conf = clampN((s.h + s.m) / 6, 0.25, 1)
            bar.Color = Color3.fromRGB(math.floor(255 * (1 - rate) * conf + 40), math.floor(255 * rate * conf + 40), 90)
            bar.Visible = true
        end
    end
end

-- 3) профайлер: самые дорогие модули (скользящее среднее, мс)
K.v14Profiler = function()
    local P = K.v14.prof
    if not P.bg then
        P.bg = K.v14Bg()
        P.txt = K.v14Txt(11)
    end
    local on = UI.v14Prof:get()
    P.bg.Visible = on
    P.txt.Visible = on
    if not on then return end
    local rows, total = {}, 0
    for name, ms in pairs(PF.t) do
        rows[#rows + 1] = { name, ms }
        total = total + ms
    end
    table.sort(rows, function(a, b) return a[2] > b[2] end)
    local lines = { string.format("profiler | total %.2f ms/call-sum | errors %d", total, ERR and ERR.count or 0) }
    for i = 1, math.min(8, #rows) do
        lines[#lines + 1] = string.format("%-10s %6.3f ms", string.sub(rows[i][1], 1, 10), rows[i][2])
    end
    local txt = table.concat(lines, "\n")
    P.txt.Text = txt
    local x0, y0 = 12, sh - 190
    P.txt.Position = Vector2.new(x0, y0)
    P.bg.Position = Vector2.new(x0 - 6, y0 - 6)
    P.bg.Size = Vector2.new(250, 14 * #lines + 12)
end

-- 4) лента попаданий / промахов
K.v14Push = function(txt, col)
    local L = K.v14.feed.list
    L[#L + 1] = { txt = txt, col = col, t = globals.curtime() }
    if #L > 6 then table.remove(L, 1) end
end

K.v14Name = function(e)
    if not e or e.target == nil then return "enemy" end
    local ok, nm = pcall(entity.get_player_name, e.target)
    if ok and nm ~= nil then return nm end
    return "enemy"
end

K.v14OnHit = function(e)
    local name = K.v14Name(e)
    K.v14Push(string.format("HIT  %s  %s  -%s", tostring(name), tostring(e and e.hitbox or "?"),
        tostring(e and e.damage or "?")), Color3.fromRGB(120, 255, 150))
end

K.v14OnMiss = function(e)
    local name = K.v14Name(e)
    local r = tostring((e and e.reason) or "?")
    local col = (r == "resolver") and Color3.fromRGB(255, 100, 120) or Color3.fromRGB(255, 190, 80)
    K.v14Push(string.format("MISS %s  %s  [%s]", tostring(name), tostring(e and e.hitbox or "?"), r), col)
end

K.v14Feed = function()
    local F = K.v14.feed
    local now = globals.curtime()
    local life = UI.v14FeedT:get()
    for i = #F.list, 1, -1 do
        if now - F.list[i].t > life then table.remove(F.list, i) end
    end
    for i = 1, 6 do
        local t = F.texts[i]
        if not t then
            t = K.v14Txt(13)
            F.texts[i] = t
        end
        local d = UI.v14Feed:get() and F.list[i] or nil
        if d then
            t.Text = d.txt
            t.Color = d.col
            t.Position = Vector2.new(12, sh * 0.62 + (i - 1) * 16)
            t.Transparency = clampN(1 - (now - d.t) / life, 0.1, 1)
            t.Visible = true
        else
            t.Visible = false
        end
    end
end

K.v14Paint = function()
    local st, _, slot = K.v14Focus()
    safe("v14insp", K.v14Inspector, st, slot)
    safe("v14heat", K.v14Heatmap, st)
    safe("v14prof", K.v14Profiler)
    safe("v14feed", K.v14Feed)
end

K.v14Shutdown = function()
    local all = {}
    local V = K.v14
    for _, d in ipairs(V.insp.rows) do all[#all + 1] = d end
    for _, d in ipairs(V.insp.bars) do all[#all + 1] = d end
    for _, d in ipairs(V.heat.bars) do all[#all + 1] = d end
    for _, d in ipairs(V.feed.texts) do all[#all + 1] = d end
    all[#all + 1] = V.insp.bg
    all[#all + 1] = V.insp.head
    all[#all + 1] = V.heat.bg
    all[#all + 1] = V.heat.lbl
    all[#all + 1] = V.prof.bg
    all[#all + 1] = V.prof.txt
    for _, d in ipairs(all) do pcall(function() d:Remove() end) end
end

------------------------------------------------------------------------
-- v15: панический скрыватель визуалов, пресеты визуалов, итоги сессии
------------------------------------------------------------------------
K.v15 = {
    keys = { "v13Esp", "v13Rad", "v13Arrow", "v13Lines", "v13Tl", "v14Insp", "v14Heat", "v14Prof", "v14Feed",
             "v12Hm", "v12Dn", "v12Sc" },
    saved = nil,
    count = { hit = 0, resolver = 0, spread = 0, occlusion = 0, other = 0 },
    t0 = nil,
}

K.v15Set = function(map)
    for _, k in ipairs(K.v15.keys) do
        local el = UI[k]
        if el then pcall(el.set, el, map[k] == true, true) end
    end
end

K.v15Preset = function(name)
    local map = {}
    if name == "legit" then
        map = { v13Esp = true, v13Rad = true, v12Hm = true, v14Feed = true }
    elseif name == "full" then
        for _, k in ipairs(K.v15.keys) do map[k] = true end
        map.v14Prof = false
        map.v14Insp = false
        map.v14Heat = false
    end
    K.v15Set(map)
    print("[gpt.win] visual preset applied: " .. tostring(name))
end

-- по клавише запоминаем текущие значения и гасим все визуалы; повторное нажатие возвращает
K.v15PanicTick = function()
    local P = K.v15
    local down = kbOn(UI.v15Panic)
    if down and not P.saved then
        P.saved = {}
        for _, k in ipairs(P.keys) do
            local ok, v = pcall(UI[k].get, UI[k])
            P.saved[k] = ok and v == true
        end
        K.v15Set({})
    elseif not down and P.saved then
        K.v15Set(P.saved)
        P.saved = nil
    end
end

K.v15Count = function(kind)
    local c = K.v15.count
    if c[kind] == nil then kind = "other" end
    c[kind] = c[kind] + 1
end

K.v15Summary = function()
    local P = K.v15
    local c = P.count
    local fired = c.hit + c.resolver + c.spread + c.occlusion + c.other
    local mins = P.t0 and (globals.curtime() - P.t0) / 60 or 0
    print(string.format("[gpt.win] session: %.1f min | shots %d | hits %d (%.0f%%) | resolver %d | spread %d | occlusion %d | other %d",
        mins, fired, c.hit, fired > 0 and c.hit / fired * 100 or 0, c.resolver, c.spread, c.occlusion, c.other))
    local rows = {}
    for tag, s in pairs(GR) do
        if (s.h + s.m) >= 3 then rows[#rows + 1] = { tag, s.h / (s.h + s.m), s.h + s.m } end
    end
    table.sort(rows, function(a, b) return a[2] > b[2] end)
    for i = 1, math.min(5, #rows) do
        print(string.format("  best source %-10s %3.0f%% (n=%.0f)", rows[i][1], rows[i][2] * 100, rows[i][3]))
    end
end

------------------------------------------------------------------------
-- v16: enemy lag tracker, peek prediction marker, notification center
------------------------------------------------------------------------
K.v16 = { lag = {}, ghosts = {}, toasts = { list = {}, texts = {} }, dtWas = false, thWas = false }

-- сколько тиков подряд враг стоит на месте при ненулевой скорости = его choke
K.v16Track = function(p, tc)
    local slot = entity.get_player_slot(p) or p
    local L = K.v16.lag[slot]
    if not L then
        L = { pos = nil, vel = nil, choke = 0, last = 0, avg = 0, max = 0, release = -1000, tick = -1, speed = 0 }
        K.v16.lag[slot] = L
    end
    if L.tick == tc then return L end
    L.tick = tc
    local inf = entity.get_info(p)
    if type(inf) ~= "table" or inf.position == nil then return L end
    local pos = inf.position
    L.speed = inf.speed or 0
    L.vel = inf.velocity
    if L.pos ~= nil and L.speed > 2 and (pos - L.pos).Magnitude < 0.0005 then
        L.choke = L.choke + 1
    else
        if L.choke > 0 then
            L.last = L.choke
            L.avg = L.avg * 0.8 + L.choke * 0.2
            L.max = math.max(L.max * 0.98, L.choke)
            L.release = tc
        end
        L.choke = 0
    end
    L.pos = pos
    return L
end

K.v16Lat = function()
    local ok, l = pcall(client.latency)
    local ti = globals.tickinterval()
    if not ok or type(l) ~= "number" or type(ti) ~= "number" or ti <= 0 then return 2, 1 / 64 end
    return math.floor(l / ti + 0.5), ti
end

K.v16Notify = function(txt, col)
    if not UI.v16Toast:get() then return end
    local L = K.v16.toasts.list
    L[#L + 1] = { txt = txt, col = col or Color3.fromRGB(255, 255, 255), t = globals.curtime() }
    if #L > 5 then table.remove(L, 1) end
end

K.v16Tick = function(tc)
    if UI.v16Lag:get() then
        for _, p in ipairs(getEnemies()) do
            if alive(p) then K.v16Track(p, tc) end
        end
    end
    local V = K.v16
    local ch = rage.get_double_tap_charge() or 0
    local ready = ch >= 14
    if ready and not V.dtWas then K.v16Notify("Doubletap ready", Color3.fromRGB(120, 255, 150)) end
    V.dtWas = ready
    if T.on and not V.thWas then K.v16Notify("Enemy has line of sight", Color3.fromRGB(255, 200, 60)) end
    V.thWas = T.on
end

K.v16Miss = function(e)
    if not e or tostring(e.reason or "resolver") ~= "resolver" then return end
    local slot = e.target
    local st = type(slot) == "number" and R[slot] or nil
    if st and st.miss >= 3 then
        K.v16Notify(string.format("Resolver struggling: slot %s (%d misses)", tostring(slot), st.miss), Color3.fromRGB(255, 100, 120))
    end
end

K.v16Paint = function()
    local V = K.v16
    local now = globals.curtime()

    -- маркер: где враг окажется, когда отпустит choke и дойдёт пакет
    for _, g in pairs(V.ghosts) do
        g.c.Visible = false
        g.t.Visible = false
    end
    if UI.v16Ghost:get() and UI.v16Lag:get() and alive(lp()) then
        local lat, ti = K.v16Lat()
        for _, p in ipairs(getEnemies()) do
            local slot = entity.get_player_slot(p) or p
            local L = V.lag[slot]
            if alive(p) and L and L.pos and L.vel and L.choke >= UI.v16Min:get() then
                local pred = L.pos + L.vel * ((L.choke + lat) * ti)
                local x, y, on = render.world_to_screen(pred)
                if on then
                    local g = V.ghosts[slot]
                    if not g then
                        g = { c = Drawing.new("Circle"), t = K.v14Txt(11, true) }
                        g.c.Radius = 6
                        g.c.Filled = false
                        g.c.Thickness = 2
                        g.c.Color = Color3.fromRGB(255, 200, 60)
                        V.ghosts[slot] = g
                    end
                    g.c.Position = Vector2.new(x, y)
                    g.c.Visible = true
                    g.t.Text = string.format("LAG %dt", L.choke)
                    g.t.Position = Vector2.new(x, y + 10)
                    g.t.Color = Color3.fromRGB(255, 200, 60)
                    g.t.Visible = true
                end
            end
        end
    end

    -- уведомления
    local T2 = V.toasts
    local life = UI.v16ToastT:get()
    for i = #T2.list, 1, -1 do
        if now - T2.list[i].t > life then table.remove(T2.list, i) end
    end
    for i = 1, 5 do
        local t = T2.texts[i]
        if not t then
            t = K.v14Txt(14, true)
            T2.texts[i] = t
        end
        local d = UI.v16Toast:get() and T2.list[i] or nil
        if d then
            t.Text = d.txt
            t.Color = d.col
            t.Position = Vector2.new(sw / 2, 70 + (i - 1) * 18)
            t.Transparency = clampN(1 - (now - d.t) / life, 0.15, 1)
            t.Visible = true
        else
            t.Visible = false
        end
    end
end

K.v16Shutdown = function()
    for _, g in pairs(K.v16.ghosts) do
        pcall(function() g.c:Remove() end)
        pcall(function() g.t:Remove() end)
    end
    for _, t in ipairs(K.v16.toasts.texts) do pcall(function() t:Remove() end) end
end

local function resolveEnemy(p, tc, eye, useRes, fh)
    local slot = entity.get_player_slot(p) or p
    local st = stateOf(slot)
    local inf = entity.get_info(p)
    local an = entity.get_anim_state(p)
    if not inf or not an then return end

    if not st.named then
        st.named = true
        st.name = inf.name
        local saved = st.name and NAMEDB[st.name]
        if saved and type(saved.rstat) == "table" then st.rstat = saved.rstat end
    end

    if UI.scanHB:get() and tc % 16 == 0 and not st.hbFb then
        pcall(plist.set, p, "Override hitboxes", { "head", "chest", "pelvis" })
    end

    if fh then
        plist.set(p, "Force body yaw", true)
        plist.set(p, "Force body yaw absolute", K.xFhAngle(st))
        plist.set(p, "Force pitch", true)
        plist.set(p, "Force pitch value", -89)
        plist.set(p, "Override safe point", "Force")
        plist.set(p, "Override prefer body aim", "-")
        return
    end

    local mode = UI.resMode:get()
    local nmProfile = st.nm and UI.nmRes:get()
    local effMode = nmProfile and "Anti-Nightmare" or mode
    if effMode == "Stock" then useRes = false end
    if not useRes then return end

    local profile = (effMode == "Anti-Nightmare")
    local stateKey = inf.state or "Stand"
    st.lastState = stateKey

    local vis = an.eye_angles_y or inf.yaw or 0
    sampleHistory(st, tc, vis)

    local animOff = an.desync
    if type(animOff) ~= "number" then
        animOff = norm((an.goal_feet_yaw or inf.lby or vis) - vis)
    end
    animOff = clampN(animOff, -86, 86)

    classify(st, tc, animOff)
    local speed = inf.speed or 0
    st.anNow = an
    local v5 = UI.v5On:get()
    if v5 then
        pcall(v5Track, st, p, inf, tc, globals.curtime(), vis, animOff, speed, stateKey)
        pcall(K.pitchScan, v5State(st), an.eye_angles_x)
        if UI.v5Peek:get() and eye then
            pcall(K.peekTrack, st, eye, p, tc)
        end
    end
    local free = 0
    if UI.safePeek:get() then free = freeSide(st, tc, eye, p) end
    local jittery = UI.jitDetect:get() and (st.jit >= UI.jitLimit:get() or st.class == "random")

    local off
    local conf = 100
    local scored = false
    if effMode == "Brute" then
        off = BRUTE[st.stage]
        st.reason = "brute"
    elseif effMode == "Animstate" then
        off = animOff
        st.reason = "anim"
    else
        local list = scoreCandidates(st, p, tc, vis, animOff, an, inf, speed, free, profile, stateKey)
        if v5 then
            local okE, enhanced = pcall(v5Enhance, list, st, p, tc, globals.curtime(), vis, animOff, inf, speed, stateKey, profile)
            if okE and type(enhanced) == "table" then list = enhanced end
        end
        local rmode = UI.rMode:get()
        local snapL = rmode == "Hybrid" and K.rSnap(list) or nil
        if rmode == "Hybrid" or rmode == "Full" then
            local ok6, l6 = pcall(K.r6Enhance, list, st, p, tc, globals.curtime(), vis, animOff, inf, speed, stateKey, profile)
            if ok6 and type(l6) == "table" then list = l6 end
            local ok7, l7 = pcall(K.r7Enhance, list, st, p, tc, globals.curtime(), vis, animOff, inf, speed, stateKey, profile)
            if ok7 and type(l7) == "table" then list = l7 end
            local ok8, l8 = pcall(K.r8Enhance, list, st, p, tc, globals.curtime(), vis, animOff, inf, speed, stateKey, profile)
            if ok8 and type(l8) == "table" then list = l8 end
            local ok9, l9 = pcall(K.r9Enhance, list, st, p, tc, globals.curtime(), vis, animOff, inf, speed, stateKey, profile)
            if ok9 and type(l9) == "table" then list = l9 end
            if snapL then pcall(K.rArb, list, snapL) end
        end
        if rmode ~= "Classic" then
            local ok10, l10 = pcall(K.r10.enhance, list, st, p, tc, globals.curtime(), vis, animOff, inf, speed, stateKey, profile)
            if ok10 and type(l10) == "table" then list = l10 end
        end
        st.v14List = list
        if UI.dbgOn:get() then
            st.dbg = {}
            for i = 1, math.min(3, #list) do
                st.dbg[i] = string.format("%s %+d %d", list[i].reason, math.floor(list[i].off + 0.5), math.floor(list[i].score + 0.5))
            end
        else
            st.dbg = nil
        end
        local best = list[1]
        if best then
            off = best.off
            st.reason = best.reason
            local second = list[2]
            local gap = second and (best.score - second.score) or 20
            conf = clampN(30 + gap * 2 + (best.score - 50) * 0.6, 0, 100)
            conf = conf * (1 - math.min(st.miss * 0.08, 0.5))
            scored = true
        else
            off = animOff
            st.reason = "anim"
        end
    end
    do
        local okC, nc = pcall(K.r6Calib, st, conf)
        if okC and type(nc) == "number" then conf = nc end
        local okR, nr = pcall(K.r10Conf, st, conf)
        if okR and type(nr) == "number" then conf = nr end
    end
    st.conf = conf

    local unsure = scored and conf < UI.minConf:get()
    if unsure and K.inst.active and UI.instNoSafe:get() then unsure = false end

    local baim = st.miss >= UI.baimAfter:get()
    if UI.smartBaim:get() and eye then
        if tc - st.smartTick >= 4 then
            st.smartTick = tc
            local hp = entity.get_player_health(p) or 100
            local dh = dmgTo(eye, p, "head")
            local dc = dmgTo(eye, p, "chest")
            local dp = dmgTo(eye, p, "pelvis")
            st.smart = (math.max(dc, dp) >= hp) and (dh < hp)
        end
    else
        st.smart = false
    end
    baim = baim or st.smart
    if jittery and st.miss >= 1 then baim = true end
    if unsure and st.miss >= 1 then baim = true end

    local safe = false
    local pitch = nil
    if profile then
        baim = true
        safe = true
        pitch = -89
    else
        if unsure then safe = true end
        if jittery and st.miss >= 1 then safe = true end
        if st.miss >= UI.baimAfter:get() + 1 then safe = true end
        if UI.forcePitch:get() then pitch = -89 end
        if not pitch and UI.autoPitch:get() and st.miss >= 2 then
            pitch = ({ -89, 89, 0 })[(st.miss % 3) + 1]
        end
    end

    if K.inst.active and UI.instNoSafe:get() and not profile then safe = false end

    if v5 and UI.v5Ladder:get() and not profile then
        local okL, nb, ns, np = pcall(v5Ladder, st, baim, safe, pitch, conf, tc)
        if okL then
            baim = nb
            safe = ns
            pitch = np
        end
    end

    if v5 and not profile then
        local V5 = st.v5
        if V5 then
            if UI.v5Pitch:get() and V5.pitchBad and pitch == nil then
                pitch = K.pitchPick(V5)
            end
            V5.pitchNow = pitch
        end
    end
    K.hbFallback(st, p, profile)
    pcall(K.r6Hitbox, st, p, profile)

    if UI.noOcc:get() and not profile and eye then
        local pos = entity.get_player_position(p)
        if pos and not clear(eye, pos, p) then
            baim = false
            safe = false
        end
    end

    st.lastOff = off
    plist.set(p, "Force body yaw", true)
    plist.set(p, "Override yaw offset", off)
    if pitch then
        plist.set(p, "Force pitch", true)
        plist.set(p, "Force pitch value", pitch)
    else
        plist.set(p, "Force pitch", false)
    end
    plist.set(p, "Override prefer body aim", baim and "Force" or "-")
    plist.set(p, "Override safe point", safe and "Force" or "-")
end

K.fire = { t = 0, hp = nil, hits = 0, boost = 0 }

K.fireBurn = function(now)
    local F = K.fire
    if now - F.t < 0.5 then return end
    F.t = now
    local hp = S.hp
    if F.hp ~= nil and hp < F.hp and not T.on then
        F.hits = F.hits + 1
    else
        F.hits = math.max(0, F.hits - 1)
    end
    F.hp = hp
    if F.hits >= 2 then
        F.boost = now + 3
        F.hits = 0
    end
end

K.rotY = function(v, deg)
    local r = math.rad(deg)
    local c = math.cos(r)
    local s2 = math.sin(r)
    return Vector3.new(v.X * c - v.Z * s2, v.Y, v.X * s2 + v.Z * c)
end

K.escape = function(pos, dir)
    local from = pos + Vector3.new(0, 2, 0)
    for _, a in ipairs({ 0, 40, -40, 80, -80, 130, -130 }) do
        local d = K.rotY(dir, a)
        local frac = trace.line(from, from + d * 6)
        if frac >= 1.0 then return d end
    end
    return dir
end

K.smartRage = function(eye)
    if not eye then return nil end
    if not (UI.amdOn:get() or UI.dhcOn:get() or UI.wpOn:get()) then return nil end
    local t = rage.get_target()
    if not t or not t.player or not alive(t.player) then return nil end
    local p = t.player
    local out = {}
    if UI.amdOn:get() then
        local hp = entity.get_player_health(p) or 100
        out.md = clampN(math.min(hp, UI.amdMax:get()), 1, 100)
    end
    if UI.dhcOn:get() then
        local pos = entity.get_player_position(p)
        if pos then
            local near = UI.dhcNear:get()
            local far = UI.dhcFar:get()
            local k = clampN((pos - eye).Magnitude / UI.dhcRange:get(), 0, 1)
            out.hc = math.floor(near + (far - near) * k + 0.5)
        end
    end
    if UI.wpOn:get() then
        local grp = K.weaponGroup()
        if grp == "sniper" then
            out.md = out.md or UI.wpSniperMd:get()
            out.hc = out.hc and math.min(out.hc, UI.wpSniperHc:get()) or UI.wpSniperHc:get()
        elseif grp == "pistol" then
            out.md = out.md or UI.wpPistolMd:get()
            out.hc = out.hc and math.min(out.hc, UI.wpPistolHc:get()) or UI.wpPistolHc:get()
        end
    end
    return out
end

K.weaponGroup = function()
    local w = weapon.get_active()
    if not w then return "other" end
    local ty = string.lower(tostring(w.type or ""))
    local nm = string.lower(tostring(w.name or ""))
    if string.find(ty, "sniper", 1, true) or string.find(nm, "awp", 1, true) or w.id == "Scout" then
        return "sniper"
    end
    if string.find(ty, "pistol", 1, true) then
        return "pistol"
    end
    return "other"
end

K.dump = function()
    print("[gpt.win] resolver dump")
    for slot, st in pairs(R) do
        local tag = st.v5 and st.v5.tag or "-"
        local hit = st.lastHit and tostring(math.floor(st.lastHit + 0.5)) or "-"
        local miss = st.lastMiss and tostring(math.floor(st.lastMiss + 0.5)) or "-"
        print(string.format("  slot %s %s | class %s mag %.0f | miss %d | conf %d | reason %s | v5 %s | hit %s | miss %s | jit %.0f",
            tostring(slot), tostring(st.name or "?"), tostring(st.class), st.mag, st.miss,
            math.floor(st.conf + 0.5), tostring(st.reason), tostring(tag), hit, miss, st.jit))
        for state, off in pairs(st.mem) do
            print(string.format("    memory %s -> %d (x%d)", tostring(state), math.floor(off + 0.5), st.memN[state] or 0))
        end
    end
    local keys = {}
    for g, v in pairs(GR) do
        keys[#keys + 1] = { g, v.h or 0, v.m or 0 }
    end
    table.sort(keys, function(a, b) return (a[2] + a[3]) > (b[2] + b[3]) end)
    for i = 1, math.min(8, #keys) do
        print(string.format("  prior %s hit %d miss %d", tostring(keys[i][1]), keys[i][2], keys[i][3]))
    end
    print(string.format("  tuner level %d | errors %d", K.tune.level, ERR.count))
end

K.tune = { hits = 0, total = 0, level = 0, base = nil }

K.RES_PRESETS = {
    Balanced = {
        resMode = "Custom gpt win", baimAfter = 2, smartBaim = true, stateMem = true, lbyPrio = true,
        safePeek = true, jitDetect = true, jitLimit = 55, banTime = 4, learn = true, learnRate = 35,
        minConf = 40, lbyW = 60, visW = 40, aggr = false, autoPitch = true, noOcc = true,
        v5Step = 22, v5Decay = 40,
    },
    Aggressive = {
        resMode = "Custom gpt win", baimAfter = 3, smartBaim = true, stateMem = true, lbyPrio = true,
        safePeek = true, jitDetect = true, jitLimit = 45, banTime = 3, learn = true, learnRate = 55,
        minConf = 25, lbyW = 50, visW = 50, aggr = true, autoPitch = true, noOcc = true,
        v5Step = 15, v5Decay = 25,
    },
    Safe = {
        resMode = "Custom gpt win", baimAfter = 1, smartBaim = true, stateMem = true, lbyPrio = true,
        safePeek = true, jitDetect = true, jitLimit = 65, banTime = 6, learn = true, learnRate = 25,
        minConf = 55, lbyW = 70, visW = 30, aggr = false, autoPitch = false, noOcc = true,
        v5Step = 30, v5Decay = 60,
    },
    ["Jitter Hunter"] = {
        resMode = "Custom gpt win", baimAfter = 2, smartBaim = true, stateMem = true, lbyPrio = false,
        safePeek = true, jitDetect = true, jitLimit = 30, banTime = 5, learn = true, learnRate = 45,
        minConf = 30, lbyW = 30, visW = 60, aggr = false, autoPitch = true, noOcc = true,
        v5Step = 18, v5Decay = 30,
    },
    ["Brute Focus"] = {
        resMode = "Brute", baimAfter = 2, smartBaim = true, stateMem = false, learn = false,
        banTime = 2, aggr = true, autoPitch = true, v5Step = 20,
    },
}

K.applyResPreset = function(name)
    local pr = K.RES_PRESETS[name]
    if not pr then return end
    for key, val in pairs(pr) do
        local el = UI[key]
        if el then pcall(el.set, el, val, true) end
    end
    K.tune.level = 0
    K.tune.base = nil
    K.tune.hits = 0
    K.tune.total = 0
end

K.tunerRecord = function(hit)
    if not UI.tunerOn:get() then return end
    local W = K.tune
    W.total = W.total + 1
    if hit then W.hits = W.hits + 1 end
    if W.total < UI.tunerWindow:get() then return end
    local acc = W.hits / W.total * 100
    W.hits = 0
    W.total = 0
    local lvl = W.level
    if acc < UI.tunerLow:get() then
        lvl = math.min(lvl + 1, 3)
    elseif acc >= UI.tunerHigh:get() then
        lvl = math.max(lvl - 1, 0)
    end
    if lvl == W.level then return end
    if W.level == 0 and lvl > 0 then
        W.base = {
            learnRate = UI.learnRate:get(), minConf = UI.minConf:get(),
            baimAfter = UI.baimAfter:get(), aggr = UI.aggr:get(),
        }
    end
    W.level = lvl
    local b = W.base
    if lvl == 0 and b then
        for k, v in pairs(b) do
            pcall(UI[k].set, UI[k], v, true)
        end
        W.base = nil
    elseif b then
        pcall(UI.learnRate.set, UI.learnRate, clampN(b.learnRate + lvl * 15, 1, 100), true)
        pcall(UI.minConf.set, UI.minConf, clampN(b.minConf - lvl * 8, 5, 100), true)
        pcall(UI.aggr.set, UI.aggr, b.aggr or lvl >= 2, true)
        pcall(UI.baimAfter.set, UI.baimAfter, clampN(b.baimAfter - (lvl >= 3 and 1 or 0), 1, 5), true)
    end
    pcall(client.notify, "gpt.win", string.format("Resolver tuner level %d (%d%% acc)", lvl, math.floor(acc + 0.5)), 2.5, false)
end

K.stat = { hits = 0, misses = 0, byMiss = {}, byBox = {}, byEnemy = {}, log = {} }
K.round = { h = 0, m = 0 }

K.peekTrack = function(st, eye, p, tc)
    local V = v5State(st)
    if tc - (V.visTick or -100) < 3 then return end
    V.visTick = tc
    local pos = entity.get_player_position(p)
    local seen = pos ~= nil and clear(eye, pos, p)
    if seen and not V.seen then V.peekAt = tc end
    V.seen = seen
end

K.peekFresh = function(st, tc)
    local V = st.v5
    if not V or V.peekAt == nil then return false end
    return tc - V.peekAt <= UI.v5PeekTicks:get()
end

K.bumpEnemy = function(slot, hit)
    local name = K.slotName(slot)
    local row = K.stat.byEnemy[name]
    if not row then
        row = { h = 0, m = 0 }
        K.stat.byEnemy[name] = row
    end
    if hit then row.h = row.h + 1 else row.m = row.m + 1 end
end

K.statBg = Drawing.new("Square")
K.statBg.Color = Color3.fromRGB(20, 20, 25)
K.statBg.Filled = true
K.statBg.Rounding = 6
K.statBg.Transparency = 0.6
K.statBg.Visible = false

K.statText = Drawing.new("Text")
K.statText.Size = 12
K.statText.Color = Color3.fromRGB(255, 255, 255)
K.statText.Outline = true
K.statText.OutlineColor = Color3.fromRGB(0, 0, 0)
K.statText.Visible = false

K.logText = {}
for i = 1, 10 do
    local t = Drawing.new("Text")
    t.Size = 13
    t.Outline = true
    t.OutlineColor = Color3.fromRGB(0, 0, 0)
    t.Visible = false
    K.logText[i] = t
end

K.ht2 = {}

K.hudText2 = function(slot)
    local t = K.ht2[slot]
    if not t then
        t = Drawing.new("Text")
        t.Size = 11
        t.Center = true
        t.Outline = true
        t.OutlineColor = Color3.fromRGB(0, 0, 0)
        t.Color = Color3.fromRGB(190, 190, 255)
        t.Visible = false
        K.ht2[slot] = t
    end
    return t
end

K.slotName = function(slot)
    local st = slot ~= nil and R[slot] or nil
    if st and st.name then return st.name end
    return "#" .. tostring(slot)
end

K.pushLog = function(text, r, g, b)
    local log = K.stat.log
    log[#log + 1] = { text = text, t = globals.curtime(), c = Color3.fromRGB(r, g, b) }
    while #log > 10 do
        table.remove(log, 1)
    end
end

K.draw = function()
    local now = globals.curtime()
    if UI.statOn:get() then
        local s2 = K.stat
        local total = s2.hits + s2.misses
        local acc = 0
        if total > 0 then acc = math.floor(s2.hits / total * 100 + 0.5) end
        local lines = { string.format("Shots %d/%d  acc %d%%", s2.hits, total, acc) }
        local rows = {}
        for g, v in pairs(GR) do
            local n = (v.h or 0) + (v.m or 0)
            if n >= 3 then rows[#rows + 1] = { g, (v.h or 0) / n * 100, n } end
        end
        table.sort(rows, function(a, b) return a[3] > b[3] end)
        for i = 1, math.min(3, #rows) do
            lines[#lines + 1] = string.format("%s %d%% (%d)", rows[i][1], math.floor(rows[i][2] + 0.5), rows[i][3])
        end
        local parts = {}
        for r, n in pairs(s2.byMiss) do
            parts[#parts + 1] = r .. " " .. n
        end
        if #parts > 0 then lines[#lines + 1] = "miss: " .. table.concat(parts, " | ") end
        local boxes = {}
        for b, n in pairs(s2.byBox) do
            boxes[#boxes + 1] = { b, n }
        end
        table.sort(boxes, function(a, b) return a[2] > b[2] end)
        if #boxes > 0 then
            local bt = {}
            for i = 1, math.min(3, #boxes) do
                bt[#bt + 1] = boxes[i][1] .. " " .. boxes[i][2]
            end
            lines[#lines + 1] = "hits: " .. table.concat(bt, " | ")
        end
        local foes = {}
        for name, row in pairs(s2.byEnemy) do
            foes[#foes + 1] = { name, row.h, row.h + row.m }
        end
        table.sort(foes, function(a, b) return a[3] > b[3] end)
        for i = 1, math.min(2, #foes) do
            lines[#lines + 1] = string.format("%s %d/%d", tostring(foes[i][1]), foes[i][2], foes[i][3])
        end
        if UI.tunerOn:get() then lines[#lines + 1] = "tuner lvl " .. K.tune.level end
        local txt = "Statistics\n" .. table.concat(lines, "\n")
        K.statText.Text = txt
        K.statText.Position = Vector2.new(20, 190)
        local m = render.measure_text(txt, 12)
        K.statBg.Position = Vector2.new(12, 184)
        K.statBg.Size = Vector2.new(m.X + 16, 14 * (#lines + 1) + 10)
        K.statBg.Visible = true
        K.statText.Visible = true
    else
        K.statBg.Visible = false
        K.statText.Visible = false
    end

    for i = 1, 10 do
        K.logText[i].Visible = false
    end
    if UI.logHud:get() then
        local keep = UI.logTime:get()
        local maxn = UI.logMax:get()
        local log = K.stat.log
        local shown = 0
        for i = #log, 1, -1 do
            local e = log[i]
            local age = now - e.t
            if age <= keep and shown < maxn then
                shown = shown + 1
                local t = K.logText[shown]
                t.Text = e.text
                t.Color = e.c
                t.Transparency = clampN(1 - (age / keep) ^ 3, 0.05, 1)
                t.Position = Vector2.new(sw / 2 - 80, sh / 2 + 120 + (shown - 1) * 15)
                t.Visible = true
            end
        end
    end
end

applyPreset = function(name)
    local pr = PRESETS[name]
    if not pr then return end
    for key, val in pairs(pr) do
        local el = UI[key]
        if el then pcall(el.set, el, val, true) end
    end
    LB.target = 0
    A.inv = (math.random() > 0.5)
    A.ds = nil
    DTA.state = 0
    DTA.side = false
    resetAAState()
end

saveCfg = function()
    local t = {}
    for k, el in pairs(UI) do
        if not CFG_SKIP[k] then
            local ok, v = pcall(el.get, el)
            if ok and (type(v) == "boolean" or type(v) == "number" or type(v) == "string") then
                t[k] = v
            end
        end
    end
    pcall(database.write, "gptwin_v6_" .. tostring(UI.cfgSlot:get()), t)
    pcall(database.flush)
    print("[gpt.win] config saved")
    pcall(client.notify, "gpt.win", "Config saved to slot " .. tostring(UI.cfgSlot:get()), 2, false)
end

loadCfg = function()
    local ok, cfg = pcall(database.read, "gptwin_v6_" .. tostring(UI.cfgSlot:get()))
    if not ok or type(cfg) ~= "table" then
        print("[gpt.win] no saved config")
        return
    end
    for k, v in pairs(cfg) do
        local el = UI[k]
        if el and not CFG_SKIP[k] then pcall(el.set, el, v, true) end
    end
    C.key = ""
    FG.dirty = true
    resetAAState()
    print("[gpt.win] config loaded")
    pcall(client.notify, "gpt.win", "Config loaded from slot " .. tostring(UI.cfgSlot:get()), 2, false)
end

resetAll = function()
    applyPreset("Default")
    for k in pairs(R) do R[k] = nil end
    pcall(plist.reset_all)
    pcall(rage.reset)
    RG.md = nil
    RG.hc = nil
    stopOff()
    print("[gpt.win] reset")
end

local function saveLearn()
    for _, st in pairs(R) do
        if st.name then NAMEDB[st.name] = { rstat = st.rstat } end
    end
    pcall(database.write, "gptwin_learn", { gr = GR, names = NAMEDB })
    pcall(database.flush)
end

events.on_tick(function(_)
    K.perfOn = UI.perfOn:get()
    local tc = globals.tickcount()
    local now = globals.curtime()

    syncClantag()
    safe("autosave", K.autoSaveTick, now)

    local me = lp()
    if not alive(me) then
        if S.stopped then stopOff() end
        UW.active = false
        FG.evading = false
        S.wasDead = true
        return
    end

    local hp = entity.get_player_health(me) or 100
    if S.wasDead then
        S.wasDead = false
        S.hp = hp
    end
    if hp < S.hp and UI.reactive:get() then
        A.reactUntil = tc + UI.reactHold:get()
    end
    S.hp = hp

    if UI.killOn:get() and kbOn(UI.killKey) then
        if not K.killed then
            K.killed = true
            stopOff()
            resetAAState()
            pcall(plist.reset_all)
            pcall(rage.reset)
            RG.md = nil
            RG.hc = nil
            FB.baim = false
            FB.safe = false
            S.aaWas = false
        end
        return
    end
    K.killed = false

    local eye = eyePos()
    refreshNm(tc)

    local evading = safe("fire", fireGuard, tc) or false
    local uw = safe("wallbang", ultraWallbang, tc, eye) or false
    local lethal = safe("stop", stopLogic, tc, eye, uw, evading) or false

    local fh = UI.fhOn:get() and kbOn(UI.fhKey)
    local md, hc = nil, nil
    if fh or lethal then md, hc = 1, 1 end
    if uw then
        md = md or UI.uwMin:get()
        hc = math.min(hc or 100, UI.uwHC:get())
    end
    if UI.jsOn:get() and isScout() and not movement.is_grounded(me) then
        hc = math.min(hc or 100, UI.jsHC:get())
    end
    if UI.mdOn:get() and kbOn(UI.mdKey) then md = md or UI.mdVal:get() end
    local sr = safe("smart", K.smartRage, eye)
    if sr then
        if sr.md then md = md or sr.md end
        if sr.hc then hc = hc and math.min(hc, sr.hc) or sr.hc end
    end
    local nz = safe("zeus", K.v12Zeus, eye)
    if nz then
        md = nz.md
        hc = nz.hc
    end
    if K.inst.active then hc = hc and math.min(hc, UI.instHc:get()) or UI.instHc:get() end
    applyRage(md, hc)
    safe("force", applyForce)
    safe("priority", updatePriority, tc)
    safe("hitsound", syncHitsound)
    safe("peek", peekAssist)
    safe("xmods", K.xTick, tc, now, eye, me)
    safe("inst", K.instTick, tc, eye)
    safe("dodge", K.dgTick, tc, now, eye, me)
    safe("aipeek", K.aiTick, tc, now, eye, me)
    safe("v12", K.v12Tick, tc, eye)
    safe("v13", K.v13Tick, tc, now, me)
    safe("v16", K.v16Tick, tc)
    safe("phtick", K.phTick, tc, now, me)

    if UI.autoDt:get() and kbOn(UI.autoDtKey) and eye then
        local t = rage.get_target()
        if t and t.player and alive(t.player) then
            local ep = entity.get_player_position(t.player)
            if ep and clear(eye, ep, t.player)
                and rage.is_double_tap_charged()
                and not rage.is_double_tap_active()
                and not rage.is_double_tap_shifting()
                and tc - ADT.last >= UI.autoDtGap:get() then
                ADT.last = tc
                pcall(rage.shift_ticks, 14, true)
                aa.unchoke()
            end
        end
    end

    if UI.peekUnchoke:get() and eye and tc % 2 == 0 then
        local t = rage.get_target()
        if t and t.player and alive(t.player) then
            local ep = entity.get_player_position(t.player)
            if ep and clear(eye, ep, t.player) and aa.is_fake_lag_choking() then
                pcall(aa.unchoke)
            end
        end
    end

    if UI.aaOn:get() then
        safe("threat", updateThreat, tc)
        local plan = safe("plan", planAA, tc, now)
        if plan then
            safe("xplan", K.xPlanMod, plan, tc, now)
            safe("instplan", K.instPlan, plan)
            safe("x2plan", K.x2PlanMod, plan, tc, now)
            safe("dgplan", K.dgPlan, plan, now)
            safe("phplan", K.phPlan, plan, tc, now)
            safe("aa", applyAA, plan)
            safe("phpost", K.phPost)
        end
        S.aaWas = true
    elseif S.aaWas then
        resetAAState()
        S.aaWas = false
        A.ovr = false
        A.def = false
        T.on = false
        GH.on = false
        PN.active = false
        A.owner = "AA"
    end

    local useRes = UI.resOn:get()
    local hb = UI.scanHB:get()
    if (S.fhWas and not fh) or (S.hbWas and not hb) or (S.resWas and not useRes) then
        plist.reset_all()
    end
    S.fhWas = fh
    S.hbWas = hb
    S.resWas = useRes

    if useRes or fh or hb then
        for _, p in ipairs(getEnemies()) do
            if alive(p) and not K.lodSkip(p, eye, tc, fh) then safe("resolver", resolveEnemy, p, tc, eye, useRes, fh or K.xAutoFh(p)) end
        end
    end
end)

local function slotFromEvent(e)
    if not e then return nil end
    if type(e.target) == "number" then return e.target end
    if e.player ~= nil then return entity.get_player_slot(e.player) end
    return nil
end

client.set_event_callback("aim_fire", function(e)
    local tc = globals.tickcount()
    if S.stopped and tc >= S.holdTo and not UW.active then stopOff() end
    if UI.hsOn:get() and not rage.is_double_tap_active() and not rage.is_double_tap_shifting() then
        pcall(rage.shift_ticks, UI.hsTicks:get(), false)
        pcall(aa.unchoke)
    end
    if UI.peekOn:get() and PK.origin then PK.ret = true end
    if UI.shotFlip:get() then A.flipInv = true end
    local slot = slotFromEvent(e)
    local st = slot ~= nil and R[slot] or nil
    if st and e and e.id ~= nil then
        st.fired[e.id] = { off = st.lastOff, state = st.lastState, reason = st.reason, par = tc % 2 }
        st.firedN = st.firedN + 1
        if st.firedN > 24 then
            st.fired = {}
            st.firedN = 0
        end
    end
end)

client.set_event_callback("aim_hit", function(e)
    onHit()
    local slot = slotFromEvent(e)
    local st = slot ~= nil and R[slot] or nil
    if st then
        local rec = e and e.id ~= nil and st.fired[e.id] or nil
        local off = rec and rec.off or st.lastOff
        local state = rec and rec.state or st.lastState
        st.miss = 0
        st.bad = {}
        st.lastHit = off
        st.mem[state] = off
        st.memN[state] = (st.memN[state] or 0) + 1
        if UI.learn:get() then
            bump(st.stat, bucket(off), true)
            if rec then
                local g = groupOf(rec.reason)
                bump(st.rstat, g, true)
                bump(GR, g, true)
            end
        end
        if rec and rec.par ~= nil then st.par[rec.par] = off end
        K.v5Hit(st, off, state)
        if UI.logOn:get() then
            pcall(client.log, string.format("[gpt.win] HIT slot %s %s dmg %s | %s %d", tostring(slot), tostring(e and e.hitbox), tostring(e and e.damage), tostring(rec and rec.reason or st.reason), math.floor(off + 0.5)))
        end
        if rec then st.fired[e.id] = nil end
    end
end)

client.set_event_callback("aim_miss", function(e)
    local slot = slotFromEvent(e)
    local st = slot ~= nil and R[slot] or nil
    if st then K.v5Miss(st, e) end
    if st and (e.reason == nil or e.reason == "resolver") then
        local rec = e.id ~= nil and st.fired[e.id] or nil
        local off = rec and rec.off or st.lastOff
        local state = rec and rec.state or st.lastState
        st.miss = st.miss + 1
        st.stage = (st.stage % #BRUTE) + 1
        st.lastMiss = off
        pushBad(st, off, globals.tickcount())
        if st.mem[state] ~= nil and math.abs(st.mem[state] - off) < 8 then
            st.mem[state] = nil
            st.memN[state] = 0
        end
        if UI.learn:get() then
            bump(st.stat, bucket(off), false)
            if rec then
                local g = groupOf(rec.reason)
                bump(st.rstat, g, false)
                bump(GR, g, false)
            end
        end
        if rec and rec.par ~= nil and st.par[rec.par] ~= nil and math.abs(st.par[rec.par] - off) < 8 then
            st.par[rec.par] = nil
        end
        if UI.logOn:get() then
            pcall(client.log, string.format("[gpt.win] MISS slot %s %s | %s %d | miss %d", tostring(slot), tostring(e and e.reason), tostring(rec and rec.reason or st.reason), math.floor(off + 0.5), st.miss))
        end
        if rec then st.fired[e.id] = nil end
    end
end)

client.set_event_callback("round_start", function(_)
    saveLearn()
    for k in pairs(R) do
        local st = R[k]
        st.miss = 0
        st.stage = 1
        st.bad = {}
        st.fired = {}
        st.firedN = 0
        st.mem = {}
        st.memN = {}
        st.lastMiss = nil
        st.hist = {}
        K.v5Round(st)
    end
    IQ.target = nil
    UW.target = nil
    UW.holdTo = -100
    PK.ret = false
    FG.dirty = true
    FS.yaw = nil
    plist.reset_all()
end)

client.set_event_callback("aim_hit", function(e)
    K.stat.hits = K.stat.hits + 1
    K.round.h = K.round.h + 1
    K.tunerRecord(true)
    local box = tostring((e and e.hitbox) or "?")
    K.stat.byBox[box] = (K.stat.byBox[box] or 0) + 1
    K.bumpEnemy(slotFromEvent(e), true)
    if UI.logHud:get() then
        local slot = slotFromEvent(e)
        K.pushLog(string.format("HIT %s %s %s", K.slotName(slot), tostring(e and e.hitbox or "?"), tostring(e and e.damage or "?")), 120, 255, 160)
    end
end)

client.set_event_callback("aim_miss", function(e)
    K.stat.misses = K.stat.misses + 1
    K.round.m = K.round.m + 1
    K.bumpEnemy(slotFromEvent(e), false)
    local r = tostring((e and e.reason) or "unknown")
    K.stat.byMiss[r] = (K.stat.byMiss[r] or 0) + 1
    if r == "resolver" then K.tunerRecord(false) end
    if UI.logHud:get() then
        local slot = slotFromEvent(e)
        K.pushLog(string.format("MISS %s %s", K.slotName(slot), r), 255, 110, 130)
    end
end)

client.set_event_callback("round_start", function(_)
    local r = K.round
    if UI.roundNote:get() and r.h + r.m > 0 then
        pcall(client.notify, "gpt.win", string.format("Last round: %d hit / %d miss", r.h, r.m), 2.5, false)
    end
    r.h = 0
    r.m = 0
end)

K.x = { shotAt = -100, burstAt = -100, pulseAt = 0, threatWas = false, marks = {}, afh = {}, spreadStreak = 0 }
K.r6Cal = {}

K.xMark = function(name)
    K.x.marks[name] = globals.curtime()
end

K.xTags = function(now)
    local out = ""
    for k, t in pairs(K.x.marks) do
        if now - t < 0.6 then out = out .. "[" .. k .. "] " end
    end
    return out
end

K.xTick = function(tc, now, eye, me)
    local X = K.x
    local hrp = rootPart()
    local charged = rage.is_double_tap_charged()

    if UI.xBurst:get() then
        if T.on and not X.threatWas and charged and now - X.burstAt >= UI.xBurstCd:get() then
            X.burstAt = now
            pcall(rage.shift_ticks, 14)
            pcall(aa.unchoke)
            K.xMark("BURST")
        end
    end
    X.threatWas = T.on

    if UI.xPulse:get() and not T.on and charged and not rage.is_double_tap_shifting() then
        if now - X.pulseAt >= UI.xPulseInt:get() then
            X.pulseAt = now
            pcall(rage.shift_ticks, 8)
            pcall(aa.unchoke)
            K.xMark("PULSE")
        end
    end

    if UI.xAir:get() and hrp and eye and not movement.is_grounded(me) then
        local t = K.sorted(eye)[1]
        if t and alive(t) then
            local ep = entity.get_player_position(t)
            if ep and clear(eye, ep, t) then
                zeroVel()
                K.xMark("AIR")
            end
        end
    end

    if UI.xSpread:get() and X.spreadStreak >= 3 then
        S.holdTo = math.max(S.holdTo, tc + UI.xSpreadHold:get())
        X.spreadStreak = 0
        K.xMark("SPREAD")
    end

    if UI.xStrafe:get() and hrp and tc % UI.xStrafeInt:get() == 0 and not S.stopped and not FG.evading then
        local v = hrp.AssemblyLinearVelocity
        local flat = Vector3.new(v.X, 0, v.Z)
        if flat.Magnitude > 10 then
            local a = (math.random() * 2 - 1) * UI.xStrafeAmp:get()
            local nv = K.rotY(flat, a)
            pcall(function() hrp.AssemblyLinearVelocity = Vector3.new(nv.X, v.Y, nv.Z) end)
            K.xMark("STRAFE")
        end
    end

    local danger = T.on or PN.active
    if hrp and eye and danger and not S.stopped and not FG.evading then
        local near = nil
        local npos = nil
        if UI.xJiggle:get() or (UI.xRetreat:get() and S.hp <= UI.xRetreatHp:get()) then
            near = K.sorted(eye)[1]
            npos = near and entity.get_player_position(near)
        end
        if npos then
            local pos = hrp.Position
            local to = Vector3.new(npos.X - pos.X, 0, npos.Z - pos.Z)
            if UI.xRetreat:get() and S.hp <= UI.xRetreatHp:get() and to.Magnitude > 0.1 and to.Magnitude < 220 then
                local dir = K.escape(pos, (to * -1).Unit)
                local sp = UI.xRetreatSpeed:get()
                pcall(function()
                    local v = hrp.AssemblyLinearVelocity
                    hrp.AssemblyLinearVelocity = Vector3.new(dir.X * sp, v.Y, dir.Z * sp)
                end)
                K.xMark("RETREAT")
            elseif UI.xJiggle:get() and to.Magnitude > 1 then
                local side = Vector3.new(to.Z, 0, -to.X).Unit
                local phase = math.floor(tc / UI.xJiggleInt:get()) % 2
                local dir = (phase == 0) and side or (side * -1)
                local sp = UI.xJiggleSpeed:get()
                pcall(function()
                    local v = hrp.AssemblyLinearVelocity
                    hrp.AssemblyLinearVelocity = Vector3.new(dir.X * sp, v.Y, dir.Z * sp)
                end)
                K.xMark("JIGGLE")
            end
        end
    end
end

K.xPlanMod = function(P, tc, now)
    if UI.xRecharge:get() then
        local ch = rage.get_double_tap_charge() or 14
        if ch < 14 and not T.on and not A.def then
            P.lagLimit = math.min(P.lagLimit, UI.xRechargeLag:get())
            K.xMark("RECHG")
        end
    end
    if UI.xShotPitch:get() and tc - K.x.shotAt <= UI.xShotTicks:get() then
        P.pitch = (tc % 2 == 0) and "Up" or "Down"
    end
    if UI.xOverload:get() and tc % UI.xOverEvery:get() == 0 then
        P.limit = math.random(58, 86)
    end
    if UI.xShield:get() and (T.on or PN.active) then
        local amp = UI.xShieldAmp:get()
        P.yaw = P.yaw + ((tc % 2 == 0) and amp or -amp)
        K.xMark("SHIELD")
    end
end

K.xAutoFh = function(p)
    if not UI.xAutoFh:get() then return false end
    local slot = entity.get_player_slot(p) or p
    local st = R[slot]
    local on = false
    if st and st.miss >= UI.xAutoFhMiss:get() then
        local hp = entity.get_player_health(p) or 100
        on = hp <= UI.xAutoFhHp:get()
    end
    K.x.afh[slot] = on
    if on then K.xMark("AUTOFH") end
    return on
end

K.xFhAngle = function(st)
    if st and UI.xAutoFh:get() and st.miss >= UI.xAutoFhMiss:get() then
        local seq = { 180, 120, -120, 90, -90, 60, -60, 0 }
        return seq[(st.miss % #seq) + 1]
    end
    return UI.fhAngle:get()
end

K.r6State = function(st)
    local W = st.v6
    if not W then
        W = {
            fired = {}, firedN = 0, ring = {}, ringTick = -1, bias = 0, biasN = 0,
            shotAt = -100, s0 = 0, flipYes = 0, flipNo = 0, flipOpen = false,
            hb = {}, hbSet = "all", fam = {}, lastAnim = 0,
            lastPos = nil, still = 0, choke = 0,
        }
        st.v6 = W
    end
    return W
end

K.r6Median = function(W, tc, animOff)
    if W.ringTick ~= tc then
        W.ringTick = tc
        local r = W.ring
        r[#r + 1] = animOff
        local n = UI.r6Win:get()
        while #r > n do table.remove(r, 1) end
    end
    if #W.ring < 3 then return nil end
    local tmp = {}
    for i = 1, #W.ring do tmp[i] = W.ring[i] end
    table.sort(tmp)
    return tmp[math.floor((#tmp + 1) / 2)]
end

K.r6Enhance = function(list, st, p, tc, now, vis, animOff, inf, speed, stateKey, profile)
    if profile or not UI.r6On:get() then return list end
    local W = K.r6State(st)
    local learn = UI.learn:get()
    local rate = UI.learnRate:get() / 50
    local w6 = UI.r6Weight:get() / 100
    local span = UI.banTime:get() * 64

    local function add(off, reason, base)
        if type(off) ~= "number" then return end
        off = clampN(norm(off), -86, 86)
        local c = { off = off, reason = reason, score = base * w6, sup = 0 }
        if learn then
            local g = groupOf(reason)
            local gp = globalPrior(g)
            local rs = st.rstat[g]
            local rp = gp
            if rs then rp = (rs.h + 4 * gp) / (rs.h + rs.m + 4) end
            c.score = c.score + (rp - 0.5) * 60 * rate
        end
        if isBad(st, c.off, tc, span) then c.score = c.score - 70 end
        for _, e in ipairs(list) do
            if math.abs(e.off - off) < 3 then
                if c.score > e.score then
                    e.score = c.score
                    e.reason = reason
                end
                return
            end
        end
        list[#list + 1] = c
    end

    local med = K.r6Median(W, tc, animOff)
    if UI.r6Med:get() and med and math.abs(med) >= 10 then
        add(med, "med", 66)
    end

    if UI.r6Bias:get() and W.biasN >= 2 and math.abs(W.bias) >= 4 then
        add(animOff + W.bias, "bias", 68 + math.min(W.biasN, 6) * 2)
    end

    if UI.r6Flip:get() then
        if W.flipOpen then
            local cur = v5Sign(animOff)
            if cur ~= 0 and W.s0 ~= 0 and cur ~= W.s0 then
                W.flipYes = W.flipYes + 1
                W.flipOpen = false
            elseif tc - W.shotAt >= 12 then
                W.flipNo = W.flipNo + 1
                W.flipOpen = false
            end
        end
        local tot = W.flipYes + W.flipNo
        if tot >= 3 and W.flipYes / tot >= 0.6 and tc - W.shotAt <= 3 and st.lastOff ~= nil then
            add(-st.lastOff, "flipshot", 92)
        end
    end

    if UI.r6Choke:get() then
        local pos = entity.get_player_position(p)
        if pos and W.lastPos then
            local d = (pos - W.lastPos).Magnitude
            if d < 0.02 and speed > 5 then
                W.still = W.still + 1
            else
                if W.still >= 2 then W.choke = math.min(1, W.choke + 0.3) end
                W.still = 0
            end
            W.choke = W.choke * 0.98
        end
        W.lastPos = pos
        if W.choke > 0.5 then
            for _, c in ipairs(list) do
                if c.reason == "anim" then
                    c.score = c.score - 8
                elseif c.reason == "med" then
                    c.score = c.score + 8
                end
            end
        end
    end

    if UI.r6State:get() and learn then
        local row = W.fam[stateKey]
        if row then
            for _, c in ipairs(list) do
                local s = row[v5Family(c.reason)]
                if s and s.h + s.m >= 2 then
                    c.score = c.score + ((s.h + 1) / (s.h + s.m + 2) - 0.5) * 40 * rate
                end
            end
        end
    end

    if UI.r6Duck:get() and stateKey == "Duck" then
        for _, c in ipairs(list) do
            if math.abs(c.off) > 60 then c.score = c.score - 12 end
        end
    end

    W.lastAnim = animOff
    table.sort(list, function(a, b) return a.score > b.score end)
    return list
end

K.r6Hitbox = function(st, p, profile)
    if not UI.r6On:get() or not UI.r6Hb:get() or profile or st.hbFb then return end
    local W = K.r6State(st)
    local need = UI.r6Hbmin:get()
    local hd = W.hb.head
    local bh, bm = 0, 0
    for _, k in ipairs({ "chest", "pelvis" }) do
        local s = W.hb[k]
        if s then
            bh = bh + s.h
            bm = bm + s.m
        end
    end
    local want = "all"
    if hd and hd.h + hd.m >= need then
        local hr = hd.h / (hd.h + hd.m)
        local br = (bh + bm) > 0 and (bh / (bh + bm)) or 0.5
        if hr < 0.2 and br >= 0.4 then want = "body" end
    end
    if want == "body" and globals.tickcount() % 8 == 0 then
        pcall(plist.set, p, "Override hitboxes", { "chest", "pelvis" })
    end
    if want ~= W.hbSet then
        W.hbSet = want
        if want == "body" then
            pcall(plist.set, p, "Override hitboxes", { "chest", "pelvis" })
        else
            pcall(plist.set, p, "Override hitboxes", { "head", "chest", "pelvis" })
        end
    end
end

K.r6Calib = function(st, conf)
    if not UI.r6On:get() or not UI.r6Calib:get() then return conf end
    local bin = math.min(4, math.floor(conf / 20))
    local c = K.r6Cal[bin]
    if c and c.h + c.m >= 6 then
        local pr = (c.h + 1) / (c.h + c.m + 2) * 100
        return conf * 0.5 + pr * 0.5
    end
    return conf
end

K.r6Outcome = function(st, W, rec, e, hit)
    local hbn = e and e.hitbox and string.lower(tostring(e.hitbox)) or nil
    if hbn then
        local s = W.hb[hbn]
        if not s then
            s = { h = 0, m = 0 }
            W.hb[hbn] = s
        end
        if hit then s.h = s.h + 1 else s.m = s.m + 1 end
    end
    if not rec then return end
    if hit and rec.off ~= nil then
        local err = rec.off - rec.anim
        if math.abs(err) <= 40 then
            W.bias = W.bias * 0.7 + err * 0.3
            W.biasN = W.biasN + 1
        end
    end
    if hit or e.reason == nil or e.reason == "resolver" or e.reason == "spread" then
        local fam = v5Family(rec.reason)
        local row = W.fam[rec.state]
        if not row then
            row = {}
            W.fam[rec.state] = row
        end
        local s = row[fam]
        if not s then
            s = { h = 0, m = 0 }
            row[fam] = s
        end
        if hit then s.h = s.h + 1 else s.m = s.m + 1 end
        local bin = math.min(4, math.floor((rec.conf or 0) / 20))
        if e.reason == "spread" then bin = nil end
        if bin then
            local c = K.r6Cal[bin]
            if not c then
                c = { h = 0, m = 0 }
                K.r6Cal[bin] = c
            end
            if hit then c.h = c.h + 1 else c.m = c.m + 1 end
        end
    end
    if e.id ~= nil then W.fired[e.id] = nil end
end

client.set_event_callback("aim_fire", function(e)
    local tc = globals.tickcount()
    K.x.shotAt = tc
    local slot = slotFromEvent(e)
    local st = slot ~= nil and R[slot] or nil
    if not st then return end
    local W = K.r6State(st)
    W.shotAt = tc
    W.s0 = v5Sign(W.lastAnim or 0)
    W.flipOpen = true
    if e and e.id ~= nil then
        W.fired[e.id] = { anim = W.lastAnim or 0, off = st.lastOff, reason = st.reason, state = st.lastState, conf = st.conf }
        W.firedN = W.firedN + 1
        if W.firedN > 24 then
            W.fired = {}
            W.firedN = 0
        end
    end
end)

client.set_event_callback("aim_hit", function(e)
    K.x.spreadStreak = 0
    local slot = slotFromEvent(e)
    local st = slot ~= nil and R[slot] or nil
    if not st then return end
    local W = K.r6State(st)
    local rec = e and e.id ~= nil and W.fired[e.id] or nil
    K.r6Outcome(st, W, rec, e or {}, true)
end)

client.set_event_callback("aim_miss", function(e)
    if e and e.reason == "spread" then
        K.x.spreadStreak = K.x.spreadStreak + 1
    else
        K.x.spreadStreak = 0
    end
    local slot = slotFromEvent(e)
    local st = slot ~= nil and R[slot] or nil
    if not st then return end
    local W = K.r6State(st)
    local rec = e and e.id ~= nil and W.fired[e.id] or nil
    K.r6Outcome(st, W, rec, e or {}, false)
end)

client.set_event_callback("round_start", function(_)
    for _, st in pairs(R) do
        local W = st.v6
        if W then
            W.bias = W.bias * 0.5
            W.flipOpen = false
            W.ring = {}
            W.fired = {}
            W.firedN = 0
            W.lastPos = nil
            W.still = 0
            W.choke = 0
        end
    end
    K.x.threatWas = false
    K.x.spreadStreak = 0
end)

K.x2 = { threatAt = -100, hpLast = 100, invUntil = -100, burstUntil = -100 }

K.x2PlanMod = function(P, tc, now)
    local X = K.x2
    if T.on and tc - X.threatAt > 60 then
        X.threatAt = tc
        X.burstUntil = tc + UI.x2LagTicks:get()
    end
    if not T.on then X.threatAt = math.min(X.threatAt, tc - 61) end
    if UI.x2Lag:get() and tc < X.burstUntil and not S.stopped then
        P.lagOn = true
        P.lagLimit = 14
        P.lagVar = 0
        K.xMark("LAGB")
    end
    if UI.x2Stand:get() and not T.on and not PN.active and not S.stopped then
        local sp = movement.get_speed(lp()) or 0
        if sp < 2 then
            local amp = UI.x2StandAmp:get()
            P.yaw = P.yaw + ((tc % 4 < 2) and amp or -amp)
        end
    end
    if UI.x2Pitch:get() and T.on then
        P.pitch = ({ "Up", "Down", "Zero" })[math.random(1, 3)]
        K.xMark("RPITCH")
    end
    local hp = S.hp
    if hp < X.hpLast and UI.x2Inv:get() then
        X.invUntil = tc + UI.x2InvHold:get()
        A.inv = not A.inv
    end
    X.hpLast = hp
    if UI.x2Inv:get() and tc < X.invUntil then
        if P.inv ~= nil then P.inv = not A.inv end
        K.xMark("INV")
    end
end

K.r7State = function(st)
    local W = st.v7
    if not W then
        W = { hits = {}, misses = {}, lastTc = -1 }
        st.v7 = W
    end
    return W
end

K.r7Enhance = function(list, st, p, tc, now, vis, animOff, inf, speed, stateKey, profile)
    if profile or not UI.r7On:get() then return list end
    local W = K.r7State(st)
    local w7 = UI.r7Weight:get() / 100
    local learn = UI.learn:get()
    local rate = UI.learnRate:get() / 50
    local span = UI.banTime:get() * 64

    local function add(off, reason, base)
        off = clampN(norm(off), -86, 86)
        local c = { off = off, reason = reason, score = base * w7, sup = 0 }
        if learn then
            local gp = globalPrior(groupOf(reason))
            c.score = c.score + (gp - 0.5) * 40 * rate
        end
        if isBad(st, c.off, tc, span) then c.score = c.score - 70 end
        for _, e in ipairs(list) do
            if math.abs(e.off - off) < 3 then
                if c.score > e.score then
                    e.score = c.score
                    e.reason = reason
                end
                return
            end
        end
        list[#list + 1] = c
    end

    if UI.r7Cluster:get() and #W.hits >= 3 then
        local lo, hi, sum = 999, -999, 0
        for _, h in ipairs(W.hits) do
            if h < lo then lo = h end
            if h > hi then hi = h end
            sum = sum + h
        end
        if hi - lo <= UI.r7ClusterSpan:get() then
            add(sum / #W.hits, "cluster", 99)
        end
    end

    if UI.r7Mirror:get() and #W.misses >= 2 then
        local a, b = W.misses[#W.misses], W.misses[#W.misses - 1]
        if a and b and a * b > 0 and math.abs(a - b) < 12 then
            add(-(a + b) / 2, "mirror", 74)
        end
    end

    if UI.r7Stand:get() and stateKey == "Stand" and speed < 3 and st.class == "static" then
        local z = 0
        for _, h in ipairs(W.hits) do
            if math.abs(h) < 12 then z = z + 1 end
        end
        if z >= 2 then add(0, "stand0", 80) end
    end

    table.sort(list, function(a, b) return a.score > b.score end)
    return list
end

K.r7Push = function(tbl, v, n)
    tbl[#tbl + 1] = v
    while #tbl > n do table.remove(tbl, 1) end
end

client.set_event_callback("aim_hit", function(e)
    local slot = slotFromEvent(e)
    local st = slot ~= nil and R[slot] or nil
    if not st then return end
    local W = K.r7State(st)
    local off = st.lastHit
    if type(off) == "number" then K.r7Push(W.hits, off, 5) end
    W.misses = {}
end)

client.set_event_callback("aim_miss", function(e)
    local slot = slotFromEvent(e)
    local st = slot ~= nil and R[slot] or nil
    if not st then return end
    if e and e.reason == "spread" then return end
    local W = K.r7State(st)
    if type(st.lastOff) == "number" then K.r7Push(W.misses, st.lastOff, 4) end
end)

client.set_event_callback("round_start", function(_)
    for _, st in pairs(R) do
        if st.v7 then
            st.v7.misses = {}
            if #st.v7.hits > 2 then
                st.v7.hits = { table.unpack(st.v7.hits, #st.v7.hits - 1, #st.v7.hits) }
            end
        end
    end
    K.x2.burstUntil = -100
end)

K.r8Add = function(list, st, tc, off, reason, base, w)
    if type(off) ~= "number" then return end
    off = clampN(norm(off), -86, 86)
    local c = { off = off, reason = reason, score = base * w, sup = 0 }
    if UI.learn:get() then
        c.score = c.score + (globalPrior(groupOf(reason)) - 0.5) * 40 * (UI.learnRate:get() / 50)
    end
    if isBad(st, c.off, tc, UI.banTime:get() * 64) then c.score = c.score - 70 end
    for _, e in ipairs(list) do
        if math.abs(e.off - off) < 3 then
            if c.score > e.score then
                e.score = c.score
                e.reason = reason
            end
            return
        end
    end
    list[#list + 1] = c
end

K.r8State = function(st)
    local W = st.v8
    if not W then
        W = {
            yawRing = {}, cycle = {}, jit = false, jitSide = 0, jitAmp = 58, cycOff = nil, cycAt = -100,
            prevYaw = nil, prevT = nil, yawRate = 0, prevPos = nil, prevVel = nil, prevPosT = nil,
            lcUntil = 0, defUntil = 0, torso = nil, torsoAt = -100, mvDelta = nil, mvAt = -100,
            side = 0, sideTick = -100, track = -1, brute = 1, lastEyeY = nil,
        }
        st.v8 = W
    end
    return W
end

K.r8Track = function(W, st, p, inf, an, tc, now, vis, speed)
    if W.track == tc then return end
    W.track = tc
    local dt = W.prevT and (now - W.prevT) or nil

    local ring = W.yawRing
    ring[#ring + 1] = { yaw = vis, t = now }
    if #ring > 6 then table.remove(ring, 1) end
    local maxD, sx, sy, n = 0, 0, 0, 0
    for _, r in ipairs(ring) do
        if now - r.t <= 0.18 then
            local d = math.abs(norm(vis - r.yaw))
            if d > maxD then maxD = d end
            local rad = math.rad(r.yaw)
            sx = sx + math.sin(rad)
            sy = sy + math.cos(rad)
            n = n + 1
        end
    end
    if n >= 2 and maxD >= 32 and maxD <= 165 then
        local mean = math.deg(math.atan2(sx / n, sy / n))
        local val = norm(vis - mean)
        W.jit = true
        W.jitSide = val >= 0 and 1 or -1
        W.jitAmp = clampN(maxD * 0.5, 22, 86)
        local cy = W.cycle
        cy[#cy + 1] = val
        if #cy > 8 then table.remove(cy, 1) end
        local len = #cy
        for _, k in ipairs({ 2, 3, 4, 5 }) do
            if len >= k + 2 and math.abs(norm(cy[len] - cy[len - k])) <= 14 and math.abs(norm(cy[len - 1] - cy[len - 1 - k])) <= 14 then
                W.cycOff = clampN(cy[len - k + 1], -86, 86)
                W.cycAt = now
                break
            end
        end
    else
        W.jit = false
        W.jitSide = 0
    end

    if W.prevYaw and dt and dt > 0.001 then
        local d = norm(vis - W.prevYaw)
        if not W.jit and math.abs(d) >= 6 and math.abs(d) < 85 and dt < 0.15 then
            W.yawRate = W.yawRate * 0.55 + (d / dt) * 0.45
        else
            W.yawRate = W.yawRate * 0.5
        end
        local an2 = st.anNow
        local pitch = an2 and an2.eye_angles_x
        if (math.abs(d) >= 110 and dt < 0.09) or (type(pitch) == "number" and math.abs(pitch) > 90) then
            W.defUntil = now + 0.5
        end
    end
    W.prevYaw, W.prevT = vis, now

    local pos = entity.get_player_position(p)
    local okV, vel = pcall(movement.get_velocity, p)
    if not okV then vel = nil end
    if pos and W.prevPos and W.prevPosT and vel ~= nil then
        local d2 = now - W.prevPosT
        if d2 >= 0.01 and d2 <= 0.25 then
            local pred = W.prevPos + (W.prevVel or Vector3.new(0, 0, 0)) * d2
            local mag = (pos - pred).Magnitude
            if mag > 2.2 and mag < 35 then W.lcUntil = now + 0.35 end
        end
    end
    if pos then
        W.prevPos, W.prevVel, W.prevPosT = pos, vel, now
    end

    if speed > 10 and type(an.torso_yaw) == "number" then
        local v = norm(an.torso_yaw - vis)
        if math.abs(v) >= 18 and math.abs(v) <= 86 then
            W.torso, W.torsoAt = v, now
        end
    end
    if speed > 8 and type(an.goal_feet_yaw) == "number" then
        local v = norm(an.goal_feet_yaw - vis)
        if math.abs(v) >= 14 and math.abs(v) <= 86 then
            W.mvDelta, W.mvAt = v, now
        end
    end

    if UI.r8Stock:get() and tc - W.sideTick >= 4 then
        W.sideTick = tc
        local ok, info = pcall(rage.get_resolver_info, p)
        if ok and type(info) == "table" and type(info.side) == "number" then
            W.side = info.side
        end
    end
end

K.r8Enhance = function(list, st, p, tc, now, vis, animOff, inf, speed, stateKey, profile)
    if profile or not UI.r8On:get() then return list end
    local an = st.anNow
    if not an then return list end
    local W = K.r8State(st)
    K.r8Track(W, st, p, inf, an, tc, now, vis, speed)
    local w = UI.r8Weight:get() / 100
    local off0 = UI.r8Offset:get()
    local function add(o, r, b) K.r8Add(list, st, tc, o, r, b, w) end

    if UI.r8Jit:get() then
        if W.cycOff ~= nil and now - W.cycAt < 0.30 then add(W.cycOff, "cyc", 82) end
        if W.jit and W.jitSide ~= 0 then
            add(W.jitSide * math.min(off0, W.jitAmp), "jsd", 72)
            add(W.jitSide * off0, "jsd2", 58)
        end
    end

    if UI.r8Move:get() then
        if W.torso ~= nil and now - W.torsoAt < 0.35 then add(W.torso, "torso", 70) end
        if stateKey == "Stand" and W.mvDelta ~= nil and now - W.mvAt < 3.5 then add(W.mvDelta, "lastmove", 62) end
    end

    if UI.r8Extrap:get() and not W.jit and math.abs(W.yawRate) >= 70 then
        local lat = clampN((client.latency() or 0.04) * 0.5 + 0.025, 0.025, 0.10)
        add((st.mem[stateKey] or animOff) + W.yawRate * lat, "extrap", 66)
    end

    if UI.r8Stock:get() and W.side ~= 0 then
        add(W.side * off0, "stock", 64)
        for _, c in ipairs(list) do
            if c.off * W.side > 0 and math.abs(math.abs(c.off) - off0) < 6 then c.score = c.score + 6 end
        end
    end

    if UI.r8Lc:get() and now < W.lcUntil then
        for _, c in ipairs(list) do
            if c.reason == "anim" or c.reason == "torso" or c.reason == "lastmove" then c.score = c.score - 15 end
        end
        K.xMark("LC")
    end

    if UI.r8Def:get() and now < W.defUntil then
        for _, c in ipairs(list) do
            if c.reason == "anim" or c.reason == "lby" then c.score = c.score - 10 end
        end
        local seq = { off0, -off0, 86, -86, 68, -68, 35, -35, 0 }
        if st.miss > 0 then W.brute = (W.brute % #seq) + 1 end
        local pick = seq[W.brute]
        add(pick, "brute8", 78)
        if W.side ~= 0 then add(W.side * off0, "stock", 70) end
        K.xMark("DEF")
    end

    table.sort(list, function(a, b) return a.score > b.score end)
    return list
end

K.dg = { lastShift = -100, lastShot = -100, chokeUntil = 0, hurt = false, exposed = false, wasExposed = false, nextCheck = 0, hpLast = 100 }

K.dgExposed = function(eye)
    local rng = UI.dgRange:get()
    for _, e in ipairs(getEnemies()) do
        if alive(e) then
            local hp = hitboxPos(e, "head")
            if hp and (hp - eye).Magnitude <= rng and clear(hp, eye, nil) then return true end
        end
    end
    return false
end

K.dgTick = function(tc, now, eye, me)
    local D = K.dg
    if S.hp < D.hpLast and UI.dgHurt:get() then D.hurt = true end
    D.hpLast = S.hp
    if not UI.dgOn:get() or not eye then return end
    if now >= D.nextCheck then
        D.nextCheck = now + 0.06
        D.exposed = K.dgExposed(eye)
    end
    local rising = D.exposed and not D.wasExposed
    D.wasExposed = D.exposed
    local want = false
    if UI.dgPeek:get() and rising then want = true end
    if D.hurt then want = true end
    if UI.dgLoop:get() and D.exposed then want = true end
    if kbOn(UI.dgKey) then want = true end
    if not want then return end
    if S.stopped or UW.active or (now - D.lastShot) < 0.30 or (now - D.lastShift) < 0.35 then return end
    local ch = rage.get_double_tap_charge() or 0
    if ch < UI.dgCharge:get() then return end
    local ok, res = pcall(rage.shift_ticks, 14, false)
    if ok and res == true then
        D.lastShift = now
        D.chokeUntil = now + UI.dgChoke:get() / 1000
        D.hurt = false
        K.xMark("DODGE")
    end
end

K.dgPlan = function(P, now)
    if UI.dgOn:get() and now < K.dg.chokeUntil then
        P.lagOn = true
        P.lagLimit = 14
        P.lagVar = 0
    end
end

K.ai = { origin = nil, ret = false, goal = nil, scanTc = -100, wasKey = false, fireTc = -100, state = "idle" }

K.aiScan = function(hrp, eye, tc)
    local A2 = K.ai
    local target = K.sorted(eye)[1]
    if not target or not alive(target) then return nil end
    local pos = hrp.Position
    local minD = UI.aiMin:get()
    local hb = UI.aiHead:get() and "head" or "chest"
    local dist = UI.aiDist:get()
    local step = UI.aiStep:get()
    local best, bestD = nil, 1e9
    for a = 0, 315, 45 do
        local dir = K.rotY(Vector3.new(0, 0, 1), a)
        local d = step
        while d <= dist do
            local cand = pos + dir * d
            local frac = trace.line(pos + Vector3.new(0, 2, 0), cand + Vector3.new(0, 2, 0))
            if frac < 0.99 then break end
            local dm = dmgTo(eye + dir * d, target, hb)
            if dm >= minD then
                local fin = d
                if UI.aiRefine:get() and step > 1 then
                    local dd = d - step + 1
                    while dd < d do
                        if dmgTo(eye + dir * dd, target, hb) >= minD then
                            fin = dd
                            break
                        end
                        dd = dd + 1
                    end
                end
                if fin < bestD then
                    best, bestD = pos + dir * fin, fin
                end
                break
            end
            d = d + step
        end
    end
    return best, target, hb
end

K.aiTick = function(tc, now, eye, me)
    local A2 = K.ai
    local hrp = rootPart()
    local down = UI.aiOn:get() and kbOn(UI.aiKey)
    if not down or not hrp or not eye then
        A2.origin, A2.ret, A2.goal, A2.state, A2.wasKey, A2.teled = nil, false, nil, "idle", false, false
        return
    end
    if not A2.wasKey then
        A2.wasKey = true
        A2.origin = hrp.Position
        A2.state = "scan"
    end
    local spd = UI.aiSpeed:get()
    if A2.ret then
        if not A2.teled then
            A2.teled = true
            if UI.aiTele:get() and rage.is_double_tap_charged() then pcall(aa.force_teleport) end
        end
        if UI.aiWait:get() and (rage.is_double_tap_shifting() or tc - A2.fireTc < 4) then
            if UI.aiBrake:get() then zeroVel() end
            return
        end
        local d = A2.origin - hrp.Position
        if d.Magnitude < 1.2 then
            A2.ret = false
            A2.state = "scan"
            if UI.aiBrake:get() then zeroVel() end
        else
            local stepV = d.Magnitude > spd and d.Unit * spd * 2 or d
            pcall(function() hrp.CFrame = hrp.CFrame + stepV end)
            K.xMark("AIRET")
        end
        return
    end
    local target = K.sorted(eye)[1]
    local here = 0
    if target and alive(target) then
        here = dmgTo(eye, target, UI.aiHead:get() and "head" or "chest")
    end
    if here >= UI.aiMin:get() then
        A2.state = "ready"
        A2.goal = nil
        if UI.aiBrake:get() then zeroVel() end
        K.xMark("AIPEEK")
        return
    end
    if tc - A2.scanTc >= 4 or not A2.goal then
        A2.scanTc = tc
        A2.goal = K.aiScan(hrp, eye, tc)
    end
    if A2.goal then
        local d = A2.goal - hrp.Position
        local flat = Vector3.new(d.X, 0, d.Z)
        if flat.Magnitude > 0.6 then
            local stepV = flat.Magnitude > spd * 2 and flat.Unit * spd * 2 or flat
            pcall(function() hrp.CFrame = hrp.CFrame + stepV end)
            A2.state = "move"
            K.xMark("AIMOVE")
        end
    end
end

client.set_event_callback("aim_fire", function(_)
    K.dg.lastShot = globals.curtime()
    if K.ai.origin ~= nil and UI.aiOn:get() then
        K.ai.ret = true
        K.ai.teled = false
        K.ai.fireTc = globals.tickcount()
    end
end)

client.set_event_callback("round_start", function(_)
    K.dg.hurt = false
    K.dg.chokeUntil = 0
    K.ai.origin, K.ai.ret, K.ai.goal = nil, false, nil
end)

client.set_event_callback("aim_hit", function(e) safe("v12hit", K.v12Hit, e) end)
K.mkGate = function(n)
    local c = 0
    return function()
        c = c + 1
        return c % n == 0 or not UI.liteMode:get()
    end
end

K.g12 = K.mkGate(2)
K.g13 = K.mkGate(2)
K.g14 = K.mkGate(2)
K.g16 = K.mkGate(2)
client.set_event_callback("paint", function(_) if K.g12() then safe("v12paint", K.v12Paint) end end)
client.set_event_callback("shutdown", function() safe("v12down", K.v12Shutdown) end)

client.set_event_callback("aim_fire", function(e) safe("v13fire", K.v13Fire, e) end)
client.set_event_callback("aim_hit", function(_) K.v13Result("hit") end)
client.set_event_callback("aim_miss", function(e)
    local r = tostring((e and e.reason) or "other")
    K.v13Result((r == "resolver" or r == "spread" or r == "occlusion") and r or "other")
end)
client.set_event_callback("paint", function(_) if K.g13() then safe("v13paint", K.v13Paint) end end)
client.set_event_callback("shutdown", function() safe("v13down", K.v13Shutdown) end)

client.set_event_callback("aim_hit", function(e) safe("v14hit", K.v14OnHit, e) end)
client.set_event_callback("aim_miss", function(e) safe("v14miss", K.v14OnMiss, e) end)
client.set_event_callback("paint", function(_) if K.g14() then safe("v14paint", K.v14Paint) end end)
client.set_event_callback("shutdown", function() safe("v14down", K.v14Shutdown) end)

client.set_event_callback("aim_hit", function(_) K.v15Count("hit") end)
client.set_event_callback("aim_miss", function(e) K.v15Count(tostring((e and e.reason) or "other")) end)
client.set_event_callback("paint", function(_) safe("v15panic", K.v15PanicTick) end)
client.set_event_callback("shutdown", function() safe("v15sum", K.v15Summary) end)

client.set_event_callback("aim_miss", function(e) safe("v16miss", K.v16Miss, e) end)
client.set_event_callback("paint", function(_) if K.g16() then safe("v16paint", K.v16Paint) end end)
client.set_event_callback("shutdown", function() safe("v16down", K.v16Shutdown) end)

K.inst = { active = false, tick = -10 }

K.instTick = function(tc, eye)
    local I2 = K.inst
    if not UI.instOn:get() or not eye then
        I2.active = false
        return
    end
    if tc - I2.tick >= 2 then
        I2.tick = tc
        local act = false
        local need = UI.instDmg:get()
        local t = K.sorted(eye)[1]
        if t and alive(t) then
            if dmgTo(eye, t, "head") >= need or dmgTo(eye, t, "chest") >= need then act = true end
        end
        I2.active = act
    end
    if I2.active and UI.instUnchoke:get() then
        pcall(aa.unchoke)
        K.xMark("INSTANT")
    end
end

K.instPlan = function(P)
    if K.inst.active and UI.instUnchoke:get() then
        P.lagOn = false
        P.lagLimit = 0
        P.unchoke = true
    end
end

K.rSnap = function(list)
    local snap = {}
    for _, e in ipairs(list) do snap[e] = { score = e.score, reason = e.reason } end
    return snap
end

K.rArb = function(list, snap)
    local cap = UI.rCap:get()
    local lift = UI.rProven:get() / 100
    for _, e in ipairs(list) do
        local old = snap[e]
        if old then
            if e.score > old.score then
                e.score = old.score + math.min(e.score - old.score, 4)
                e.reason = old.reason
            end
        else
            local gp = globalPrior(groupOf(e.reason))
            if gp < lift and e.score > cap then e.score = cap end
        end
    end
    table.sort(list, function(a, b) return a.score > b.score end)
end

do
    local R10 = {}
    K.r10 = R10

    local PRED = { "ngram", "period", "peek", "move", "anim", "lock", "stock" }
    local EVENTS = { "peek", "move" }
    local TOK = { [-1] = "n", [0] = "z", [1] = "p" }
    local NBINS = 11
    local BINW = 8

    R10.G = { w = {}, rel = {}, mag = {}, evm = {}, n = 0 }
    for _, k in ipairs(PRED) do R10.G.w[k] = 1 end
    for _, k in ipairs(EVENTS) do R10.G.evm[k] = { f = 1, k = 1 } end

    local function sgnOf(v, th)
        th = th or 8
        if v >= th then return 1 end
        if v <= -th then return -1 end
        return 0
    end

    local function randn()
        local u1, u2 = math.random(), math.random()
        if u1 < 1e-9 then u1 = 1e-9 end
        return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2)
    end

    local function push(t, v, n)
        t[#t + 1] = v
        while #t > n do table.remove(t, 1) end
    end

    local function decay()
        return UI.r10Decay:get() / 100
    end

    local function betaSd(h, m)
        local a, b = h + 1, m + 1
        local n = a + b
        return math.sqrt(a * b / (n * n * (n + 1)))
    end

    local function bump(tbl, key, hit)
        local s = tbl[key]
        if not s then
            s = { h = 0, m = 0 }
            tbl[key] = s
        end
        local d = decay()
        s.h = s.h * d
        s.m = s.m * d
        if hit then s.h = s.h + 1 else s.m = s.m + 1 end
    end

    local function bumpW(tbl, key, hit, wt)
        local s = tbl[key]
        if not s then
            s = { h = 0, m = 0 }
            tbl[key] = s
        end
        if hit then s.h = s.h + wt else s.m = s.m + wt end
    end

    R10.state = function(st)
        local W = st.v10
        if not W then
            W = {
                tc = -1, signs = {}, offs = {}, ng = {}, rel = {}, relS = {}, ev = {}, evm = {}, mag = {}, hw = {},
                recent = {}, mk = {}, mkPrev = nil, cls = "unknown", flipRate = 0, peekAge = 99, clsTick = -100,
                lastSign = 0, stable = 0, stableSign = 0, vis = false, visPrev = false, visTick = -100,
                stPrev = nil, lockOff = nil, lockAt = -100, lockMiss = 0, lockStreak = 0, adaptUntil = 0,
                missStreak = 0, fired = {}, firedN = 0, preds = {}, margin = 0, vote = 0, tag = "",
                lastAnim = 0, lastState = "Stand", hits = 0, shots = 0, nonAttr = 0, explored = false,
            }
            for _, k in ipairs(PRED) do W.hw[k] = 1 end
            for _, k in ipairs(EVENTS) do W.evm[k] = { f = 0, k = 0 } end
            st.v10 = W
        end
        return W
    end

    R10.ngTrain = function(W, s)
        local sg = W.signs
        local n = #sg
        local d = 0.98
        for k = 1, 3 do
            if n > k then
                local parts = {}
                for i = n - k, n - 1 do parts[#parts + 1] = TOK[sg[i]] end
                local ctx = table.concat(parts)
                local e = W.ng[ctx]
                if not e then
                    e = { p = 0, n = 0 }
                    W.ng[ctx] = e
                end
                e.p = e.p * d
                e.n = e.n * d
                if s > 0 then e.p = e.p + 1 else e.n = e.n + 1 end
            end
        end
    end

    R10.ngPredict = function(W)
        local sg = W.signs
        local n = #sg
        for k = 3, 1, -1 do
            if n >= k then
                local parts = {}
                for i = n - k + 1, n do parts[#parts + 1] = TOK[sg[i]] end
                local e = W.ng[table.concat(parts)]
                if e then
                    local tot = e.p + e.n
                    if tot >= 4 then
                        local pr = e.p / tot
                        if pr >= 0.7 or pr <= 0.3 then
                            return (pr > 0.5) and 1 or -1, math.max(pr, 1 - pr), k
                        end
                    end
                end
            end
        end
        return 0, 0, 0
    end

    R10.periodPredict = function(W)
        local sg = W.signs
        local n = #sg
        if n < 10 then return 0, 0, 0 end
        local first, same = 0, true
        for i = 1, n do
            if sg[i] ~= 0 then
                if first == 0 then
                    first = sg[i]
                elseif sg[i] ~= first then
                    same = false
                    break
                end
            end
        end
        if same and first ~= 0 then
            return first, math.min(0.95, 0.7 + n * 0.01), 1
        end
        local bestR, bestP = 0, 0
        for per = 2, 6 do
            local match, total = 0, 0
            for i = per + 1, n do
                local a, b = sg[i], sg[i - per]
                if a ~= 0 and b ~= 0 then
                    total = total + 1
                    if a == b then match = match + 1 end
                end
            end
            if total >= 6 then
                local r = match / total
                if r > bestR + 0.02 then
                    bestR, bestP = r, per
                end
            end
        end
        if bestP > 0 and bestR >= 0.85 then
            local idx = n + 1 - bestP
            local v = sg[idx]
            local back = 0
            while v == 0 and back < 3 do
                idx = idx - bestP
                if idx < 1 then break end
                v = sg[idx]
                back = back + 1
            end
            if v ~= 0 then return v, bestR, bestP end
        end
        return 0, 0, 0
    end

    R10.evStart = function(W, name, tc)
        W.ev[name] = { tc0 = tc, pre = W.stableSign ~= 0 and W.stableSign or W.lastSign, done = false }
    end

    R10.recentSign = function(W)
        local sg = W.signs
        local n = #sg
        local s = 0
        for i = math.max(1, n - 2), n do s = s + sg[i] end
        if s > 0 then return 1 end
        if s < 0 then return -1 end
        return 0
    end

    R10.evEval = function(W, tc)
        for _, name in ipairs(EVENTS) do
            local e = W.ev[name]
            if e and not e.done and tc - e.tc0 >= 3 then
                local cur = R10.recentSign(W)
                if cur ~= 0 and e.pre ~= 0 then
                    local flipped = cur ~= e.pre
                    local m = W.evm[name]
                    local g = R10.G.evm[name]
                    local d = decay()
                    m.f, m.k = m.f * d, m.k * d
                    g.f, g.k = g.f * 0.999, g.k * 0.999
                    if flipped then
                        m.f = m.f + 1
                        g.f = g.f + 1
                    else
                        m.k = m.k + 1
                        g.k = g.k + 1
                    end
                    e.done = true
                elseif tc - e.tc0 > 8 then
                    e.done = true
                end
            end
        end
    end

    R10.evPredict = function(W, tc, out)
        for _, name in ipairs(EVENTS) do
            local e = W.ev[name]
            if e and tc - e.tc0 <= 8 and e.pre ~= 0 then
                local m = W.evm[name]
                local g = R10.G.evm[name]
                local gp = g.f / (g.f + g.k)
                local n = m.f + m.k
                if n + 2 >= 3 then
                    local pf = (m.f + 2 * gp) / (n + 2)
                    if pf >= 0.65 then
                        out[#out + 1] = { name = name, sign = -e.pre, conf = pf }
                    elseif pf <= 0.3 then
                        out[#out + 1] = { name = name, sign = e.pre, conf = 1 - pf }
                    end
                end
            end
        end
    end

    R10.observe = function(W, st, p, tc, now, animOff, stateKey, speed, eye)
        if W.tc == tc then return end
        W.tc = tc
        W.lastAnim = animOff
        local s = sgnOf(animOff, UI.r10Dead:get())
        push(W.signs, s, 32)
        push(W.offs, animOff, 24)
        R10.mkTrain(W, animOff)
        if s ~= 0 then
            if s == W.lastSign then W.stable = W.stable + 1 else W.stable = 1 end
            W.lastSign = s
            if W.stable >= 3 then W.stableSign = s end
            if UI.r10Ngram:get() then R10.ngTrain(W, s) end
        end
        if UI.r10Events:get() then
            if eye and tc - W.visTick >= 2 then
                W.visTick = tc
                local head = hitboxPos(p, "head")
                W.visPrev = W.vis
                W.vis = (head ~= nil) and clear(eye, head, p) or false
                if W.vis and not W.visPrev then
                    R10.evStart(W, "peek", tc)
                    W.peekAt = tc
                end
            end
            if W.stPrev ~= nil and W.stPrev ~= stateKey then
                R10.evStart(W, "move", tc)
            end
            R10.evEval(W, tc)
        end
        W.peekAge = W.peekAt and (tc - W.peekAt) or 99
        W.stPrev = stateKey
        W.lastState = stateKey
        R10.classify(W, tc)
    end

    R10.magBins = function(tbl, state)
        local b = tbl[state]
        if not b then
            b = {}
            for i = 1, NBINS do b[i] = 0 end
            tbl[state] = b
        end
        return b
    end

    R10.magLearn = function(W, state, off)
        if not UI.r10Mag:get() then return end
        local a = math.abs(off)
        if a < 10 then return end
        local bin = math.max(1, math.min(NBINS, math.floor(a / BINW) + 1))
        local d = decay()
        local pb = R10.magBins(W.mag, state)
        local gb = R10.magBins(R10.G.mag, state)
        for i = 1, NBINS do
            pb[i] = pb[i] * d
            gb[i] = gb[i] * 0.995
        end
        pb[bin] = pb[bin] + 1
        gb[bin] = gb[bin] + 1
    end

    R10.magPredict = function(W, state)
        local function modal(bins, need)
            local best, bi, tot = 0, 0, 0
            for i = 1, NBINS do
                tot = tot + bins[i]
                if bins[i] > best then
                    best, bi = bins[i], i
                end
            end
            if tot >= need and bi > 0 then
                local c = (bi - 0.5) * BINW
                return math.max(20, math.min(86, c)), best / tot
            end
            return nil, 0
        end
        local m, share = modal(R10.magBins(W.mag, state), 3)
        if m then return m, share, "enemy" end
        m, share = modal(R10.magBins(R10.G.mag, state), 8)
        if m then return m, share, "global" end
        return nil, 0, nil
    end

    R10.classify = function(W, tc)
        if tc - W.clsTick < 6 then return W.cls end
        W.clsTick = tc
        local sg = W.signs
        local n = #sg
        if n < 10 then
            W.cls = "unknown"
            return W.cls
        end
        local flips, pairsN = 0, 0
        local prev = 0
        for i = 1, n do
            if sg[i] ~= 0 then
                if prev ~= 0 then
                    pairsN = pairsN + 1
                    if sg[i] ~= prev then flips = flips + 1 end
                end
                prev = sg[i]
            end
        end
        if pairsN < 6 then
            W.cls = "unknown"
            return W.cls
        end
        local fr = flips / pairsN
        W.flipRate = fr
        local psg, pcf = R10.periodPredict(W)
        if fr < 0.1 then
            W.cls = "static"
        elseif fr > 0.8 then
            W.cls = "fast"
        elseif psg ~= 0 and pcf >= 0.85 then
            W.cls = "periodic"
        elseif fr >= 0.3 and fr <= 0.7 then
            W.cls = "random"
        else
            W.cls = "mixed"
        end
        return W.cls
    end

    R10.binOf = function(off)
        return math.max(1, math.min(13, math.floor((clampN(off, -86, 86) + 86) / 14) + 1))
    end

    R10.binCenter = function(b)
        return (b - 1) * 14 - 86 + 7
    end

    R10.mkTrain = function(W, animOff)
        local b = R10.binOf(animOff)
        local prev = W.mkPrev
        W.mkPrev = b
        if not prev then return end
        local row = W.mk[prev]
        if not row then
            row = {}
            W.mk[prev] = row
        end
        local d = 0.985
        for k, v in pairs(row) do row[k] = v * d end
        row[b] = (row[b] or 0) + 1
    end

    R10.mkPredict = function(W)
        local b = W.mkPrev
        if not b then return nil, 0 end
        local row = W.mk[b]
        if not row then return nil, 0 end
        local tot, best, bk = 0, 0, nil
        for k, v in pairs(row) do
            tot = tot + v
            if v > best then
                best, bk = v, k
            end
        end
        if tot >= 6 and bk and best / tot >= 0.6 then
            return R10.binCenter(bk), best / tot
        end
        return nil, 0
    end

    R10.lockActive = function(W, now)
        if not UI.r10Lock:get() or W.lockOff == nil then return false end
        if W.lockMiss >= 2 then return false end
        local T = UI.r10LockT:get() * (1 + 0.25 * math.min(W.lockStreak, 4))
        if W.cls == "static" then T = T * 1.5 elseif W.cls == "random" then T = T * 0.6 end
        if now - W.lockAt > T then return false end
        return true, T
    end

    R10.gatherPreds = function(W, st, tc, now, animOff, preds)
        local s = sgnOf(animOff, UI.r10Dead:get())
        if s ~= 0 then
            local cf = 0.62
            if W.peekAge <= 2 then cf = 0.52 end
            if W.cls == "random" then cf = cf - 0.06 elseif W.cls == "static" then cf = cf + 0.08 end
            preds[#preds + 1] = { name = "anim", sign = s, conf = cf }
        end
        if UI.r10Ngram:get() then
            local sg, cf = R10.ngPredict(W)
            if sg ~= 0 then preds[#preds + 1] = { name = "ngram", sign = sg, conf = cf } end
        end
        if UI.r10Period:get() then
            local sg, cf = R10.periodPredict(W)
            if sg ~= 0 then preds[#preds + 1] = { name = "period", sign = sg, conf = cf } end
        end
        if UI.r10Events:get() then R10.evPredict(W, tc, preds) end
        local act = R10.lockActive(W, now)
        if act then
            local sg = sgnOf(W.lockOff, 4)
            if sg ~= 0 then preds[#preds + 1] = { name = "lock", sign = sg, conf = 0.75 } end
        end
        local v8 = st.v8
        if v8 and v8.side and v8.side ~= 0 then
            preds[#preds + 1] = { name = "stock", sign = v8.side > 0 and 1 or -1, conf = 0.58 }
        end
    end

    R10.weight = function(W, name)
        local pw = W.hw[name] or 1
        local gw = R10.G.w[name] or 1
        if UI.r10Hedge:get() then return 0.6 * pw + 0.4 * gw end
        return 1
    end

    R10.vote = function(W, preds)
        local num, den = 0, 0
        for _, p in ipairs(preds) do
            local w = R10.weight(W, p.name)
            num = num + w * p.sign * (p.conf - 0.5) * 2
            den = den + w
        end
        if den <= 0 then return 0, 0 end
        local m = num / den
        local sg = 0
        if m > 0.04 then sg = 1 elseif m < -0.04 then sg = -1 end
        return sg, m
    end

    R10.addCand = function(list, st, tc, off, reason, score)
        off = clampN(norm(off), -86, 86)
        local c = { off = off, reason = reason, score = score, sup = 0 }
        if isBad(st, c.off, tc, UI.banTime:get() * 64) then c.score = c.score - 70 end
        for _, e in ipairs(list) do
            if math.abs(e.off - off) < 3 then
                if c.score > e.score then
                    e.score = c.score
                    e.reason = reason
                end
                return e
            end
        end
        list[#list + 1] = c
        return c
    end

    R10.genCandidates = function(list, st, W, tc, now, animOff, stateKey, sg, margin)
        local w = UI.r10Votes:get() / 100
        local off0 = UI.r8Offset:get()
        local mags = {}
        local function addMag(m, bonus)
            m = clampN(m, 20, 86)
            for _, x in ipairs(mags) do
                if math.abs(x.m - m) < 6 then
                    if bonus > x.b then x.b = bonus end
                    return
                end
            end
            mags[#mags + 1] = { m = m, b = bonus }
        end
        local mm, share = R10.magPredict(W, stateKey)
        if UI.r10Mag:get() and mm then addMag(mm, 6 + share * 6) end
        if math.abs(animOff) >= 20 then addMag(math.abs(animOff), 4) end
        addMag(off0, 0)
        addMag(86, -3)
        local am = math.abs(margin)
        if sg ~= 0 and am >= 0.12 then
            for _, x in ipairs(mags) do
                local sc = (50 + 40 * math.min(am, 1) + x.b) * w
                R10.addCand(list, st, tc, sg * x.m, "r10vote", sc)
            end
        elseif mm then
            R10.addCand(list, st, tc, mm, "r10vote", 52 * w)
            R10.addCand(list, st, tc, -mm, "r10vote", 51 * w)
            R10.addCand(list, st, tc, 0, "r10vote", 50 * w)
        end
        local mko, mkc = R10.mkPredict(W)
        if mko and math.abs(mko) >= 12 then
            R10.addCand(list, st, tc, mko, "r10mk", (48 + 30 * mkc) * w)
        end
        local act, T = R10.lockActive(W, now)
        if act then
            local age = now - W.lockAt
            local sc = 104 - (age / T) * 30
            if sg ~= 0 and am > 0.7 and age > 2 and sgnOf(W.lockOff, 4) ~= sg then sc = sc - 15 end
            if now < W.adaptUntil then sc = sc - 10 end
            R10.addCand(list, st, tc, W.lockOff, "lock10", sc)
        end
    end

    R10.relKey = function(reason)
        return groupOf(reason)
    end

    R10.reweight = function(list, W)
        if not UI.r10Rel:get() then return end
        local gain = UI.r10Gain:get() / 100
        local K0 = UI.r10Prior:get()
        for _, e in ipairs(list) do
            local key = R10.relKey(e.reason)
            local pe = W.rel[key]
            local ps = W.relS[key .. "|" .. W.lastState]
            if ps and ps.h + ps.m >= 3 and (not pe or ps.h + ps.m >= (pe.h + pe.m) * 0.5) then pe = ps end
            local ge = R10.G.rel[key]
            local gm = 0.5
            local gn = 0
            if ge then
                gn = ge.h + ge.m
                if gn > 0 then gm = (ge.h + 1) / (gn + 2) end
            end
            local h, m = 0, 0
            if pe then h, m = pe.h, pe.m end
            local n = h + m
            if n >= 2 or gn >= 8 then
                local rel = (h + K0 * gm) / (n + K0)
                local conf = math.min(1, (n + gn * 0.25) / 8)
                e.score = e.score + (rel - 0.5) * gain * 40 * conf
            end
        end
    end

    R10.explore = function(list, W, tc, now)
        if not UI.r10Explore:get() or #list < 2 then
            W.explored = false
            return
        end
        table.sort(list, function(a, b) return a.score > b.score end)
        local gap = list[1].score - list[2].score
        local needs = gap < UI.r10Gap:get() or W.missStreak >= 2 or now < W.adaptUntil
        if not needs or list[1].reason == "lock10" and now >= W.adaptUntil and W.missStreak < 2 then
            W.explored = false
            return
        end
        local mult = (now < W.adaptUntil) and 1.8 or 1
        for i = 1, math.min(3, #list) do
            local e = list[i]
            local pe = W.rel[R10.relKey(e.reason)]
            local sd = pe and betaSd(pe.h, pe.m) or 0.25
            e.score = e.score + randn() * (sd * 22 + (W.missStreak >= 2 and 3 or 0)) * mult
        end
        table.sort(list, function(a, b) return a.score > b.score end)
        W.explored = true
    end

    R10.enhance = function(list, st, p, tc, now, vis, animOff, inf, speed, stateKey, profile)
        if profile or not UI.r10On:get() then return list end
        local W = R10.state(st)
        local eye = eyePos()
        R10.observe(W, st, p, tc, now, animOff, stateKey, speed, eye)

        local preds = {}
        R10.gatherPreds(W, st, tc, now, animOff, preds)
        local sg, margin = R10.vote(W, preds)
        W.preds = preds
        W.vote, W.margin = sg, margin

        R10.genCandidates(list, st, W, tc, now, animOff, stateKey, sg, margin)
        R10.reweight(list, W)
        R10.explore(list, W, tc, now)
        table.sort(list, function(a, b) return a.score > b.score end)

        local top = list[1]
        if top then
            W.tag = string.format("v10 %s %+.2f", top.reason, margin)
            if top.reason == "r10vote" or top.reason == "lock10" then K.xMark("R10") end
        end
        return list
    end

    R10.hedge = function(W, rec, hit)
        if not UI.r10Hedge:get() or not rec or not rec.preds or rec.sign == 0 then return end
        local eta = UI.r10Eta:get() / 100
        for _, p in ipairs(rec.preds) do
            local agree = p.sign == rec.sign
            local reward
            if hit then
                reward = agree and 1 or -0.5
            else
                reward = agree and -1 or 0.3
            end
            local f = math.exp(eta * reward * (0.5 + p.conf))
            local pw = (W.hw[p.name] or 1) * f
            W.hw[p.name] = math.max(0.25, math.min(4, pw))
            local gw = (R10.G.w[p.name] or 1) * math.exp(eta * 0.5 * reward * (0.5 + p.conf))
            R10.G.w[p.name] = math.max(0.25, math.min(4, gw))
        end
    end

    R10.snapshot = function(st)
        local out = {}
        local list = st.v14List
        if type(list) ~= "table" then return out end
        for i = 1, math.min(4, #list) do
            out[i] = { off = list[i].off, reason = list[i].reason }
        end
        return out
    end

    R10.backfill = function(W, hitOff, now)
        local ring = W.recent
        for i = #ring, 1, -1 do
            local r = ring[i]
            if now - r.t > 4 then
                table.remove(ring, i)
            else
                for _, c in ipairs(r.cands or {}) do
                    if c.reason ~= r.reason and math.abs(norm(c.off - hitOff)) <= 10 then
                        local key = R10.relKey(c.reason)
                        bumpW(W.rel, key, true, 0.5)
                        bumpW(R10.G.rel, key, true, 0.25)
                    end
                end
                if r.preds and r.sign ~= 0 and sgnOf(hitOff, 4) == -r.sign then
                    for _, p in ipairs(r.preds) do
                        if p.sign == -r.sign then
                            local f = math.exp((UI.r10Eta:get() / 100) * 0.4 * (0.5 + p.conf))
                            W.hw[p.name] = math.max(0.25, math.min(4, (W.hw[p.name] or 1) * f))
                        end
                    end
                end
            end
        end
    end

    R10.onFire = function(e)
        local slot = slotFromEvent(e)
        local st = slot ~= nil and R[slot] or nil
        if not st or not st.v10 then return end
        local W = st.v10
        W.shots = W.shots + 1
        if e and e.id ~= nil then
            W.fired[e.id] = {
                off = st.lastOff, reason = st.reason, sign = sgnOf(st.lastOff or 0, 4),
                preds = W.preds, state = W.lastState, tc = globals.tickcount(), t = globals.curtime(),
                cands = R10.snapshot(st),
            }
            W.firedN = W.firedN + 1
            if W.firedN > 24 then
                W.fired = {}
                W.firedN = 0
            end
        end
    end

    R10.attributable = function(e)
        local r = e and e.reason
        if r == nil then return true end
        r = string.lower(tostring(r))
        if string.find(r, "spread", 1, true) then return false end
        if string.find(r, "death", 1, true) then return false end
        if string.find(r, "ping", 1, true) then return false end
        if string.find(r, "unregistered", 1, true) then return false end
        if string.find(r, "occlu", 1, true) then return false end
        return true
    end

    R10.onHit = function(e)
        local slot = slotFromEvent(e)
        local st = slot ~= nil and R[slot] or nil
        if not st or not st.v10 then return end
        local W = st.v10
        local rec = e and e.id ~= nil and W.fired[e.id] or nil
        if e and e.id ~= nil then W.fired[e.id] = nil end
        if not rec then return end
        local key = R10.relKey(rec.reason)
        bump(W.rel, key, true)
        bump(R10.G.rel, key, true)
        bump(W.relS, key .. "|" .. (rec.state or "Stand"), true)
        R10.backfill(W, rec.off or 0, globals.curtime())
        W.recent = {}
        R10.hedge(W, rec, true)
        R10.magLearn(W, rec.state, rec.off or 0)
        W.hits = W.hits + 1
        W.missStreak = 0
        local now = globals.curtime()
        if W.lockOff ~= nil and math.abs(norm((rec.off or 0) - W.lockOff)) < 7 then
            W.lockStreak = W.lockStreak + 1
        else
            W.lockStreak = 1
        end
        W.lockOff = rec.off
        W.lockAt = now
        W.lockMiss = 0
        W.adaptUntil = 0
        R10.G.n = R10.G.n + 1
    end

    R10.onMiss = function(e)
        local slot = slotFromEvent(e)
        local st = slot ~= nil and R[slot] or nil
        if not st or not st.v10 then return end
        local W = st.v10
        local rec = e and e.id ~= nil and W.fired[e.id] or nil
        if e and e.id ~= nil then W.fired[e.id] = nil end
        if not R10.attributable(e) then
            W.nonAttr = W.nonAttr + 1
            return
        end
        W.missStreak = W.missStreak + 1
        if not rec then return end
        local key = R10.relKey(rec.reason)
        bump(W.rel, key, false)
        bump(R10.G.rel, key, false)
        bump(W.relS, key .. "|" .. (rec.state or "Stand"), false)
        push(W.recent, rec, 4)
        R10.hedge(W, rec, false)
        if W.lockOff ~= nil and math.abs(norm((rec.off or 0) - W.lockOff)) < 7 then
            W.lockMiss = W.lockMiss + 1
            if W.lockStreak >= 3 and W.lockMiss >= 2 then
                W.adaptUntil = globals.curtime() + 8
                K.xMark("ADAPT")
            end
            if W.lockMiss >= 2 then W.lockStreak = 0 end
        end
    end

    K.r10Conf = function(st, conf)
        if not UI.r10On:get() then return conf end
        local W = st.v10
        if not W then return conf end
        local c = conf
        local am = math.abs(W.margin)
        if st.reason == "r10vote" then
            c = c * 0.7 + (40 + 55 * math.min(am, 1)) * 0.3
        elseif st.reason == "lock10" then
            c = math.max(c, 78)
        end
        if W.cls == "random" then c = c - 6 end
        if W.missStreak >= 2 then c = c - 4 * math.min(W.missStreak, 4) end
        return clampN(c, 0, 100)
    end

    K.r10Dump = function()
        local lines = { "[r10] weights: " .. R10.summary(), "[r10] samples: " .. tostring(R10.G.n) }
        for key, v in pairs(R10.G.rel) do
            lines[#lines + 1] = string.format("[r10] rel %s h=%.1f m=%.1f", key, v.h, v.m)
        end
        for slot, st in pairs(R) do
            local W = st.v10
            if W then
                lines[#lines + 1] = string.format("[r10] slot %s class=%s flip=%.2f vote=%d margin=%+.2f hits=%d shots=%d lock=%s", tostring(slot), W.cls, W.flipRate, W.vote, W.margin, W.hits, W.shots, tostring(W.lockOff))
            end
        end
        for _, l in ipairs(lines) do pcall(client.log, l) end
    end

    R10.save = function()
        if not UI.r10Save:get() then return end
        local G = R10.G
        pcall(database.write, "gptwin_r10", { w = G.w, rel = G.rel, mag = G.mag, evm = G.evm, n = G.n })
    end

    R10.load = function()
        local ok, d = pcall(database.read, "gptwin_r10")
        if not ok or type(d) ~= "table" then return end
        local G = R10.G
        if type(d.w) == "table" then
            for _, k in ipairs(PRED) do
                if type(d.w[k]) == "number" then G.w[k] = math.max(0.25, math.min(4, d.w[k])) end
            end
        end
        if type(d.rel) == "table" then
            for k, v in pairs(d.rel) do
                if type(v) == "table" and type(v.h) == "number" and type(v.m) == "number" then
                    G.rel[k] = { h = v.h, m = v.m }
                end
            end
        end
        if type(d.mag) == "table" then
            for state, bins in pairs(d.mag) do
                if type(bins) == "table" then
                    local b = R10.magBins(G.mag, state)
                    for i = 1, NBINS do
                        if type(bins[i]) == "number" then b[i] = bins[i] end
                    end
                end
            end
        end
        if type(d.evm) == "table" then
            for _, k in ipairs(EVENTS) do
                local v = d.evm[k]
                if type(v) == "table" and type(v.f) == "number" and type(v.k) == "number" then
                    G.evm[k] = { f = math.max(0.5, v.f), k = math.max(0.5, v.k) }
                end
            end
        end
        if type(d.n) == "number" then G.n = d.n end
    end

    K.r10Reset = function()
        local G = R10.G
        for _, k in ipairs(PRED) do G.w[k] = 1 end
        G.rel, G.mag, G.n = {}, {}, 0
        for _, k in ipairs(EVENTS) do G.evm[k] = { f = 1, k = 1 } end
        for _, st in pairs(R) do st.v10 = nil end
        pcall(database.write, "gptwin_r10", nil)
        if K.xMark then K.xMark("R10RESET") end
    end

    R10.summary = function()
        local parts = {}
        for _, k in ipairs(PRED) do
            parts[#parts + 1] = string.format("%s=%.2f", k, R10.G.w[k] or 1)
        end
        return table.concat(parts, " ")
    end

    R10.selfTest = function()
        local errs = {}
        local savedMag, savedEvm = R10.G.mag, R10.G.evm
        R10.G.mag = {}
        R10.G.evm = { peek = { f = 1, k = 1 }, move = { f = 1, k = 1 } }
        local function fakeW()
            return { signs = {}, ng = {}, ev = {}, evm = { peek = { f = 0, k = 0 }, move = { f = 0, k = 0 } }, mag = {}, hw = {}, mk = {}, stableSign = 0, lastSign = 0, stable = 0 }
        end
        local W = fakeW()
        for i = 1, 40 do
            local s = (i % 2 == 0) and 1 or -1
            push(W.signs, s, 32)
            R10.ngTrain(W, s)
        end
        local sg = R10.ngPredict(W)
        local expect = (W.signs[#W.signs] == 1) and -1 or 1
        if sg ~= expect then errs[#errs + 1] = "ngram alternate" end
        local ps, pc, pp = R10.periodPredict(W)
        if ps ~= expect or pp ~= 2 then errs[#errs + 1] = "period alternate" end
        local W2 = fakeW()
        local pat = { 1, 1, -1 }
        for i = 1, 30 do push(W2.signs, pat[(i - 1) % 3 + 1], 32) end
        local ps2, _, pp2 = R10.periodPredict(W2)
        if ps2 ~= pat[1] or pp2 ~= 3 then errs[#errs + 1] = "period three" end
        local W3 = fakeW()
        for i = 1, 14 do push(W3.signs, 1, 32) end
        local ps3, _, pp3 = R10.periodPredict(W3)
        if ps3 ~= 1 or pp3 ~= 1 then errs[#errs + 1] = "period static" end
        local W4 = fakeW()
        W4.stableSign = 1
        W4.lastSign = 1
        for round = 1, 4 do
            R10.evStart(W4, "peek", round * 20)
            for i = 1, 3 do push(W4.signs, -1, 32) end
            R10.evEval(W4, round * 20 + 3)
        end
        local out = {}
        R10.evStart(W4, "peek", 200)
        W4.ev.peek.pre = 1
        R10.evPredict(W4, 201, out)
        if not out[1] or out[1].sign ~= -1 then errs[#errs + 1] = "event flip" end
        local W5 = fakeW()
        for i = 1, 6 do R10.magLearn(W5, "Stand", 58) end
        local mg = R10.magPredict(W5, "Stand")
        if not mg or math.abs(mg - 60) > 8 then errs[#errs + 1] = "magnitude" end
        local W6 = fakeW()
        for i = 1, 30 do R10.mkTrain(W6, (i % 2 == 0) and 58 or -58) end
        local mo = R10.mkPredict(W6)
        if not mo then errs[#errs + 1] = "markov" end
        R10.G.mag, R10.G.evm = savedMag, savedEvm
        if #errs > 0 then
            pcall(client.log, "[gpt.win] r10 selftest failed: " .. table.concat(errs, ", "))
        end
        return #errs == 0
    end

    R10.load()
    pcall(R10.selfTest)

    client.set_event_callback("aim_fire", function(e) R10.onFire(e) end)
    client.set_event_callback("aim_hit", function(e) R10.onHit(e) end)
    client.set_event_callback("aim_miss", function(e) R10.onMiss(e) end)
    client.set_event_callback("round_start", function(_)
        for _, st in pairs(R) do
            local W = st.v10
            if W then
                W.fired = {}
                W.firedN = 0
                W.missStreak = 0
                W.ev = {}
                W.vis, W.visPrev = false, false
                W.signs = {}
                W.offs = {}
                W.stPrev = nil
            end
        end
        R10.save()
    end)
    client.set_event_callback("shutdown", function() R10.save() end)
end

local function hudText(slot)
    local t = HT[slot]
    if not t then
        t = Drawing.new("Text")
        t.Size = 12
        t.Center = true
        t.Outline = true
        t.OutlineColor = Color3.fromRGB(0, 0, 0)
        t.Color = Color3.fromRGB(255, 105, 180)
        t.Visible = false
        HT[slot] = t
    end
    return t
end

local kbBg = Drawing.new("Square")
kbBg.Color = Color3.fromRGB(20, 20, 25)
kbBg.Filled = true
kbBg.Rounding = 6
kbBg.Transparency = 0.6
kbBg.Visible = false

local kbText = Drawing.new("Text")
kbText.Size = 12
kbText.Color = Color3.fromRGB(255, 255, 255)
kbText.Outline = true
kbText.OutlineColor = Color3.fromRGB(0, 0, 0)
kbText.Visible = false

local pfText = Drawing.new("Text")
pfText.Size = 12
pfText.Color = Color3.fromRGB(170, 255, 200)
pfText.Outline = true
pfText.OutlineColor = Color3.fromRGB(0, 0, 0)
pfText.Visible = false
pfText.Position = Vector2.new(12, 190)

client.set_event_callback("paint", function(_)
    local vis = UI.wmOn:get()
    wmBg.Visible = vis
    wmText.Visible = vis
    if vis then
        local ping = math.floor((client.latency() or 0) * 1000)
        wmText.Text = string.format("femboy gpt win 🖤 | %dms", ping)
        pcall(function()
            local m = render.measure_text(wmText.Text, 11)
            wmBg.Size = Vector2.new(m.X + 16, 18)
        end)
    end

    if H.img then
        local dur = UI.hitDur:get()
        local alpha = clampN(1 - (globals.curtime() - H.t) / dur, 0, 1)
        local img = H.img
        if alpha <= 0 then
            pcall(function() img:Remove() end)
            H.img = nil
        else
            pcall(function() img.Transparency = alpha end)
        end
    end

    for _, t in pairs(HT) do t.Visible = false end
    for _, t in pairs(K.ht2) do t.Visible = false end
    if UI.resHud:get() and UI.resOn:get() and alive(lp()) then
        for _, p in ipairs(getEnemies()) do
            if alive(p) then
                local slot = entity.get_player_slot(p) or p
                local st = R[slot]
                local hp = entity.get_player_hitbox_position(p, "head")
                if st and hp then
                    local x, y, on = render.world_to_screen(hp + Vector3.new(0, 1.6, 0))
                    if on then
                        local t = hudText(slot)
                        local tag = (st.v5 and UI.v5On:get()) and st.v5.tag or st.reason
                        t.Text = string.format("%s %+d° %d%% m%d %s", tag, math.floor(st.lastOff + 0.5), math.floor(st.conf + 0.5), st.miss, st.class)
                        t.Position = Vector2.new(x, y)
                        t.Visible = true
                        if UI.dbgOn:get() and st.dbg then
                            local d2 = K.hudText2(slot)
                            d2.Text = table.concat(st.dbg, "\n")
                            d2.Position = Vector2.new(x, y + 14)
                            d2.Visible = true
                        end
                    end
                end
            end
        end
    end

    if UI.kbOn:get() and alive(lp()) then
        local lines = {}
        if UI.uwOn:get() and kbOn(UI.uwKey) then lines[#lines + 1] = "Ultra Wallbang" end
        if UI.fbOn:get() and kbOn(UI.fbKey) then lines[#lines + 1] = "Force Body Aim" end
        if UI.fsafeOn:get() and kbOn(UI.fsafeKey) then lines[#lines + 1] = "Force Safe Point" end
        if UI.mdOn:get() and kbOn(UI.mdKey) then lines[#lines + 1] = "Min Damage: " .. tostring(UI.mdVal:get()) end
        if UI.fhOn:get() and kbOn(UI.fhKey) then lines[#lines + 1] = "Force Hit" end
        if UI.autoDt:get() and kbOn(UI.autoDtKey) then lines[#lines + 1] = "Auto DoubleTap" end
        if UI.fsOn:get() and kbOn(UI.fsKey) then lines[#lines + 1] = "Freestanding" end
        if A.manual then lines[#lines + 1] = "Manual: " .. A.manual end
        if UI.dtdOn:get() and kbOn(UI.dtdKey) then lines[#lines + 1] = "Defensive DT" end
        if UI.antiMiss:get() and kbOn(UI.antiMissKey) then lines[#lines + 1] = "Anti-Miss" end
        if GH.on then lines[#lines + 1] = "Ghost Mode" end
        if PK.origin then lines[#lines + 1] = "Auto Peek" end
        if #lines > 0 then
            local txt = "Binds\n" .. table.concat(lines, "\n")
            kbText.Text = txt
            local m = render.measure_text(txt, 12)
            local x = sw - m.X - 40
            kbBg.Position = Vector2.new(x - 8, 300)
            kbBg.Size = Vector2.new(m.X + 20, 14 * (#lines + 1) + 12)
            kbText.Position = Vector2.new(x, 306)
            kbBg.Visible = true
            kbText.Visible = true
        else
            kbBg.Visible = false
            kbText.Visible = false
        end
    else
        kbBg.Visible = false
        kbText.Visible = false
    end

    safe("stats", K.draw)

    if UI.perfOn:get() then
        local total = 0
        local rows = {}
        for k, v in pairs(PF.t) do
            total = total + v
            rows[#rows + 1] = { k, v }
        end
        table.sort(rows, function(a, b) return a[2] > b[2] end)
        local txt = string.format("tick %.2fms | errors %d", total, ERR.count)
        for i = 1, math.min(4, #rows) do
            txt = txt .. string.format("\n%s %.2fms", rows[i][1], rows[i][2])
        end
        pfText.Text = txt
        pfText.Visible = true
    else
        pfText.Visible = false
    end

    if UI.indOn:get() and alive(lp()) then
        local ch = rage.get_double_tap_charge() or 0
        local txt = ""
        if ch >= 14 then txt = txt .. "[DT READY]\n" else txt = txt .. string.format("[DT %d/14]\n", ch) end
        local line = "[" .. A.owner .. "] "
        if T.on then line = line .. "[THREAT] " end
        if A.def then line = line .. "[DEF] " end
        if S.stopped then line = line .. "[STOP] " end
        if UW.active then line = line .. "[WB] " end
        if FG.evading then line = line .. "[FIRE] " end
        if globals.curtime() < K.fire.boost then line = line .. "[BURN] " end
        if K.tune.level > 0 then line = line .. "[TUNE" .. K.tune.level .. "] " end
        if S.hp <= UI.survHp:get() and UI.survOn:get() then line = line .. "[SURV] " end
        if GH.on then line = line .. "[GHOST] " end
        line = line .. K.xTags(globals.curtime())
        txt = txt .. line

        indText.Text = txt
        indBg.Visible = true
        indText.Visible = true
        local m = render.measure_text(txt, 13)
        local lines = 1
        for _ in string.gmatch(txt, "\n") do lines = lines + 1 end
        indBg.Size = Vector2.new(math.max(130, m.X + 20), 14 * lines + 20)
    else
        indBg.Visible = false
        indText.Visible = false
    end
end)

client.set_event_callback("shutdown", function()
    stopOff()
    pcall(aa.reset)
    pcall(rage.reset)
    pcall(plist.reset_all)
    pcall(clantag.reset)
    pcall(sounds.reset_hitsound)
    pcall(database.write, "gptwin_auto", { on = UI.autoCfg:get() and true or false })
    if UI.autoCfg:get() then pcall(saveCfg) end
    saveLearn()
    if H.img then
        local img = H.img
        pcall(function() img:Remove() end)
        H.img = nil
    end
    for _, t in pairs(HT) do pcall(function() t:Remove() end) end
    HT = {}
    if wmBg then wmBg:Remove() end
    if wmText then wmText:Remove() end
    if I.text then I.text:Remove(); I.text = nil end
    if I.bg then I.bg:Remove(); I.bg = nil end
    if indBg then indBg:Remove() end
    if indText then indText:Remove() end
    kbBg:Remove()
    kbText:Remove()
    pfText:Remove()
    pcall(function() K.statBg:Remove() end)
    pcall(function() K.statText:Remove() end)
    for _, t in ipairs(K.logText) do pcall(function() t:Remove() end) end
    for _, t in pairs(K.ht2) do pcall(function() t:Remove() end) end
    K.ht2 = {}
end)

do
    local okA, flag = pcall(database.read, "gptwin_auto")
    if okA and type(flag) == "table" and flag.on == true then
        pcall(UI.autoCfg.set, UI.autoCfg, true, true)
        pcall(loadCfg)
    end
end

pcall(K.selfTest)
do
    local cm = K.cm
    local WIN_W, WIN_H, SIDE_W, HEAD_H = 700, 470, 120, 34
    local MAXH = 380
    local COLW = 270
    local ITH = { toggle = 20, slider = 32, combo = 38, key = 22, button = 26, text = 38, label = 18 }

    cm.C = {
        bg = Color3.fromRGB(17, 16, 24),
        side = Color3.fromRGB(13, 12, 19),
        head = Color3.fromRGB(21, 20, 30),
        edge = Color3.fromRGB(36, 34, 52),
        box = Color3.fromRGB(21, 20, 30),
        boxb = Color3.fromRGB(42, 40, 60),
        ctl = Color3.fromRGB(30, 29, 42),
        ctlh = Color3.fromRGB(40, 38, 58),
        text = Color3.fromRGB(208, 206, 224),
        dim = Color3.fromRGB(118, 115, 140),
        white = Color3.fromRGB(255, 255, 255),
    }
    cm.accents = {
        Pink = Color3.fromRGB(255, 70, 130),
        Crimson = Color3.fromRGB(235, 45, 70),
        Violet = Color3.fromRGB(150, 105, 255),
        Cyan = Color3.fromRGB(50, 200, 235),
        Mint = Color3.fromRGB(60, 220, 150),
    }
    cm.acc = cm.accents.Pink
    cm.x, cm.y = nil, nil
    cm.S, cm.ox, cm.oy = 1, 0, 0
    cm.tab = 1
    cm.page = {}
    cm.pages = {}
    cm.frameN = 0
    cm.prevDown = false
    cm.keyPrev = {}
    cm.shown = false
    cm.pend = {}

    local P = { sq = {}, sqc = {}, sqn = 0, tx = {}, txc = {}, txn = 0, z = 0, meas = {}, measN = 0 }
    cm.P = P
    local C = cm.C

    local function measure(str, size)
        local key = size .. "|" .. str
        local m = P.meas[key]
        if not m then
            local ok, v = pcall(render.measure_text, str, size)
            m = (ok and v) and v.X or (#str * size * 0.55)
            if P.measN > 600 then
                P.meas = {}
                P.measN = 0
            end
            P.meas[key] = m
            P.measN = P.measN + 1
        end
        return m
    end

    local function rect(x, y, w, h, col, rnd, alpha)
        local i = P.sqn + 1
        P.sqn = i
        local o = P.sq[i]
        local c = P.sqc[i]
        if not o then
            o = Drawing.new("Square")
            o.Filled = true
            c = {}
            P.sq[i] = o
            P.sqc[i] = c
        end
        P.z = P.z + 1
        if c.z ~= P.z then
            c.z = P.z
            o.ZIndex = P.z
        end
        local S = cm.S
        local X, Y = cm.ox + (x - cm.ox) * S, cm.oy + (y - cm.oy) * S
        if c.x ~= X or c.y ~= Y then
            c.x, c.y = X, Y
            o.Position = Vector2.new(X, Y)
        end
        local Wd, Ht = w * S, h * S
        if c.w ~= Wd or c.h ~= Ht then
            c.w, c.h = Wd, Ht
            o.Size = Vector2.new(Wd, Ht)
        end
        if c.col ~= col then
            c.col = col
            o.Color = col
        end
        rnd = (rnd or 0) * S
        if c.r ~= rnd then
            c.r = rnd
            o.Rounding = rnd
        end
        alpha = alpha or 1
        if c.a ~= alpha then
            c.a = alpha
            o.Transparency = alpha
        end
        if not c.v then
            c.v = true
            o.Visible = true
        end
    end

    local function text(x, y, str, col, size, align)
        size = size or 12
        str = tostring(str)
        local i = P.txn + 1
        P.txn = i
        local o = P.tx[i]
        local c = P.txc[i]
        if not o then
            o = Drawing.new("Text")
            o.Outline = false
            o.Size = size
            c = { s = size }
            P.tx[i] = o
            P.txc[i] = c
        end
        if align == "r" then
            x = x - measure(str, size)
        elseif align == "c" then
            x = x - measure(str, size) / 2
        end
        P.z = P.z + 1
        if c.z ~= P.z then
            c.z = P.z
            o.ZIndex = P.z
        end
        if c.t ~= str then
            c.t = str
            o.Text = str
        end
        local S = cm.S
        local ssz = math.max(8, math.floor(size * S + 0.5))
        if c.s ~= ssz then
            c.s = ssz
            o.Size = ssz
        end
        local X, Y = cm.ox + (x - cm.ox) * S, cm.oy + (y - cm.oy) * S
        if c.x ~= X or c.y ~= Y then
            c.x, c.y = X, Y
            o.Position = Vector2.new(X, Y)
        end
        if c.col ~= col then
            c.col = col
            o.Color = col
        end
        if not c.v then
            c.v = true
            o.Visible = true
        end
    end

    local function box(x, y, w, h, fill, border, rnd)
        rect(x, y, w, h, border, rnd)
        rect(x + 1, y + 1, w - 2, h - 2, fill, rnd and math.max(rnd - 1, 0) or 0)
    end

    cm.sweep = function()
        for i = P.sqn + 1, #P.sq do
            local c = P.sqc[i]
            if c.v then
                c.v = false
                P.sq[i].Visible = false
            end
        end
        for i = P.txn + 1, #P.tx do
            local c = P.txc[i]
            if c.v then
                c.v = false
                P.tx[i].Visible = false
            end
        end
    end

    local M = { x = 0, y = 0, down = false, pressed = false }
    cm.M = M

    cm.hoverOk = type(input.is_hovered) == "function"

    local function hitScr(X, Y, W, H)
        if cm.hoverOk then
            local ok, r = pcall(input.is_hovered, X, Y, W, H)
            if ok then return r == true end
            cm.hoverOk = false
        end
        return cm.rx >= X and cm.rx <= X + W and cm.ry >= Y and cm.ry <= Y + H
    end
    cm.hitScr = hitScr

    local function inRect(x, y, w, h)
        local S = cm.S
        return hitScr(cm.ox + (x - cm.ox) * S, cm.oy + (y - cm.oy) * S, w * S, h * S)
    end

    local function hov(x, y, w, h)
        local md = cm.modal
        if md and inRect(md.x, md.y, md.w, md.h) and not (x == md.x and y == md.y) then return false end
        return inRect(x, y, w, h)
    end

    local function keyEdge(name)
        local ok, d = pcall(input.is_key_down, name)
        d = ok and d == true
        local was = cm.keyPrev[name]
        cm.keyPrev[name] = d
        return d and not was
    end

    local function fmtNum(v, dec)
        if dec and dec > 0 then return string.format("%." .. dec .. "f", v) end
        return tostring(math.floor(v + 0.5))
    end

    local function build(ti)
        local tab = cm.tabs[ti]
        local blocks = {}
        for _, s in ipairs(tab.secs) do
            if #s.items > 0 then
                local cur, h, part = {}, 32, 1
                local function flush()
                    if #cur > 0 then
                        blocks[#blocks + 1] = { title = part == 1 and s.title or (s.title .. " (" .. part .. ")"), side = s.side, items = cur, h = h }
                    end
                end
                for _, it in ipairs(s.items) do
                    local ih = ITH[it.kind] or 20
                    if h + ih > MAXH and #cur > 0 then
                        flush()
                        cur, h, part = {}, 32, part + 1
                    end
                    cur[#cur + 1] = it
                    h = h + ih
                end
                flush()
            end
        end
        local pages = {}
        local function newPage()
            pages[#pages + 1] = { cols = { { y = 0, list = {} }, { y = 0, list = {} } } }
            return pages[#pages]
        end
        local pg = newPage()
        for _, b in ipairs(blocks) do
            local si = b.side == "Right" and 2 or 1
            local ci
            if pg.cols[si].y + b.h <= MAXH then
                ci = si
            elseif pg.cols[3 - si].y + b.h <= MAXH then
                ci = 3 - si
            else
                pg = newPage()
                ci = si
            end
            local col = pg.cols[ci]
            col.list[#col.list + 1] = { b = b, y = col.y }
            col.y = col.y + b.h + 8
        end
        cm.pages[ti] = pages
        return pages
    end

    local function drawItem(it, x, y, w)
        local acc = cm.acc
        local kind = it.kind
        if kind == "toggle" then
            local v = it.h:get() == true
            local hv = hov(x, y, w, 20)
            if hv and M.pressed then
                pcall(it.h.set, it.h, not v)
                v = not v
            end
            box(x + 1, y + 4, 12, 12, v and acc or (hv and C.ctlh or C.ctl), v and acc or C.boxb, 3)
            text(x + 22, y + 3, it.name, v and C.white or C.text, 12)
        elseif kind == "slider" then
            local v = it.h:get()
            if type(v) ~= "number" then v = it.min end
            local span = it.max - it.min
            if span <= 0 then span = 1 end
            local bx, by, bw = x + 1, y + 20, w - 2
            local hv = hov(bx, by - 5, bw, 16)
            if hv and M.pressed and not cm.drag then cm.drag = it end
            if cm.drag == it then
                if M.down then
                    local f = math.max(0, math.min(1, (M.x - bx) / bw))
                    local nv = it.min + f * span
                    local p10 = 10 ^ it.dec
                    nv = math.floor(nv * p10 + 0.5) / p10
                    if nv ~= v then
                        pcall(it.h.set, it.h, nv)
                        v = nv
                    end
                else
                    cm.drag = nil
                end
            elseif hv then
                local step = 1 / (10 ^ it.dec)
                if keyEdge("Left") then
                    v = math.max(it.min, v - step)
                    pcall(it.h.set, it.h, v)
                elseif keyEdge("Right") then
                    v = math.min(it.max, v + step)
                    pcall(it.h.set, it.h, v)
                end
            end
            local f = math.max(0, math.min(1, (v - it.min) / span))
            text(x + 1, y, it.name, C.text, 12)
            text(x + w - 1, y, fmtNum(v, it.dec) .. it.suf, hv and C.white or C.dim, 12, "r")
            rect(bx, by, bw, 6, C.ctl, 3)
            if f > 0 then rect(bx, by, math.max(4, f * bw), 6, acc, 3) end
            rect(bx + f * bw - 3, by - 2, 6, 10, C.white, 3)
        elseif kind == "combo" then
            local v = tostring(it.h:get())
            local by = y + 16
            local hv = hov(x, by, w, 19)
            if hv and M.pressed then
                if cm.dd == it then
                    cm.dd = nil
                else
                    cm.dd = it
                    cm.ddFrame = cm.frameN
                end
            end
            text(x + 1, y, it.name, C.text, 12)
            box(x, by, w, 19, hv and C.ctlh or C.ctl, cm.dd == it and acc or C.boxb, 3)
            text(x + 7, by + 3, v, C.text, 12)
            text(x + w - 8, by + 3, cm.dd == it and "^" or "v", C.dim, 11, "r")
            if cm.dd == it then
                cm.pend[#cm.pend + 1] = { it = it, x = x, y = by + 20, w = w }
            end
        elseif kind == "key" then
            local v = it.h:get()
            local label
            if cm.listen == it then
                label = "[...]"
            elseif type(v) == "string" and v ~= "" then
                label = "[" .. v .. "]"
            elseif type(v) == "boolean" then
                label = v and "[on]" or "[off]"
            else
                label = "[none]"
            end
            local bw = math.max(48, measure(label, 11) + 14)
            local bx = x + w - bw
            local hv = hov(bx, y + 2, bw, 17)
            if hv and M.pressed then
                cm.listen = (cm.listen == it) and nil or it
                cm.listenFrame = cm.frameN
            end
            text(x + 1, y + 3, it.name, C.text, 12)
            box(bx, y + 2, bw, 17, hv and C.ctlh or C.ctl, cm.listen == it and acc or C.boxb, 3)
            text(bx + bw / 2, y + 4, label, cm.listen == it and acc or C.dim, 11, "c")
        elseif kind == "button" then
            local hv = hov(x, y + 2, w, 20)
            if hv and M.pressed and it.cb then pcall(it.cb) end
            box(x, y + 2, w, 20, hv and C.ctlh or C.ctl, hv and acc or C.boxb, 3)
            text(x + w / 2, y + 5, it.name, hv and C.white or C.text, 12, "c")
        elseif kind == "text" then
            local v = tostring(it.h:get() or "")
            local by = y + 16
            local focus = cm.focus == it
            local hv = hov(x, by, w, 19)
            if hv and M.pressed then
                cm.focus = it
                cm.buf = v
                cm.focusFrame = cm.frameN
                focus = true
            end
            if focus then v = cm.buf or v end
            text(x + 1, y, it.name, C.text, 12)
            box(x, by, w, 19, hv and C.ctlh or C.ctl, focus and acc or C.boxb, 3)
            local shown = v
            if focus and math.floor(cm.frameN / 30) % 2 == 0 then shown = shown .. "|" end
            while #shown > 1 and measure(shown, 12) > w - 14 do shown = string.sub(shown, 2) end
            text(x + 7, by + 3, shown, C.text, 12)
        elseif kind == "label" then
            text(x + 1, y + 2, it.name, C.dim, 12)
        end
    end

    local function drawOverlays()
        local list = cm.pend
        cm.modal = nil
        for _, o in ipairs(list) do
            local it = o.it
            local opts = it.opts or {}
            local h = #opts * 19 + 2
            cm.modal = { x = o.x, y = o.y, w = o.w, h = h }
            box(o.x, o.y, o.w, h, C.box, cm.acc, 3)
            local cur = tostring(it.h:get())
            for i, opt in ipairs(opts) do
                local oy = o.y + 1 + (i - 1) * 19
                local hv = inRect(o.x, oy, o.w, 19)
                if hv then rect(o.x + 1, oy, o.w - 2, 19, C.ctlh, 2) end
                text(o.x + 7, oy + 3, tostring(opt), (tostring(opt) == cur) and cm.acc or (hv and C.white or C.text), 12)
                if hv and M.pressed then
                    pcall(it.h.set, it.h, opt)
                    cm.dd = nil
                end
            end
            if M.pressed and cm.ddFrame ~= cm.frameN and not inRect(o.x, o.y, o.w, h) then cm.dd = nil end
        end
        cm.pend = {}
        if not cm.dd then cm.modal = nil end
    end

    cm.setOpen = function(v)
        cm.open = v == true
        pcall(input.set_cursor_unlocked, cm.open)
        if not cm.open then
            cm.dd, cm.listen, cm.focus, cm.drag, cm.wdrag, cm.modal = nil, nil, nil, nil, nil, nil
            if cm.x then pcall(database.write, "gptwin_cm", { x = cm.x, y = cm.y, tab = cm.tab }) end
        end
    end

    cm.onKey = function(inp)
        if not cm.open then return end
        local okN, name = pcall(function() return inp.KeyCode.Name end)
        if not okN or not name or name == "Unknown" then return end
        if cm.listenFrame == cm.frameN or cm.focusFrame == cm.frameN then return end
        if cm.listen then
            if name ~= "Escape" then
                pcall(cm.listen.h.set, cm.listen.h, name)
            end
            cm.listen = nil
            return
        end
        if cm.focus then
            local it = cm.focus
            local buf = cm.buf or ""
            if name == "Return" or name == "Escape" or name == "KeypadEnter" then
                if name ~= "Escape" then pcall(it.h.set, it.h, buf) end
                cm.focus = nil
                return
            elseif name == "Backspace" then
                buf = string.sub(buf, 1, -2)
            elseif name == "Space" then
                buf = buf .. " "
            elseif name == "Comma" then
                buf = buf .. ","
            elseif name == "Period" then
                buf = buf .. "."
            elseif name == "Minus" then
                buf = buf .. "-"
            elseif #name == 1 then
                buf = buf .. string.lower(name)
            else
                local digits = { Zero = "0", One = "1", Two = "2", Three = "3", Four = "4", Five = "5", Six = "6", Seven = "7", Eight = "8", Nine = "9" }
                if digits[name] then buf = buf .. digits[name] else return end
            end
            cm.buf = buf
            pcall(it.h.set, it.h, buf, true)
        end
    end

    local MW, MH = 360, 264
    local MTOP = 56
    local MITH = { toggle = 26, slider = 40, combo = 44, key = 26, button = 30, text = 44, label = 20 }

    cm.mobileMode = function()
        local mode = UI.cmMode:get()
        if mode == "Mobile" then return true end
        if mode == "Desktop" then return false end
        return cm.touch == true or cm.touchEver == true
    end

    cm.mBuild = function(ti)
        local tab = cm.tabs[ti]
        local rows = {}
        local y = 0
        for _, s in ipairs(tab.secs) do
            if #s.items > 0 then
                rows[#rows + 1] = { kind = "title", name = s.title, y = y, h = 22 }
                y = y + 22
                for _, it in ipairs(s.items) do
                    local h = MITH[it.kind] or 22
                    rows[#rows + 1] = { kind = "item", it = it, y = y, h = h }
                    y = y + h
                end
                y = y + 8
            end
        end
        cm.mlist = cm.mlist or {}
        cm.mlist[ti] = { rows = rows, total = y }
        return cm.mlist[ti]
    end

    cm.drawMobile = function(sw, sh, down, pressed, released)
        local S = math.max(0.5, math.min(sh * 0.82 / MH, sw * 0.92 / MW, 6))
        cm.S = S
        if not cm.mx then
            cm.mx = (sw - MW * S) / 2
            cm.my = (sh - MH * S) / 2
        end
        cm.mx = math.max(0, math.min(math.max(0, sw - MW * S), cm.mx))
        cm.my = math.max(0, math.min(math.max(0, sh - MH * S), cm.my))
        cm.ox, cm.oy = cm.mx, cm.my
        local x, y = cm.mx, cm.my
        local acc = cm.acc
        cm.acc = cm.accents[UI.cmAccent:get()] or cm.accents.Pink
        acc = cm.acc
        M.x = x + (cm.rx - x) / S
        M.y = y + (cm.ry - y) / S
        M.down, M.pressed = down, pressed
        local rdy = cm.ry - (cm.lastRy or cm.ry)
        local rdx = cm.rx - (cm.lastRx or cm.rx)
        cm.lastRx, cm.lastRy = cm.rx, cm.ry

        local ti = cm.tab
        if not cm.tabs[ti] then ti = 1 end
        cm.tab = ti
        local data = (cm.mlist and cm.mlist[ti]) or cm.mBuild(ti)
        local top = MTOP
        local bottom = MH - 8
        local viewH = bottom - top
        local maxScroll = math.max(0, data.total - viewH)
        cm.mscroll = cm.mscroll or {}
        local scroll = math.max(0, math.min(cm.mscroll[ti] or 0, maxScroll))
        local blocked = cm.dd ~= nil

        if cm.wdragM then
            if down then
                cm.mx = math.max(0, math.min(math.max(0, sw - MW * S), cm.mx + rdx))
                cm.my = math.max(0, math.min(math.max(0, sh - MH * S), cm.my + rdy))
                cm.ox, cm.oy = cm.mx, cm.my
                x, y = cm.mx, cm.my
            else
                cm.wdragM = nil
            end
        end

        if pressed and not blocked and not cm.wdragM then
            if inRect(x, y + top, MW, viewH) then
                cm.sc = { y0 = cm.ry, s0 = scroll, moved = false }
                cm.svel = 0
            elseif inRect(x, y, MW - 44, 28) then
                cm.wdragM = true
            end
        end
        if cm.sc and down then
            local dy = (cm.ry - cm.sc.y0) / S
            if math.abs(dy) > 8 then cm.sc.moved = true end
            if cm.sc.moved then
                local ns = math.max(0, math.min(maxScroll, cm.sc.s0 - dy))
                cm.svel = ns - scroll
                scroll = ns
            end
        elseif not down and (cm.svel or 0) ~= 0 then
            scroll = math.max(0, math.min(maxScroll, scroll + cm.svel))
            cm.svel = cm.svel * 0.9
            if math.abs(cm.svel) < 0.3 then cm.svel = 0 end
        end
        cm.mscroll[ti] = scroll

        rect(x - 1, y - 1, MW + 2, MH + 2, C.edge, 8)
        rect(x, y, MW, MH, C.bg, 7)

        local wasMoved = cm.sc and cm.sc.moved
        local iw = MW - 28
        local ix = x + 14
        for _, row in ipairs(data.rows) do
            local ry0 = y + top + row.y - scroll
            if row.y - scroll >= 0 and row.y - scroll + row.h <= viewH then
                if row.kind == "title" then
                    text(ix, ry0 + 3, row.name, acc, 12)
                    rect(ix, ry0 + 19, iw, 1, C.boxb, 0)
                else
                    local it = row.it
                    local kind = it.kind
                    if kind == "toggle" then
                        local v = it.h:get() == true
                        local hv = not blocked and hov(ix, ry0, iw, row.h)
                        if hv and pressed then cm.pt = it end
                        if hv and released and cm.pt == it and not wasMoved then
                            pcall(it.h.set, it.h, not v)
                            v = not v
                        end
                        text(ix + 2, ry0 + 6, it.name, v and C.white or C.text, 12)
                        box(ix + iw - 32, ry0 + 5, 30, 16, v and acc or C.ctl, v and acc or C.boxb, 8)
                        rect(ix + iw - (v and 17 or 30), ry0 + 7, 12, 12, C.white, 6)
                    elseif kind == "slider" then
                        local v = it.h:get()
                        if type(v) ~= "number" then v = it.min end
                        local span = it.max - it.min
                        if span <= 0 then span = 1 end
                        local bx, bw = ix + 2, iw - 4
                        local by = ry0 + 24
                        local zone = not blocked and hov(bx - 6, by - 10, bw + 12, 28)
                        if zone and pressed and not cm.drag then
                            cm.drag = it
                            cm.sc = nil
                        end
                        local step = 1 / (10 ^ it.dec)
                        local ax = ix + iw - 38
                        local hvL = not blocked and hov(ax - 2, ry0 + 1, 18, 18)
                        local hvR = not blocked and hov(ax + 18, ry0 + 1, 18, 18)
                        if hvL and pressed then
                            v = math.max(it.min, v - step)
                            pcall(it.h.set, it.h, v)
                        elseif hvR and pressed then
                            v = math.min(it.max, v + step)
                            pcall(it.h.set, it.h, v)
                        end
                        if cm.drag == it then
                            if down then
                                local f = math.max(0, math.min(1, (M.x - bx) / bw))
                                local nv = it.min + f * span
                                local p10 = 10 ^ it.dec
                                nv = math.floor(nv * p10 + 0.5) / p10
                                if nv ~= v then
                                    pcall(it.h.set, it.h, nv)
                                    v = nv
                                end
                            else
                                cm.drag = nil
                            end
                        end
                        local f = math.max(0, math.min(1, (v - it.min) / span))
                        text(ix + 2, ry0 + 3, it.name, C.text, 12)
                        text(ax - 6, ry0 + 3, fmtNum(v, it.dec) .. it.suf, C.dim, 12, "r")
                        box(ax - 2, ry0 + 1, 18, 18, hvL and C.ctlh or C.ctl, C.boxb, 4)
                        text(ax + 7, ry0 + 3, "-", C.white, 13, "c")
                        box(ax + 18, ry0 + 1, 18, 18, hvR and C.ctlh or C.ctl, C.boxb, 4)
                        text(ax + 27, ry0 + 3, "+", C.white, 13, "c")
                        rect(bx, by, bw, 8, C.ctl, 4)
                        if f > 0 then rect(bx, by, math.max(6, f * bw), 8, acc, 4) end
                        rect(bx + f * bw - 6, by - 3, 12, 14, C.white, 6)
                    elseif kind == "combo" then
                        local v = tostring(it.h:get())
                        local hv = not blocked and hov(ix, ry0 + 18, iw, 24)
                        if hv and pressed then cm.pt = it end
                        if hv and released and cm.pt == it and not wasMoved then
                            cm.dd = it
                            cm.ddFrame = cm.frameN
                        end
                        text(ix + 2, ry0 + 2, it.name, C.text, 12)
                        box(ix, ry0 + 18, iw, 24, hv and C.ctlh or C.ctl, C.boxb, 4)
                        text(ix + 8, ry0 + 23, v, C.white, 12)
                        text(ix + iw - 10, ry0 + 23, "v", C.dim, 11, "r")
                    elseif kind == "key" then
                        local v = it.h:get()
                        local lab = type(v) == "string" and v ~= "" and ("[" .. v .. "]") or (v == true and "[on]" or (v == false and "[off]" or "[none]"))
                        text(ix + 2, ry0 + 6, it.name, C.dim, 12)
                        text(ix + iw - 2, ry0 + 6, lab, C.dim, 12, "r")
                    elseif kind == "button" then
                        local hv = not blocked and hov(ix, ry0 + 2, iw, 26)
                        if hv and pressed then cm.pt = it end
                        if hv and released and cm.pt == it and not wasMoved and it.cb then pcall(it.cb) end
                        box(ix, ry0 + 2, iw, 26, hv and C.ctlh or C.ctl, hv and acc or C.boxb, 5)
                        text(ix + iw / 2, ry0 + 8, it.name, hv and C.white or C.text, 12, "c")
                    elseif kind == "text" then
                        text(ix + 2, ry0 + 2, it.name, C.dim, 12)
                        box(ix, ry0 + 18, iw, 24, C.ctl, C.boxb, 4)
                        local val = tostring(it.h:get() or "")
                        while #val > 1 and measure(val, 12) > iw - 16 do val = string.sub(val, 1, -2) end
                        text(ix + 8, ry0 + 23, val, C.dim, 12)
                    elseif kind == "label" then
                        text(ix + 2, ry0 + 3, it.name, C.dim, 12)
                    end
                end
            end
        end

        if maxScroll > 0 then
            local th = math.max(18, viewH * viewH / data.total)
            local tyy = top + (viewH - th) * (scroll / maxScroll)
            rect(x + MW - 6, y + tyy, 3, th, acc, 1, 0.8)
        end

        rect(x, y, MW, top, C.bg, 7)
        rect(x, y + top - 4, MW, 4, C.bg, 0)
        rect(x, y + bottom, MW, MH - bottom, C.bg, 7)
        rect(x, y + bottom, MW, 4, C.bg, 0)
        rect(x, y, MW, 28, C.head, 7)
        rect(x, y + 20, MW, 8, C.head, 0)
        rect(x, y + 28, MW, 2, acc, 0)
        text(x + 12, y + 7, "gpt", C.white, 14)
        text(x + 12 + measure("gpt", 14), y + 7, ".win", acc, 14)
        local hx = hov(x + MW - 40, y, 40, 28)
        if hx and pressed and not blocked then cm.xPress = true end
        if cm.xPress and released then
            cm.xPress = false
            if hx then
                cm.setOpen(false)
                P.sqn, P.txn = 0, 0
                cm.sweep()
                cm.shown = false
                return
            end
        end
        box(x + MW - 34, y + 3, 28, 22, hx and C.ctlh or C.ctl, hx and acc or C.boxb, 5)
        text(x + MW - 20, y + 6, "x", C.white, 13, "c")

        local tw = (MW - 16) / #cm.tabs
        for i, tab in ipairs(cm.tabs) do
            local tx = x + 8 + (i - 1) * tw
            local act = i == ti
            local hv = not blocked and hov(tx, y + 32, tw - 4, 22)
            if hv and pressed then
                cm.tab = i
                cm.dd, cm.drag, cm.sc = nil, nil, nil
            end
            box(tx, y + 32, tw - 4, 22, act and acc or (hv and C.ctlh or C.ctl), act and acc or C.boxb, 5)
            text(tx + (tw - 4) / 2, y + 36, tab.name, act and C.white or C.dim, 12, "c")
        end

        if cm.dd then
            local it = cm.dd
            local opts = it.opts or {}
            local cols = #opts > 6 and 2 or 1
            local rowsN = math.ceil(#opts / cols)
            local pw = cols == 2 and 300 or 200
            local ph = rowsN * 26 + 34
            local px = x + (MW - pw) / 2
            local py = y + math.max(8, (MH - ph) / 2)
            rect(x, y, MW, MH, C.side, 7, 0.75)
            box(px, py, pw, ph, C.box, acc, 6)
            text(px + 10, py + 8, it.name, C.dim, 11)
            local cur = tostring(it.h:get())
            local cw = (pw - 12) / cols
            for i, opt in ipairs(opts) do
                local c = (i - 1) % cols
                local r = math.floor((i - 1) / cols)
                local ox2 = px + 6 + c * cw
                local oy2 = py + 28 + r * 26
                local hv = hov(ox2, oy2, cw - 4, 24)
                local sel = tostring(opt) == cur
                box(ox2, oy2, cw - 4, 24, sel and acc or (hv and C.ctlh or C.ctl), sel and acc or C.boxb, 4)
                text(ox2 + (cw - 4) / 2, oy2 + 5, tostring(opt), sel and C.white or C.text, 12, "c")
                if hv and released and cm.ddFrame ~= cm.frameN and cm.ddArmed then
                    pcall(it.h.set, it.h, opt)
                    cm.dd = nil
                    cm.ddArmed = false
                end
            end
            if released and cm.ddFrame ~= cm.frameN and cm.ddArmed and cm.dd and not inRect(px, py, pw, ph) then
                cm.dd = nil
                cm.ddArmed = false
            end
            if cm.dd and not down then cm.ddArmed = true end
        else
            cm.ddArmed = false
        end

        if released then
            cm.sc = nil
            cm.pt = nil
            cm.drag = nil
        end
        cm.sweep()
    end

    cm.frame = function()
        cm.frameN = cm.frameN + 1
        local kd = false
        do
            local ok, d = pcall(input.is_key_down, UI.cmKey:get())
            kd = ok and d == true
        end
        if kd and not cm.kHeld then cm.setOpen(not cm.open) end
        cm.kHeld = kd

        if cm.frameN % 30 == 1 or not cm.sw then
            cm.sw, cm.sh = render.screen_size()
            local okT, tv = pcall(input.is_touch)
            cm.touch = okT and tv == true
        end
        local sw, sh = cm.sw, cm.sh
        if not cm.open and not (UI.cmBtn:get() or cm.touch) then
            if cm.shown then
                P.sqn, P.txn = 0, 0
                cm.sweep()
                cm.shown = false
            end
            return
        end
        local okM, rx, ry = pcall(input.get_pointer_position)
        if not okM or not rx then
            okM, rx, ry = pcall(input.get_mouse_position)
        end
        if okM and rx then
            cm.rx, cm.ry = rx, ry
        end
        cm.rx, cm.ry = cm.rx or 0, cm.ry or 0
        local okP, dn = pcall(input.is_pointer_down)
        local down = okP and dn == true
        if not down then
            local okH, hd = pcall(input.is_held)
            down = okH and hd == true
        end
        local pressed = down and not cm.prevDown
        local released = cm.prevDown and not down
        cm.prevDown = down

        P.sqn, P.txn, P.z = 0, 0, 0
        cm.pend = {}

        if not cm.open then
            cm.S, cm.ox, cm.oy = 1, 0, 0
            if UI.cmBtn:get() or cm.touch then
                local kb = math.max(1, sh / 420)
                cm.bx = cm.bx or math.floor(10 * kb)
                cm.by = cm.by or math.floor(sh * 0.4)
                local bs = 44
                cm.S, cm.ox, cm.oy = kb, cm.bx, cm.by
                local hvb = hitScr(cm.bx - 8 * kb, cm.by - 8 * kb, (bs + 16) * kb, (bs + 16) * kb)
                if pressed and hvb then
                    if cm.touch then cm.touchEver = true end
                    cm.setOpen(true)
                end
                rect(cm.bx - 1, cm.by - 1, bs + 2, bs + 2, C.edge, 9)
                rect(cm.bx, cm.by, bs, bs, hvb and C.ctlh or C.head, 8)
                rect(cm.bx + 8, cm.by + bs - 8, bs - 16, 2, cm.acc, 0)
                text(cm.bx + bs / 2, cm.by + 11, "gpt", C.white, 13, "c")
                cm.shown = true
            elseif cm.shown then
                cm.shown = false
            end
            cm.sweep()
            if not cm.open then return end
            P.sqn, P.txn, P.z = 0, 0, 0
        end
        cm.shown = true

        if cm.mobileMode() then
            cm.drawMobile(sw, sh, down, pressed, released)
            return
        end

        if not cm.x then
            cm.x = 40
            cm.y = 20
            local okD, d = pcall(database.read, "gptwin_cm")
            if okD and type(d) == "table" and type(d.x) == "number" and type(d.y) == "number" then
                cm.x, cm.y = d.x, d.y
                if type(d.tab) == "number" and cm.tabs[d.tab] then cm.tab = d.tab end
            else
                cm.centerPending = true
            end
        end

        local sc = UI.cmScale:get()
        local S = 1
        if sc == "Auto" then
            S = math.max(0.5, math.min(1, (sh - 12) / WIN_H, (sw - 12) / WIN_W))
        else
            S = (tonumber(string.match(sc, "%d+")) or 100) / 100
        end
        cm.S = S
        if cm.centerPending then
            cm.x = math.floor((sw - WIN_W * S) / 2)
            cm.y = math.floor((sh - WIN_H * S) / 2)
            cm.centerPending = false
        end
        cm.x = math.max(0, math.min(math.max(0, sw - WIN_W * S), cm.x))
        cm.y = math.max(0, math.min(math.max(0, sh - WIN_H * S), cm.y))
        cm.ox, cm.oy = cm.x, cm.y

        M.x = cm.x + (cm.rx - cm.x) / S
        M.y = cm.y + (cm.ry - cm.y) / S
        M.down = down
        M.pressed = pressed

        local an = UI.cmAccent:get()
        cm.acc = cm.accents[an] or cm.accents.Pink
        local acc = cm.acc

        if cm.wdrag then
            if M.down then
                local okD, ddx, ddy = pcall(input.get_mouse_delta)
                if okD and ddx then
                    cm.x = math.max(0, math.min(math.max(0, sw - WIN_W * S), cm.x + ddx))
                    cm.y = math.max(0, math.min(math.max(0, sh - WIN_H * S), cm.y + ddy))
                    cm.ox, cm.oy = cm.x, cm.y
                end
            else
                cm.wdrag = nil
            end
        elseif M.pressed and not cm.modal and inRect(cm.x, cm.y, WIN_W - 44, HEAD_H) then
            cm.wdrag = true
            pcall(input.get_mouse_delta)
        end

        local x, y = cm.x, cm.y
        rect(x - 1, y - 1, WIN_W + 2, WIN_H + 2, C.edge, 7)
        rect(x, y, WIN_W, WIN_H, C.bg, 6)
        rect(x, y, WIN_W, HEAD_H, C.head, 6)
        rect(x, y + HEAD_H - 8, WIN_W, 8, C.head, 0)
        rect(x, y + HEAD_H, WIN_W, 2, acc, 0)
        text(x + 16, y + 9, "gpt", C.white, 16)
        text(x + 16 + measure("gpt", 16), y + 9, ".win", acc, 16)
        text(x + WIN_W - 50, y + 12, "femboy edition", C.dim, 11, "r")
        do
            local hvx = hov(x + WIN_W - 38, y + 5, 28, 24)
            if hvx and M.pressed and not cm.modal then
                cm.setOpen(false)
                P.sqn, P.txn = 0, 0
                cm.sweep()
                cm.shown = false
                return
            end
            box(x + WIN_W - 38, y + 5, 28, 24, hvx and C.ctlh or C.ctl, hvx and acc or C.boxb, 4)
            text(x + WIN_W - 24, y + 9, "x", hvx and C.white or C.dim, 13, "c")
        end

        rect(x, y + HEAD_H + 2, SIDE_W, WIN_H - HEAD_H - 2, C.side, 6)
        rect(x, y + HEAD_H + 2, SIDE_W, 10, C.side, 0)
        rect(x + SIDE_W - 10, y + HEAD_H + 2, 10, WIN_H - HEAD_H - 2, C.side, 0)
        rect(x + SIDE_W, y + HEAD_H + 2, 1, WIN_H - HEAD_H - 2, C.edge, 0)
        text(x + 16, y + HEAD_H + 14, "MENU", C.dim, 10)
        for i, tab in ipairs(cm.tabs) do
            local ty = y + HEAD_H + 32 + (i - 1) * 34
            local act = cm.tab == i
            local hv = hov(x + 8, ty, SIDE_W - 16, 28)
            if hv and M.pressed and not cm.modal then
                cm.tab = i
                cm.dd, cm.listen, cm.focus = nil, nil, nil
            end
            if act then
                rect(x + 8, ty, SIDE_W - 16, 28, C.ctl, 4)
                rect(x + 8, ty + 6, 3, 16, acc, 1)
            elseif hv then
                rect(x + 8, ty, SIDE_W - 16, 28, C.edge, 4, 0.6)
            end
            text(x + 22, ty + 7, tab.name, act and acc or (hv and C.white or C.dim), 13)
        end
        text(x + 16, y + WIN_H - 24, "v18 | " .. an, C.dim, 10)

        local pages = cm.pages[cm.tab] or build(cm.tab)
        local pi = math.max(1, math.min(cm.page[cm.tab] or 1, #pages))
        cm.page[cm.tab] = pi
        local cx, cy = x + SIDE_W + 14, y + HEAD_H + 14
        for n = 1, #pages do
            local px = cx + (n - 1) * 28
            local act = n == pi
            local hv = hov(px, cy, 24, 18)
            if hv and M.pressed and not cm.modal then
                cm.page[cm.tab] = n
                pi = n
                cm.dd, cm.listen, cm.focus = nil, nil, nil
            end
            box(px, cy, 24, 18, act and acc or (hv and C.ctlh or C.ctl), act and acc or C.boxb, 3)
            text(px + 12, cy + 3, tostring(n), act and C.white or C.dim, 11, "c")
        end
        text(x + WIN_W - 16, cy + 3, string.upper(cm.tabs[cm.tab].name) .. "  " .. pi .. "/" .. #pages, C.dim, 11, "r")

        local page = pages[pi]
        local oy = cy + 28
        for ci = 1, 2 do
            local gx = cx + (ci - 1) * (COLW + 12)
            for _, ent in ipairs(page.cols[ci].list) do
                local b = ent.b
                local gy = oy + ent.y
                box(gx, gy + 7, COLW, b.h - 7, C.box, C.boxb, 4)
                local tw = measure(b.title, 12)
                rect(gx + 10, gy + 1, tw + 10, 14, C.bg, 0)
                text(gx + 15, gy + 1, b.title, C.text, 12)
                rect(gx + 11, gy + 22, 18, 1, acc, 0)
                local iy = gy + 28
                for _, it in ipairs(b.items) do
                    drawItem(it, gx + 12, iy, COLW - 24)
                    iy = iy + (ITH[it.kind] or 20)
                end
            end
        end
        drawOverlays()
        cm.sweep()
    end

    cm.shutdown = function()
        if cm.open then pcall(input.set_cursor_unlocked, false) end
        for _, o in ipairs(P.sq) do pcall(function() o:Remove() end) end
        for _, o in ipairs(P.tx) do pcall(function() o:Remove() end) end
        P.sq, P.tx, P.sqc, P.txc = {}, {}, {}, {}
        pcall(function() if cm.conn then cm.conn:Disconnect() end end)
    end

    pcall(function()
        local uis = game:GetService("UserInputService")
        cm.conn = uis.InputBegan:Connect(function(inp) cm.onKey(inp) end)
    end)
    client.set_event_callback("paint", function(_) safe("cm", cm.frame) end)
    client.set_event_callback("shutdown", function() cm.shutdown() end)
end

do
    local PH = {
        side = false, stillAt = nil, landUntil = 0, wasGround = true, apexY = nil, apexT = nil, apexVy = 0,
        apexAt = -100, apexUntil = 0, airAt = -100, flickPitch = 0, post = nil, trapSide = nil, trapWritten = nil,
        dm = {}, dormN = 0, tx = {}, count = {}
    }
    K.ph = PH

    local function chargedDt()
        local ok, v = pcall(rage.is_double_tap_charged)
        return ok and v == true
    end

    local function grounded(me)
        local ok, v = pcall(movement.is_grounded, me)
        return ok and v == true
    end

    local function speedOf(me)
        local ok, v = pcall(entity.get_player_speed, me)
        if ok and type(v) == "number" then return v end
        return 0
    end

    local function bump(k)
        PH.count[k] = (PH.count[k] or 0) + 1
    end

    K.phTick = function(tc, now, me)
        if not me then return end
        if UI.phApex:get() and not grounded(me) then
            local pos = entity.get_player_position(me)
            if pos and type(pos.Y) == "number" then
                if PH.apexY ~= nil and PH.apexT ~= nil and now > PH.apexT then
                    local vy = (pos.Y - PH.apexY) / (now - PH.apexT)
                    if PH.apexVy > 1.5 and vy <= 0.5 and tc - PH.apexAt > 16 then
                        PH.apexAt = tc
                        PH.apexUntil = tc + 8
                        local shifted = false
                        if chargedDt() then
                            local ok, did = pcall(rage.shift_ticks, 14, false)
                            shifted = ok and did == true
                        end
                        if not shifted then pcall(aa.force_teleport) end
                        PH.side = not PH.side
                        bump("apex")
                        K.xMark("APEX")
                    end
                    PH.apexVy = vy
                end
                PH.apexY, PH.apexT = pos.Y, now
            end
        else
            PH.apexY, PH.apexT, PH.apexVy = nil, nil, 0
        end
        K.phDormTick(tc, now)
    end

    K.phPlan = function(P, tc, now)
        PH.post = nil
        local me = lp()
        if not me then return end
        local gr = grounded(me)
        local spd = speedOf(me)

        if UI.phBrk:get() then
            local okI, info = pcall(aa.get_info)
            if okI and type(info) == "table" and info.defensive == true then
                if math.random(0, 1) == 1 then PH.brkDir = -(PH.brkDir or 1) end
                P.yaw = math.max(-180, math.min(180, math.random(-180, 180) * (PH.brkDir or 1) + math.random(-15, 15)))
                P.inv = math.random(0, 1) == 1
                bump("brk")
            end
        end

        if UI.phFlick:get() and gr and spd > 0.3 and spd < 7 then
            P.yaw = PH.side and 90 or -90
            P.inv = PH.side
            if UI.phFlickMode:get() == "Slow" then
                if tc % 8 == 0 then PH.flickPitch = math.random(-6, 6) end
                P.pitch = PH.flickPitch
            else
                P.pitch = 89
                if tc % 7 == 0 and chargedDt() then pcall(rage.shift_ticks, 14, false) end
            end
            if tc % 6 == 0 then PH.side = not PH.side end
            bump("flick")
        end

        if UI.phLand:get() then
            if PH.wasGround == false and gr then PH.landUntil = now + 0.25 end
            PH.wasGround = gr
            if now < PH.landUntil then
                P.inv = not (P.inv == true)
                bump("land")
            end
        end

        if UI.phApex:get() and tc < PH.apexUntil then
            P.inv = not (P.inv == true)
        end

        if UI.phTrap:get() and gr and spd < 0.3 then
            if PH.stillAt == nil then PH.stillAt = now end
            local cyc = math.floor((now - PH.stillAt - 0.22) / 1.1)
            if cyc < 0 then cyc = 0 end
            local side = cyc % 2 == 0
            P.pitch = side and "Down" or "Up"
            P.limit = 84
            P.inv = side
            PH.trapSide = side
            PH.post = { real = side and -84 or 84, trap = true }
        else
            PH.stillAt = nil
            PH.trapSide = nil
        end

        if UI.phAir:get() and not gr then
            if chargedDt() and tc - PH.airAt >= 4 then
                PH.airAt = tc
                local ok, did = pcall(rage.shift_ticks, 14, false)
                if ok and did == true then bump("airtp") end
            elseif tc % 8 == 7 then
                P.teleport = true
                P.unchoke = true
                bump("airtp")
            else
                P.lagOn = true
                P.lagLimit = 14
            end
        end

        if UI.phPose:get() then
            local l, r = UI.phPoseL:get(), UI.phPoseR:get()
            PH.post = { l = l, r = r }
            P.limit = math.max(l, r, 1)
            bump("pose")
        end

        if UI.phLatch:get() and tc % 3 ~= 2 then
            if tc % 3 == 0 then PH.side = not PH.side end
            P.limit = 84
            P.inv = PH.side
            P.yaw = PH.side and 84 or -84
            P.pitch = 89
            bump("latch")
        end

        if UI.phPitch:get() then
            local d = UI.phPitchDir:get()
            P.pitch = d == "Up" and 89 or (d == "Zero" and 0 or -89)
            bump("plock")
        end
    end

    K.phPost = function()
        local po = PH.post
        if po then
            if po.trap then
                if PH.trapWritten ~= PH.trapSide then
                    PH.trapWritten = PH.trapSide
                    pcall(aa.override_desync, po.real, -po.real)
                    bump("trap")
                end
            else
                PH.trapWritten = nil
                pcall(aa.override_desync, po.l, -po.r)
            end
        elseif PH.trapWritten ~= nil then
            PH.trapWritten = nil
            pcall(aa.override_desync, nil, nil)
        end
    end

    K.phDormTick = function(tc, now)
        if not UI.phDorm:get() then
            if PH.dormN > 0 then
                for e, d in pairs(PH.dm) do
                    if d.on then pcall(plist.set, e, "High priority", false) end
                end
                PH.dm = {}
                PH.dormN = 0
            end
            return
        end
        if tc % 2 ~= 0 then return end
        local hold = UI.phDormHold:get()
        local seenNow = {}
        for _, e in ipairs(getEnemies()) do
            if alive(e) then
                seenNow[e] = true
                local d = PH.dm[e]
                if not d then
                    d = { seen = now, on = false }
                    PH.dm[e] = d
                end
                local okP, pos = pcall(entity.get_player_position, e)
                if okP and pos then
                    d.pos = pos
                    d.seen = now
                    if d.on then
                        d.on = false
                        pcall(plist.set, e, "High priority", false)
                    end
                end
            end
        end
        local n = 0
        for e, d in pairs(PH.dm) do
            if not alive(e) then
                PH.dm[e] = nil
            else
                local age = now - d.seen
                if age > 0.25 and age <= hold and d.pos then
                    if not d.on then
                        d.on = true
                        bump("dorm")
                        pcall(plist.set, e, "High priority", true)
                    end
                    n = n + 1
                elseif d.on then
                    d.on = false
                    pcall(plist.set, e, "High priority", false)
                end
            end
        end
        PH.dormN = n
    end

    K.phPaint = function(now)
        local want = UI.phDorm:get() and UI.phDormMark:get() and PH.dormN > 0
        local used = 0
        if want then
            for e, d in pairs(PH.dm) do
                if d.on and d.pos then
                    local ok, x, y, on = pcall(render.world_to_screen, d.pos + Vector3.new(0, 2.5, 0))
                    if ok and on then
                        used = used + 1
                        local t = PH.tx[used]
                        if not t then
                            t = Drawing.new("Text")
                            t.Size = 11
                            t.Outline = true
                            t.OutlineColor = Color3.fromRGB(0, 0, 0)
                            t.Color = Color3.fromRGB(255, 120, 190)
                            PH.tx[used] = t
                        end
                        t.Text = string.format("DORMANT %.1fs", math.max(0, UI.phDormHold:get() - (now - d.seen)))
                        t.Position = Vector2.new(x - 30, y)
                        t.Visible = true
                    end
                end
            end
        end
        for i = used + 1, #PH.tx do PH.tx[i].Visible = false end
    end

    K.phShutdown = function()
        for e, d in pairs(PH.dm) do
            if d.on then pcall(plist.set, e, "High priority", false) end
        end
        for _, t in ipairs(PH.tx) do pcall(function() t:Remove() end) end
        PH.tx = {}
    end

    client.set_event_callback("paint", function(_) safe("phpaint", K.phPaint, globals.curtime()) end)
    client.set_event_callback("shutdown", function() safe("phdown", K.phShutdown) end)
end

print("[gpt.win] Loaded v24 (Net Twist Exact Resolver + Classic Resolver Default + Phobia Exploits + Dormant + Mobile Menu + Resolver v10 Ensemble + Optimized + Resolver Mode + Instant Fire + Mobile Menu + Fatality-style Custom Menu + Lag Tracker + Peek Marker + Notifications + Resolver v9 + Inspector + Visual Control + Resolver v9 + ESP/Radar/Arrows + Adaptive AA + Config Share + Rage v12 + Zeus + Visuals v12 + Resolver v8 + Dodge + AI Peek + Resolver v7 + Exploits++ + Resolver v6 + Exploits+ + Resolver v5.1 + Desync Engine + Smart Rage + Statistics + Anti-Fire v2 + Auto Tuner)")
