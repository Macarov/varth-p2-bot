-- research_shots.lua : temporary investigation only.  Jump to an area, keep
-- both players invincible, and save native 224x384 screen snapshots.
-- Output/input directory: VARTH_DEV_DIR, else %USERPROFILE%/varth-dev/
local BASE = nil
pcall(function()
  local override = os.getenv("VARTH_DEV_DIR")
  if override and override ~= "" then
    override = override:gsub("\\", "/")
    if override:sub(-1) ~= "/" then override = override .. "/" end
    BASE = override
  else
    local home = os.getenv("USERPROFILE") or os.getenv("HOME") or "."
    BASE = home:gsub("\\", "/") .. "/varth-dev/"
  end
end)
if not BASE then BASE = "./varth-dev/" end
local tf = assert(io.open(BASE .. "area_target.txt", "r"))
local target = tonumber(tf:read("*l"))
tf:close()
local OUT = BASE .. string.format("shots_%d/", target)
local machine = manager.machine
local in0 = machine.ioport.ports[":IN0"]
local in1 = machine.ioport.ports[":IN1"]
local coin1, start2 = in0:field(1), in0:field(32)
local p1b1, p2b1 = in1:field(16), in1:field(4096)
local main = machine.memory.shares[":mainram"] or machine.memory.shares["mainram"]
local screen = machine.screens[":screen"]
local logf = assert(io.open(OUT .. "log.txt", "w"))
local function r8(a) return main:read_u8(a) end
local function r16(a) return r8(a) * 256 + r8(a + 1) end
local function set(f, on) if on then f:set_value(1) else f:clear_value() end end
local function dump_ram(frame)
  local f = assert(io.open(OUT .. string.format("ram_%05d.bin", frame), "wb"))
  local t = {}
  for a = 0, 0xFFFF do
    t[#t + 1] = main:read_u8(a)
    if #t == 512 then f:write(string.char(table.unpack(t))); t = {} end
  end
  if #t > 0 then f:write(string.char(table.unpack(t))) end
  f:close()
end
local frame = 0
local lastArea = -1
emu.register_frame_done(function()
  frame = frame + 1
  if frame == 600 then coin1:set_value(1) end
  if frame == 604 then coin1:clear_value() end
  if frame == 630 then coin1:set_value(1) end
  if frame == 634 then coin1:clear_value() end
  if frame == 700 then start2:set_value(1) end
  if frame == 706 then start2:clear_value() end
  if frame >= 760 and frame < 930 then
    set(p1b1, true); set(p2b1, true)
  elseif frame >= 930 then
    set(p1b1, frame % 2 == 0); set(p2b1, frame % 2 == 0)
  end
  local part, astep, area = r16(0x8004), r16(0x8008), r16(0x8500)
  if frame >= 900 and frame <= 1100 and part <= 2 and astep <= 2 then
    main:write_u16(0x8500, target)
  end
  if frame >= 1000 and r8(0x82A6) == 0 and r8(0x82AE) ~= 0 and part == 2 and astep == 2 then
    main:write_u8(0x8323, 0xF0)
    main:write_u8(0x8423, 0xF0)
  end
  if frame >= 1200 and frame <= 4500 and frame % 120 == 0 then
    local ok, err = pcall(dump_ram, frame)
    if not ok then logf:write("ram error " .. tostring(err) .. "\n") end
    ok, err = pcall(function() screen:snapshot(OUT .. string.format("shot_%05d.png", frame)) end)
    if not ok then logf:write("snap error " .. tostring(err) .. "\n") end
    logf:flush()
  end
  if frame % 60 == 0 or area ~= lastArea then
    logf:write(string.format("f=%d part=%d as=%d area=%d cam=%d,%d P1=(%d,%d) P2=(%d,%d)\n",
      frame, part, astep, area, r16(0x82BA), r16(0x82BC),
      r16(0x8308), r16(0x830C), r16(0x8408), r16(0x840C)))
    logf:flush()
    lastArea = area
  end
end)
