-- varth_p2_bot.lua
-- MAME 0.289 autoboot script: an autonomous player 2 bot for Varth.
--
-- It only writes the emulated P2 input fields (directions, Button 1, Button 2).
-- It never writes game RAM, never changes lives/score/weapons, and never uses cheats.
--
-- What it does while a 2P game is running:
--   * pulses P2 Button 1 (no auto-fire in this game: a held button stops firing);
--   * reads active objects from the game's object pools and predicts their motion;
--   * uses each object's real hit box (from the game's own kBoxes table) to dodge
--     bullets, enemies, large shots and the 192-pixel laser beams alike;
--   * deliberately pays no attention to the two pods as protection: it dodges every shot;
--   * in the six wall areas, follows the game's own terrain collision map so that
--     cliffs, rows of obstacles and other solid ground are never entered;
--   * presses P2 Button 2 (bomb) when the chosen escape path still collides;
--   * chases the real pickup bodies (frames 0x61xxx) when safe, preferring POW and
--     items that match the gun currently equipped (instead of switching weapon type);
--   * drifts into horizontal alignment with the closest slow target to aim its guns;
--   * during the pod-select screen it taps P2 Button 1 to confirm P2's pods.
--
-- P2 inputs on :IN1 (active-low): Right 256, Left 512, Down 1024, Up 2048,
-- Button 1 4096, Button 2 8192 (bomb!), Button 3 16384 (left alone).
--
-- Varth RAM (offsets from 0xFF0000): the 64 KiB main RAM is at FF0000-FFFFFF.
-- P2 = 0xFF8400: there +00, kind +02, doing +04, X +08, Y +0C, frame +14,
--                 score +90, lives +A4, power +B1, weapon type +B2, bombs +B3, invuln +23.
-- P1 = 0xFF8300.  Camera X/Y = 0x82BA/0x82BC.  State = 0x82A6/0x82AE/0x8000/4/8.
-- Objects live at addresses 0xFF0000 + 0x0E (mod 0x40), one 0x40-byte record each.

local machine = manager.machine
if machine == nil then return end

local in1 = machine.ioport.ports[":IN1"]
local main = machine.memory.shares["mainram"] or machine.memory.shares[":mainram"]
local rom = machine.memory.regions[":maincpu"]
local gfx = machine.memory.shares[":gfxram"] or machine.memory.shares["gfxram"]
if in1 == nil or main == nil or rom == nil then
  local f = io.open("scripts/varth_p2_bot.log", "w")
  if f then f:write("init failed: missing ioport/ram/rom\n"); f:close() end
  return
end

local function field_or_nil(mask)
  local ok, f = pcall(function() return in1:field(mask) end)
  if ok then return f end
  return nil
end

local P2 = {
  right = field_or_nil(256), left = field_or_nil(512),
  down = field_or_nil(1024), up = field_or_nil(2048),
  b1 = field_or_nil(4096), b2 = field_or_nil(8192),
}

-- ---- tunables -------------------------------------------------------------
local FIRE_ON_FRAMES = 2       -- pulse: 2 frames pressed...
local FIRE_OFF_FRAMES = 2      -- ...2 frames released (holding stops firing in Varth)
local BOMB_HOLD_FRAMES = 2     -- hold the bomb button for this many frames
local BOMB_COOLDOWN = 90       -- minimum frames between two bomb attempts
local HORIZON = 32             -- frames of collision prediction
local NEAR_FRAMES = 12         -- danger window used for the emergency bomb test
local VX = 2.25                -- player horizontal speed, pixels/frame
local VY = 2.5                 -- player vertical control speed, pixels/frame
local SAFE_MARGIN = 5          -- extra clearance around a threat's true hit box
local PLAYER_RADIUS = 4        -- generous radius of P2's own hit box
local HOME_REL_Y = 124         -- comfortable screen row (up coordinate)
local ITEM_WEIGHT = 0.20       -- attraction to a pickup body
local AIM_WEIGHT = 0.035       -- attraction to a slow target's column
local HOME_WEIGHT = 0.015
local TOGGLE_TOKEN = "KEYCODE_F2"

local K_BOXES = 0x08F246       -- object hit-box table in program ROM (148 x 8 bytes)
local BOX_COUNT = 148
local TERRAIN_BASE = 0x18000    -- :gfxram file-offset of the 4-byte terrain cells
local TERRAIN_SHAPES = 0x4A46   -- ROM table: class byte -> collision behaviour
local TERRAIN_AREAS = { [4] = true, [11] = true, [16] = true,
                        [25] = true, [26] = true, [27] = true }
local TERRAIN_RADIUS = 8        -- plane radius 4 + 4 px cushion against solid cells
local TERRAIN_REFRESH = 30      -- rebuild the cached 4 KiB tile flags every 30 frames

-- object pools that are always friendly: player shots and the two pods
local SHOT_POOL_FIRST = 0x9F8E
local SHOT_POOL_LAST = 0xAF4E  -- inclusive
local POD_OFFSETS = { [0xAF8E] = true, [0xAFCE] = true }
-- --------------------------------------------------------------------------

local LOG_FILE = "scripts/varth_p2_bot.log"
local STATUS_FILE = "scripts/varth_p2_status.txt"
local TELEMETRY_FILE = "scripts/varth_p2_telemetry.csv"
local frame = 0
local logf = io.open(LOG_FILE, "w")
local function log(msg)
  if logf then
    logf:write(string.format("%7d  %s\n", frame or 0, tostring(msg)))
    logf:flush()
  end
end

-- RAM helpers (all arguments are offsets from 0xFF0000, i.e. 0..65535)
local function r8(off) return main:read_u8(off) end
local function r16(off)
  return main:read_u8(off) * 256 + main:read_u8(off + 1)
end
local function rs16(off)
  local v = r16(off)
  if v >= 0x8000 then v = v - 0x10000 end
  return v
end
local function r32(off)
  return r16(off) * 65536 + r16(off + 2)
end
-- World and camera coordinates are 16-bit quantities that wrap.  The user's
-- long run went past 32767 in areas 14 and 23; never subtract them directly.
local function wrap16(v)
  v = v % 65536
  if v >= 32768 then v = v - 65536 end
  return v
end
local function delta16(to, from)
  return wrap16(to - from)
end
local function rom8(a) return rom:read_u8(a) end
local function rom16(a) return rom:read_u8(a) * 256 + rom:read_u8(a + 1) end
local function roms16(a)
  local v = rom16(a)
  if v >= 0x8000 then v = v - 0x10000 end
  return v
end

-- Preload the game's hit boxes.  Each entry: startUp, extentUp, startAcross, extentAcross.
-- The box rectangles are in (along=up, across=horizontal) object coordinates.
local boxes = {}
for i = 0, BOX_COUNT - 1 do
  local a = K_BOXES + 8 * i
  local su, eu = roms16(a), rom16(a + 2)
  local sa, ea = roms16(a + 4), rom16(a + 6)
  local hx, hy = ea * 0.5, eu * 0.5
  boxes[i] = { su = su, eu = eu, sa = sa, ea = ea, hx = hx, hy = hy,
               geo = math.sqrt(hx * hx + hy * hy) }
end

-- Terrain collision cache.  $1123A only tests the ground in areas 4, 11, 16, 25,
-- 26 and 27.  The game stores a 16x64 grid per 256-pixel X page (4 pages) at
-- :gfxram+0x18000; cell bytes +2 hold a class (low two bits are flags), and
-- $4A46 + 2*class is the shape entry whose bit 0 says whether it blocks a plane.
-- Treating every blocking cell as a solid 16x16 square is deliberately
-- conservative, but its boundary agrees with the game's map instead of trying
-- to guess cliffs and rows of obstacles from their sprites.
local terrainSolid = {}
local terrainHasSolid = false
local terrainAreaLoaded = -1
local terrainRefreshedAt = -1000
local terrainActive, terrainLive = false, false

local function reload_terrain(area)
  terrainAreaLoaded = area
  terrainRefreshedAt = frame
  terrainHasSolid = false
  if gfx == nil then return end
  for idx = 0, 4095 do
    local cls = gfx:read_u8(TERRAIN_BASE + idx * 4 + 2) & 0xFC
    local solid = false
    if cls ~= 0 then
      solid = (rom8(TERRAIN_SHAPES + cls * 2) & 1) ~= 0
    end
    terrainSolid[idx] = solid
    if solid then terrainHasSolid = true end
  end
end

local function terrain_cell_solid(tx, ty)
  local idx = (tx & 0xF) + 16 * (ty & 0x3F) + 1024 * ((tx >> 4) & 3)
  return terrainSolid[idx] == true
end

-- Does a circle of radius r at world (x,y) overlap a solid terrain cell?
local function terrain_hits(x, y, r)
  if not terrainLive then return false end
  local tx0 = math.floor((x - r) / 16)
  local tx1 = math.floor((x + r) / 16)
  local ty0 = math.floor((y - r) / 16)
  local ty1 = math.floor((y + r) / 16)
  local r2 = r * r
  for ty = ty0, ty1 do
    local y0, y1 = ty * 16, ty * 16 + 16
    local ny = y
    if ny < y0 then ny = y0 elseif ny > y1 then ny = y1 end
    local dy = ny - y
    for tx = tx0, tx1 do
      if terrain_cell_solid(tx, ty) then
        local x0, x1 = tx * 16, tx * 16 + 16
        local nx = x
        if nx < x0 then nx = x0 elseif nx > x1 then nx = x1 end
        local dx = nx - x
        if dx * dx + dy * dy <= r2 then return true end
      end
    end
  end
  return false
end

-- Point-to-cell distance, limited to maxr pixels; used only for the monitor.
local function terrain_clearance(x, y, maxr)
  if not terrainLive then return math.huge end
  local best = math.huge
  local tx0 = math.floor((x - maxr) / 16)
  local tx1 = math.floor((x + maxr) / 16)
  local ty0 = math.floor((y - maxr) / 16)
  local ty1 = math.floor((y + maxr) / 16)
  for ty = ty0, ty1 do
    local y0, y1 = ty * 16, ty * 16 + 16
    local ny = y
    if ny < y0 then ny = y0 elseif ny > y1 then ny = y1 end
    local dy = ny - y
    for tx = tx0, tx1 do
      if terrain_cell_solid(tx, ty) then
        local x0, x1 = tx * 16, tx * 16 + 16
        local nx = x
        if nx < x0 then nx = x0 elseif nx > x1 then nx = x1 end
        local dx = nx - x
        local d = math.sqrt(dx * dx + dy * dy)
        if d < best then best = d end
      end
    end
  end
  return best
end

local enabled = true
local prev_toggle = false
local input = machine.input
local toggle_code = nil
pcall(function() toggle_code = input:code_from_token(TOGGLE_TOKEN) end)

local prev_camY = nil
local scrollY = 0.5
local track = {}
local refresh_at = 0

local last_mode = nil
local last_log_frame = -1000
local last_power = -1
local last_wtype = -1
local last_pod_on, last_pod_type = -1, -1
local bombs_used = 0

local bomb_hold_until = -1
local next_bomb_frame = -1
local prev_move_x, prev_move_y = 0, 0
local last_lives_seen = nil
local last_bombs_seen = nil
local last_there_seen = nil

local telemetryf = io.open(TELEMETRY_FILE, "w")
if telemetryf then
  telemetryf:write("frame,mode,area,rank,lives,power,bombs,inv,there,doing,p2x,p2y,p1x,p1y,camx,camy,threats,gap_now,move_x,move_y,dash,fire,bomb,item,aim,score,wtype,pod_on,pod_type,pod_pwr,terrain,tblocked,tgap,near1,near2\n")
  telemetryf:flush()
end

-- Snapshot of what the bot currently sees/does, shared with the monitor files.
local S = {
  frame = 0, mode = "boot", enabled = true, active = false,
  area = 0, rank = 0, lives = 0, power = 0, bombs = 0, inv = 0,
  there = 0, doing = 0, x = 0, y = 0, p1x = 0, p1y = 0,
  camx = 0, camy = 0, threats = 0, gap = 0, move = "0,0",
  mx = 0, my = 0, dash = false, fire = false, bomb = false,
  item = "-", aim = "-", score = 0, wtype = 0,
  pod_on = 0, pod_type = 0, pod_pwr = 0,
  terrain = 0, tblocked = 0, tgap = 0, near1 = "-", near2 = "-",
}

local function set_field(f, on)
  if f == nil then return end
  if on then f:set_value(1) else f:clear_value() end
end

local function release_control()
  set_field(P2.right, false); set_field(P2.left, false)
  set_field(P2.up, false); set_field(P2.down, false)
  set_field(P2.b1, false); set_field(P2.b2, false)
end

local function fire_pulse()
  local period = FIRE_ON_FRAMES + FIRE_OFF_FRAMES
  return (frame % period) < FIRE_ON_FRAMES
end

local function screen_position(x, y, camX, camY)
  -- x (across), y (up): screen_x is 0..223 horizontal; screen_y is measured
  -- from the bottom of the visible play field, 0..383.
  return delta16(x, camX) - 16, delta16(y, camY)
end

local function mode_name(show, step, part, aStep)
  if show ~= 0 then return "attract" end
  if step == 2 and part == 0 then return "pod_select" end
  if step == 2 and part == 2 and aStep == 2 then return "playing" end
  if step == 2 and part == 2 and aStep == 4 then return "area_over" end
  return "other"
end

-- Item kind is the animation-object family, NOT the item type.  These frame
-- blocks were identified by controlled collections in a debug run:
--   kind 00, 0x6123E..0x61257 = POW (power +1 for every main weapon)
--   kind 01, 0x6126C..0x61287 = Machine Gun item (upgrades only if type 0)
--   kind 01, 0x61288..0x612A3 = Wide item        (upgrades only if type 2)
--   kind 01, 0x612A4..0x612BF = Laser item       (upgrades only if type 4)
--   kind 04, 0x613xx         = cycling pod item (Homing / Missile / Napalm)
-- Taking a main item of another type only switches the weapon, so POW is
-- always best, a matching main-shot item is next, and other items are a
-- fallback.  If P2 has no pods yet, getting any pod is a big upgrade, so that
-- moves ahead of off-type main items until the first pod item is collected.
local function item_priority(kind, fv, wtype, podPresent)
  if kind == 0x00 and fv >= 0x6123E and fv < 0x61258 then return 4 end
  if kind == 0x01 then
    if fv >= 0x6126C and fv < 0x61288 then
      return (wtype == 0) and 3 or 1
    elseif fv >= 0x61288 and fv < 0x612A4 then
      return (wtype == 2) and 3 or 1
    elseif fv >= 0x612A4 and fv < 0x612C0 then
      return (wtype == 4) and 3 or 1
    end
  end
  if kind == 0x04 and fv >= 0x61300 and fv < 0x61400 then
    -- The pod capsule's icon cycles H/M/N while it waits.  Trying to catch
    -- the matching phase is unreliable (it can change on the frame you touch
    -- it), so take the first pod when we have none and never switch a type we
    -- already have.  The main-shot priority above is unaffected.
    return (podPresent == 0) and 2 or 1
  end
  return 1
end

local function choose_item(px, py, camX, camY, objects)
  local best, bestd, bestPri = nil, 1e12, -1
  for i = 1, #objects do
    local o = objects[i]
    if o.item then
      local sx, syUp = screen_position(o.cx, o.cy, camX, camY)
      local dy = delta16(o.cy, py)
      if not o.mainOffType and not o.podOffType
         and sx >= 6 and sx <= 218 and syUp >= 12 and syUp <= 340 and dy >= -36 then
        local d = math.abs(delta16(o.cx, px)) + math.abs(dy)
        local pri = o.priority or 1
        o.priority = pri
        if pri > bestPri or (pri == bestPri and d < bestd) then
          bestPri, bestd, best = pri, d, o
        end
      end
    end
  end
  return best
end

-- Closest slow object above P2, used only for horizontal aiming.
local function choose_aim(px, py, camX, camY, hazards)
  local best, bestd = nil, 1e12
  for i = 1, #hazards do
    local h = hazards[i]
    local dy = delta16(h.cy, py)
    if h.speed < 1.35 and dy > 24 then
      local sx, syUp = screen_position(h.cx, h.cy, camX, camY)
      if sx >= -4 and sx <= 228 and syUp >= 4 and syUp <= 382 then
        local d = math.abs(delta16(h.cx, px)) + math.abs(dy)
        if d < bestd then bestd = d; best = h end
      end
    end
  end
  return best
end

local function write_status()
  local f = io.open(STATUS_FILE, "w")
  if not f then return end
  local nowText = "?"
  pcall(function() nowText = os.date("%H:%M:%S") end)
  f:write(string.format(
    "frame=%d\nclock=%s\nmode=%s\nenabled=%d\nactive=%d\narea=%d\nrank=%d\nlives=%d\npower=%d\nwtype=%d\npod_on=%d\npod_type=%d\npod_pwr=%d\nbombs=%d\ninv=%d\nthere=%d\ndoing=%d\np2x=%d\np2y=%d\np1x=%d\np1y=%d\ncamx=%d\ncamy=%d\nthreats=%d\ngap=%.1f\nmove=%s\ndash=%d\nfire=%d\nbomb=%d\nitem=%s\naim=%s\nscore=%.0f\nterrain=%d\ntblocked=%d\ntgap=%.1f\nnear1=%s\nnear2=%s\n",
    S.frame, nowText, S.mode, S.enabled and 1 or 0, S.active and 1 or 0,
    S.area, S.rank, S.lives, S.power, S.wtype,
    S.pod_on, S.pod_type, S.pod_pwr, S.bombs, S.inv, S.there, S.doing,
    S.x, S.y, S.p1x, S.p1y, S.camx, S.camy, S.threats, S.gap, S.move,
    S.dash and 1 or 0, S.fire and 1 or 0, S.bomb and 1 or 0,
    S.item, S.aim, S.score, S.terrain, S.tblocked, S.tgap, S.near1, S.near2))
  f:close()
end

local function write_telemetry()
  if telemetryf == nil then return end
  telemetryf:write(string.format(
    "%d,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%.1f,%d,%d,%d,%d,%d,%s,%s,%.0f,%d,%d,%d,%d,%d,%d,%.1f,%s,%s\n",
    S.frame, S.mode, S.area, S.rank, S.lives, S.power, S.bombs, S.inv,
    S.there, S.doing, S.x, S.y, S.p1x, S.p1y, S.camx, S.camy, S.threats,
    S.gap, S.mx, S.my, S.dash and 1 or 0, S.fire and 1 or 0,
    S.bomb and 1 or 0, S.item, S.aim, S.score,
    S.wtype, S.pod_on, S.pod_type, S.pod_pwr,
    S.terrain, S.tblocked, S.tgap, S.near1, S.near2))
  telemetryf:flush()
end

local function step_bot()
  frame = frame + 1

  -- F2 toggles the bot while playing (host key, edge-triggered).
  if toggle_code ~= nil then
    local pressed = false
    pcall(function() pressed = input:code_pressed(toggle_code) end)
    if pressed and not prev_toggle then
      enabled = not enabled
      log(enabled and "F2: bot ON" or "F2: bot OFF")
    end
    prev_toggle = pressed
  end

  -- Game state.
  local show = r8(0x82A6)
  local playersIn = r8(0x82AE)
  local step = r16(0x8000)
  local part = r16(0x8004)
  local aStep = r16(0x8008)
  local mode = mode_name(show, step, part, aStep)
  local p1x, p1y = rs16(0x8308), rs16(0x830C)
  local p2x, p2y = rs16(0x8408), rs16(0x840C)
  local camX, camY = r16(0x82BA), r16(0x82BC)
  local p2there = r8(0x8400)
  local p2doing = r8(0x8404)
  local inv = r8(0x8423)
  local lives = r8(0x84A4)
  local power = r8(0x84B1)
  local wtype = r8(0x84B2)
  local podOn = r8(0x8470)
  local podType = r8(0x84B8)
  local podPower = r8(0x84B6)
  local bombs = r8(0x84B3)
  local area = r16(0x8500)
  local rank = r16(0x8502)

  -- Publish the raw state for the live monitor, then default the "active" fields.
  S.frame = frame
  S.mode = mode
  S.enabled = enabled
  S.active = false
  S.area, S.rank = area, rank
  S.lives, S.power, S.wtype = lives, power, wtype
  S.pod_on, S.pod_type, S.pod_pwr = podOn, podType, podPower
  S.bombs, S.inv = bombs, inv
  S.there, S.doing = p2there, p2doing
  S.x, S.y, S.p1x, S.p1y = p2x, p2y, p1x, p1y
  S.camx, S.camy = camX, camY
  S.threats, S.gap = 0, 0
  S.mx, S.my, S.move = 0, 0, "0,0"
  S.dash, S.fire, S.bomb = false, false, false
  S.item, S.aim, S.score = "-", "-", 0

  terrainActive = (gfx ~= nil) and TERRAIN_AREAS[area] == true
  if terrainActive and (terrainAreaLoaded ~= area or
                        frame - terrainRefreshedAt >= TERRAIN_REFRESH) then
    reload_terrain(area)
  end
  terrainLive = terrainActive and terrainHasSolid
  S.terrain = terrainActive and 1 or 0
  S.tblocked = (terrainLive and terrain_hits(p2x, p2y, TERRAIN_RADIUS)) and 1 or 0
  if terrainLive then
    local tc = terrain_clearance(p2x, p2y, 48)
    S.tgap = (tc == math.huge) and 999 or tc
  else
    S.tgap = 999
  end

  if prev_camY ~= nil then
    local dc = wrap16(camY - prev_camY)
    if dc >= -4 and dc <= 4 then
      scrollY = scrollY * 0.8 + dc * 0.2
    end
  end
  prev_camY = camY

  if mode ~= last_mode then
    log("mode=" .. mode .. " show=" .. show .. " playersIn=" .. playersIn ..
        " step=" .. step .. " part=" .. part .. " astep=" .. aStep)
    last_mode = mode
  end

  -- Life/death markers for post-run diagnosis.
  if mode == "playing" and last_lives_seen ~= nil and lives < last_lives_seen then
    log(string.format("LIVES %02X -> %02X at pos=(%d,%d) bombs=%d inv=%02X",
      last_lives_seen, lives, p2x, p2y, bombs, inv))
  end
  last_lives_seen = lives
  if mode == "playing" and last_bombs_seen ~= nil and bombs ~= last_bombs_seen then
    log(string.format("bombs changed %d -> %d at pos=(%d,%d)", last_bombs_seen, bombs, p2x, p2y))
  end
  last_bombs_seen = bombs
  if mode == "playing" and last_there_seen ~= nil then
    local wasDown = (last_there_seen == 0 or last_there_seen == 0xFF)
    local isDown = (p2there == 0 or p2there == 0xFF)
    if isDown and not wasDown then
      log(string.format("P2 DOWN at pos=(%d,%d) lives=%02X bombs=%d inv=%02X terrain=%d near=%s/%s",
        p2x, p2y, lives, bombs, inv, S.tblocked, S.near1, S.near2))
    elseif wasDown and not isDown and (p2there == 1 or p2there == 2) then
      log(string.format("P2 BACK at pos=(%d,%d) there=%02X doing=%02X lives=%02X inv=%02X",
        p2x, p2y, p2there, p2doing, lives, inv))
    end
  end
  last_there_seen = p2there

  if not enabled then
    release_control()
    return
  end

  -- Pod-select screen: P2 has to confirm its pods; tap Button 1.
  if mode == "pod_select" and (playersIn & 2) ~= 0 then
    release_control()
    set_field(P2.b1, fire_pulse())
    return
  end
  if mode == "pod_select" then
    -- Boot-time "choose pods" state before P2 has joined: stay quiet.
    release_control()
    return
  end

  -- Only act when both players' game is in the played part, P2 is in the air.
  local p2flying = (p2there == 1 or p2there == 2) and p2doing == 2
  if mode ~= "playing" or (playersIn & 2) == 0 or not p2flying then
    release_control()
    return
  end

  -- Scan object slots.  Records are at offsets 0x800E + 0x40*k (boss slots are
  -- 0x80 bytes, but every slot base is still on this grid).  Do not filter by
  -- kind/doing: attacks such as the spiral bullets (kind 0x10, frame 0x42Axx)
  -- and flame/special effects use values that the old whitelist discarded.
  local hazards = {}
  local objects = {}
  local now = frame

  for off = 0x800E, 0xFFC0, 0x40 do
    local there = r8(off)
    if there == 1 or there == 2 or there == 0xFF then
      local kind = r8(off + 2)
      local fv = r32(off + 0x14)
      if kind ~= 0xFF and fv >= 0x1000 and fv < 0x3FF000 then
        local x, y = rs16(off + 8), rs16(off + 0xC)
        -- Only nearby objects matter.  Measure from the camera with a 16-bit
        -- wrap so areas 14/23 keep working both before and after the wrap.
        local relx, rely = delta16(x, camX), delta16(y, camY)
        if relx > -1024 and relx < 1280 and rely > -1024 and rely < 1536 then
          local friendly = (off >= SHOT_POOL_FIRST and off <= SHOT_POOL_LAST) or POD_OFFSETS[off]
          -- Pickup bodies use frames in 0x61xxx (box 4, 32x32).  kind-0x10
          -- objects with frames 0x507xx are small non-colliding spark effects
          -- (they live in the draw-only list 1F4F), not pickups and not a
          -- player-hit list.  Do not generalize that to kind-0x10: the
          -- area-3 spiral shots (frames 0x42Axx) are real enemy bullets in
          -- list 1F46 and must stay in the hazard list.
          local pickupBody = (fv >= 0x61000 and fv < 0x62000)
          local nonHittingSpark = (kind == 0x10 and fv >= 0x50700 and fv < 0x50800)
          local item = pickupBody and there == 1
          if item then
            local cx, cy = x, y
            local pri = item_priority(kind, fv, wtype, podOn)
            local mainOffType = (kind == 1 and fv >= 0x6126C and fv < 0x612C0 and pri == 1)
            local podOffType = (kind == 4 and fv >= 0x61300 and fv < 0x61400
                                and podOn == 1)
            objects[#objects + 1] = { off = off, kind = kind, fv = fv, cx = cx, cy = cy,
                                      priority = pri, mainOffType = mainOffType,
                                      podOffType = podOffType,
                                      item = true, x = x, y = y }
          elseif not friendly and not pickupBody and not nonHittingSpark then
            local bi = rom8((fv & 0xFFFFFF) + 5)
            local b = boxes[bi]
            local cx, cy, geo
            if b ~= nil and b.eu > 0 and b.ea > 0 then
              cx = x + b.sa + b.ea * 0.5
              cy = y + b.su + b.eu * 0.5
              geo = b.geo
              if geo > 150 then geo = 150 end
            else
              cx, cy, geo = x, y, 7
            end
            local prev = track[off]
            local vx, vy = 0, 0
            if prev ~= nil and prev.kind == kind and (now - prev.seen) <= 2 then
              local dt = now - prev.seen
              local nvx = delta16(cx, prev.cx) / dt
              local nvy = delta16(cy, prev.cy) / dt
              if nvx > -16 and nvx < 16 and nvy > -16 and nvy < 16 then
                vx = prev.vx * 0.5 + nvx * 0.5
                vy = prev.vy * 0.5 + nvy * 0.5
              end
            end
            track[off] = { cx = cx, cy = cy, vx = vx, vy = vy, seen = now, kind = kind }
            local speed = math.sqrt(vx * vx + vy * vy)
            hazards[#hazards + 1] = {
              off = off, kind = kind, cx = cx, cy = cy, vx = vx, vy = vy,
              geo = geo, r = geo + SAFE_MARGIN + PLAYER_RADIUS,
              speed = speed,
            }
          end
        end
      end
    end
  end

  -- Forget stale tracks now and then.
  if now >= refresh_at then
    refresh_at = now + 180
    for off, t in pairs(track) do
      if now - t.seen > 60 then track[off] = nil end
    end
  end

  local item = choose_item(p2x, p2y, camX, camY, objects)
  local aim = choose_aim(p2x, p2y, camX, camY, hazards)

  -- Camera-relative positions and play-field limits for P2.  Everything inside
  -- the planner is relative to the camera, so a 16-bit world rollover is
  -- harmless.  Keep P2 inside the 224x384 view and roughly on its own side of
  -- P1 so the camera still frames both players.
  local p2rx, p2ry = delta16(p2x, camX), delta16(p2y, camY)
  local p1rx = delta16(p1x, camX)
  local itemDx, itemDy, aimDx = 0, 0, 0
  if item ~= nil then
    itemDx, itemDy = delta16(item.cx, p2x), delta16(item.cy, p2y)
  end
  if aim ~= nil then aimDx = delta16(aim.cx, p2x) end
  local minRx = math.max(24, p1rx - 40)
  local maxRx = math.min(232, p1rx + 180)
  if minRx > maxRx then
    minRx, maxRx = 24, 232
  end

  local H = HORIZON
  local nearH = math.min(NEAR_FRAMES, H)

  local function eval_move(dx, dy)
    local score = 0
    if dx ~= 0 or dy ~= 0 then score = score + 0.20 else score = score + 0.02 end
    if dx == prev_move_x and dy == prev_move_y then score = score - 0.03 end

    local endRx = p2rx + dx * VX * H
    local endRy = p2ry + (dy * VY + scrollY) * H

    -- Stay in the play field and near the bottom half.
    local ex = endRx - 16
    if ex < 8 then score = score + (8 - ex) * (8 - ex) * 40
    elseif ex > 216 then score = score + (ex - 216) * (ex - 216) * 40 end
    if endRx < minRx then score = score + (minRx - endRx) * (minRx - endRx) * 8 end
    if endRx > maxRx then score = score + (endRx - maxRx) * (endRx - maxRx) * 8 end
    local ey = endRy - scrollY * H
    if ey < 24 then score = score + (24 - ey) * (24 - ey) * 40 end
    if ey > 356 then score = score + (ey - 356) * (ey - 356) * 40 end
    score = score + HOME_WEIGHT * math.abs(ey - HOME_REL_Y)

    -- Solid terrain is a wall, not a bullet: a bomb cannot save a plane that
    -- is crushed by the bottom edge, so make any predicted overlap extremely
    -- expensive and let the ordinary steering choose a clear lane/turn.
    if terrainLive then
      for t = 1, H do
        local wx = p2x + dx * VX * t
        local wy = p2y + (dy * VY + scrollY) * t
        if terrain_hits(wx, wy, TERRAIN_RADIUS) then
          score = score + 900000
          break
        end
      end
    end

    -- Steer around items that would switch a type we already have: a main-shot
    -- icon of another type, or any cycling pod capsule once pods are equipped.
    -- Harmless score pickups and matching main-shot icons may still be crossed.
    do
      local pvx, pvy = dx * VX, dy * VY + scrollY
      local pv2 = pvx * pvx + pvy * pvy
      for i = 1, #objects do
        local o = objects[i]
        if o.item and o ~= item and (o.mainOffType or o.podOffType) then
          local rx, ry = delta16(o.cx, p2x), delta16(o.cy, p2y)
          local t = 1
          if pv2 > 1e-9 then
            t = (rx * pvx + ry * pvy) / pv2
            if t < 1 then t = 1 elseif t > H then t = H end
          end
          local qx, qy = rx - pvx * t, ry - pvy * t
          -- Pod capsules can drift toward the plane (and their icon cycles), so
          -- keep a much wider bubble around them once we already have pods.
          local rr = o.podOffType and 96 or 28
          if qx * qx + qy * qy < rr * rr then score = score + 300000 end
        end
      end
    end

    -- Constant-velocity threat prediction.  Relative motion is linear, so the
    -- minimum squared distance over [1,H] has a closed form.
    local hitNear = false
    for i = 1, #hazards do
      local h = hazards[i]
      local rx0 = delta16(h.cx, p2x)
      local ry0 = delta16(h.cy, p2y)
      local rvx = h.vx - dx * VX
      local rvy = h.vy - dy * VY - scrollY
      local A = rvx * rvx + rvy * rvy
      local C = rx0 * rx0 + ry0 * ry0
      local t
      if A > 1e-9 then
        t = -(rx0 * rvx + ry0 * rvy) / A
        if t < 1 then t = 1 elseif t > H then t = H end
      else
        t = 1
      end
      local mdx = rx0 + rvx * t
      local mdy = ry0 + rvy * t
      local minD2 = mdx * mdx + mdy * mdy
      local r = h.r
      local r2 = r * r
      if minD2 < r2 then
        local d = math.sqrt(minD2)
        local miss = r - d
        score = score + miss * miss * 300 + miss * 30
        local hitR = h.geo + PLAYER_RADIUS
        if minD2 < hitR * hitR then
          score = score + 400000
        end
      elseif minD2 < (r + 14) * (r + 14) then
        local d = math.sqrt(minD2)
        local miss = r + 14 - d
        -- Only a very light cushion outside the safe radius; otherwise harmless
        -- distant objects would always outvote going for a pickup.
        score = score + miss * miss * 0.05
      end

      -- Is an actual collision still ahead within the emergency window?
      -- (Compute the minimum over [1, nearH], not over the whole horizon.)
      local tn
      if A > 1e-9 then
        tn = -(rx0 * rvx + ry0 * rvy) / A
        if tn < 1 then tn = 1 elseif tn > nearH then tn = nearH end
      else
        tn = 1
      end
      local ndx = rx0 + rvx * tn
      local ndy = ry0 + rvy * tn
      local hitR = h.geo + PLAYER_RADIUS
      if ndx * ndx + ndy * ndy < hitR * hitR then
        hitNear = true
      end
    end

    -- Pickups have priority over merely aligning with a target.
    if item ~= nil then
      local pdx, pdy = dx * VX * H, (dy * VY + scrollY) * H
      score = score + ITEM_WEIGHT * (math.abs(pdx - itemDx) + math.abs(pdy - itemDy))
    elseif aim ~= nil then
      score = score + AIM_WEIGHT * math.abs(dx * VX * H - aimDx)
    end

    return score, endRx, endRy, hitNear
  end

  -- Try the 9 possible direction choices for the next frame.
  local bestScore, bestDx, bestDy = 1e30, 0, 0
  local bestHitNear = false
  local order = {
    { 0, 0 },
    { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 },
    { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 },
  }
  for i = 1, #order do
    local dx, dy = order[i][1], order[i][2]
    -- Softly disallow contradictory directions; the 9 candidates are all legal.
    local sc, _, _, hitNear = eval_move(dx, dy)
    if sc < bestScore then
      bestScore, bestDx, bestDy = sc, dx, dy
      bestHitNear = hitNear
    end
  end

  -- Pickup dash: going for an item can be worth accepting less than the normal
  -- safety margin, but never an actual collision.  If the straight path to the
  -- pickup body stays clear of every real hit box (with a small 3 px cushion) for the
  -- full horizon, take that path.  This is what makes pickups actually happen;
  -- otherwise the 13+ px normal safety padding easily outvotes a short trip.
  local dashUsed = false
  if item ~= nil then
    local idx, idy = 0, 0
    if itemDx > 4 then idx = 1 elseif itemDx < -4 then idx = -1 end
    if itemDy > 4 then idy = 1 elseif itemDy < -4 then idy = -1 end
    if idx ~= 0 or idy ~= 0 then
      local ok = true
      local dashCushion = PLAYER_RADIUS + 3
      for t = 1, H do
        local rx = p2rx + idx * VX * t - 16
        local ry = p2ry + (idy * VY + scrollY) * t
        if rx < 6 or rx > 218 or ry < 18 or ry > 366 then ok = false; break end
        if terrainLive and terrain_hits(p2x + idx * VX * t,
                                        p2y + (idy * VY + scrollY) * t,
                                        TERRAIN_RADIUS) then
          ok = false; break
        end
        for i = 1, #objects do
          local o = objects[i]
          if o.item and o ~= item and (o.mainOffType or o.podOffType) then
            local rx = delta16(o.cx, p2x) - idx * VX * t
            local ry = delta16(o.cy, p2y) - (idy * VY + scrollY) * t
            local rr = o.podOffType and 96 or 28
            if rx * rx + ry * ry < rr * rr then ok = false; break end
          end
        end
        if not ok then break end
        for i = 1, #hazards do
          local h = hazards[i]
          local hx = delta16(h.cx, p2x) + (h.vx - idx * VX) * t
          local hy = delta16(h.cy, p2y) + (h.vy - idy * VY - scrollY) * t
          local rr = h.geo + dashCushion
          if hx * hx + hy * hy < rr * rr then ok = false; break end
        end
        if not ok then break end
      end
      if ok then
        bestDx, bestDy = idx, idy
        bestHitNear = false
        dashUsed = true
      end
    end
  end

  -- Emergency bomb: if even the chosen best path actually collides within the
  -- next NEAR_FRAMES frames, burn a bomb (only while not already invulnerable,
  -- with stock available, and not during the cooldown).
  if bestHitNear and inv == 0 and bombs > 0 and now >= next_bomb_frame then
    bomb_hold_until = now + BOMB_HOLD_FRAMES - 1
    next_bomb_frame = now + BOMB_COOLDOWN
    bombs_used = bombs_used + 1
    log(string.format("BOMB #%d: bestMove=(%d,%d) score=%.0f inv=%d bombs=%d",
      bombs_used, bestDx, bestDy, bestScore, inv, bombs))
  end

  -- Drive P2.
  set_field(P2.right, bestDx > 0)
  set_field(P2.left, bestDx < 0)
  set_field(P2.up, bestDy > 0)
  set_field(P2.down, bestDy < 0)
  set_field(P2.b1, fire_pulse())
  set_field(P2.b2, now <= bomb_hold_until)

  -- Publish the active decision for the monitor and the CSV telemetry.
  S.active = true
  S.threats = #hazards
  S.mx, S.my = bestDx, bestDy
  S.move = tostring(bestDx) .. "," .. tostring(bestDy)
  S.dash = dashUsed
  S.fire = fire_pulse()
  S.bomb = (now <= bomb_hold_until)
  S.score = bestScore
  S.item = item and string.format("%06X:%d:%d:k%02X:f%05X:p%d", 0xFF0000 + item.off,
    math.floor(item.cx + 0.5), math.floor(item.cy + 0.5), item.kind, item.fv, item.priority or 1) or "-"
  S.aim = aim and string.format("%06X:%d:%d:k%02X", 0xFF0000 + aim.off, math.floor(aim.cx + 0.5), math.floor(aim.cy + 0.5), aim.kind) or "-"
  local gapNow, secondGap = 1e9, 1e9
  local near1, near2 = "-", "-"
  for i = 1, #hazards do
    local h = hazards[i]
    local gx = delta16(h.cx, p2x)
    local gy = delta16(h.cy, p2y)
    local g = math.sqrt(gx * gx + gy * gy) - (h.geo + PLAYER_RADIUS)
    local desc = string.format("FF%04X:k%02X:g%.1f", h.off, h.kind, g)
    if g < gapNow then
      secondGap, near2 = gapNow, near1
      gapNow, near1 = g, desc
    elseif g < secondGap then
      secondGap, near2 = g, desc
    end
  end
  if gapNow == 1e9 then gapNow = 999 end
  S.gap = gapNow
  S.near1, S.near2 = near1, near2

  prev_move_x, prev_move_y = bestDx, bestDy

  if now - last_log_frame >= 60 then
    last_log_frame = now
    local itemText = "-"
    if item ~= nil then
      itemText = string.format("%06X(%d,%d)", 0xFF0000 + item.off, item.cx, item.cy)
    end
    local aimText = "-"
    if aim ~= nil then aimText = string.format("%06X(k=%02X,%d,%d)", 0xFF0000 + aim.off, aim.kind, aim.cx, aim.cy) end
    local sxs, sys = screen_position(p2x, p2y, camX, camY)
    log(string.format("state lives=%02X power=%d wtype=%d pod_on=%d pod_type=%d pod_pwr=%d bombs=%d inv=%02X pos=(%d,%d) scr=(%d,%d) move=(%d,%d) dash=%s threats=%d item=%s aim=%s terrain=%d/%d near=%s score=%.0f",
      lives, power, wtype, podOn, podType, podPower, bombs, inv, p2x, p2y, sxs, 383 - sys, bestDx, bestDy,
      tostring(dashUsed), #hazards, itemText, aimText, S.tblocked, S.terrain, near1, bestScore))
  end

  -- Log non-respawn power and weapon-type changes.
  if power ~= last_power then
    if last_power >= 0 then
      log(string.format("power changed %d -> %d (wtype=%d lives=%02X bombs=%d)",
        last_power, power, wtype, lives, bombs))
    end
    last_power = power
  end
  if wtype ~= last_wtype then
    if last_wtype >= 0 then
      log(string.format("weapon type changed %d -> %d (power=%d)", last_wtype, wtype, power))
    end
    last_wtype = wtype
  end
  if podOn ~= last_pod_on then
    if last_pod_on >= 0 then
      log(string.format("pods %s (pod_type=%d pod_power=%d)", podOn ~= 0 and "ON" or "OFF", podType, podPower))
    end
    last_pod_on = podOn
  end
  if podType ~= last_pod_type then
    if last_pod_type >= 0 then
      log(string.format("pod type changed %d -> %d (power=%d)", last_pod_type, podType, podPower))
    end
    last_pod_type = podType
  end
end

for _, k in ipairs({ "right", "left", "down", "up", "b1", "b2" }) do
  if P2[k] == nil then
    log("INIT FAILED: expected :IN1 fields not found; bot disabled")
    S.mode, S.enabled = "init_failed", false
    pcall(write_status)
    release_control()
    return
  end
end

log(string.format("init ok: bot enabled; F2=%s; boxes=%d; fire %d/%d; horizon=%d; margin=%d; terrain map=%s",
  TOGGLE_TOKEN, BOX_COUNT, FIRE_ON_FRAMES, FIRE_OFF_FRAMES, HORIZON, SAFE_MARGIN,
  tostring(gfx ~= nil)))

local function on_frame_done()
  local ok, err = pcall(step_bot)
  if not ok then
    log("BOT ERROR: " .. tostring(err))
  end
  if frame % 15 == 0 then pcall(write_status) end
  if S.active and frame % 3 == 0 then pcall(write_telemetry) end
end

pcall(write_status)
emu.register_frame_done(on_frame_done)
