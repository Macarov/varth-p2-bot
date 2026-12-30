-- research_terrain.lua : temporary investigation script (never shipped).
-- Jump to one area, keep both players invulnerable, dump main RAM and the
-- terrain collision map from :gfxram[0x18000..0x1C000) every 15 frames.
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
local OUT = BASE .. string.format("terrain_survey_%d/", target)
local machine = manager.machine
local in0 = machine.ioport.ports[":IN0"]
local in1 = machine.ioport.ports[":IN1"]
local coin1, start2 = in0:field(1), in0:field(32)
local p1b1, p2b1 = in1:field(16), in1:field(4096)
local main = machine.memory.shares["mainram"] or machine.memory.shares[":mainram"]
local gfx = machine.memory.shares["gfxram"] or machine.memory.shares[":gfxram"]
local logf = assert(io.open(OUT .. "log.txt", "w"))
local function r8(a) return main:read_u8(a) end
local function r16(a) return r8(a) * 256 + r8(a + 1) end
local function set(f, on) if on then f:set_value(1) else f:clear_value() end end
local function dump_ram(name, mem, first, last, frame)
  local f = assert(io.open(OUT .. string.format("%s_%05d.bin", name, frame), "wb"))
  local t = {}
  for a = first, last do
    t[#t + 1] = mem:read_u8(a)
    if #t == 512 then f:write(string.char(table.unpack(t))); t = {} end
  end
  if #t > 0 then f:write(string.char(table.unpack(t))) end
  f:close()
end
local frame = 0
local lastArea = -1
local areaWrites = 0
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
    areaWrites = areaWrites + 1
  end
  if frame >= 1000 and r8(0x82A6) == 0 and r8(0x82AE) ~= 0 and part == 2 and astep == 2 then
    main:write_u8(0x8323, 0xF0)
    main:write_u8(0x8423, 0xF0)
  end
  if frame >= 950 and frame <= 7000 and frame % 15 == 0 then
    if area == target then
      pcall(dump_ram, "ram", main, 0, 0xFFFF, frame)
      pcall(dump_ram, "gfx", gfx, 0x18000, 0x1BFFF, frame)
    end
  end
  if frame % 60 == 0 or area ~= lastArea then
    logf:write(string.format("f=%d part=%d as=%d area=%d cam=%d,%d P1=(%d,%d) P2=(%d,%d) lives=%02X/%02X inv=%02X/%02X writes=%d\n",
      frame, part, astep, area, r16(0x82BA), r16(0x82BC),
      r16(0x8308), r16(0x830C), r16(0x8408), r16(0x840C),
      r8(0x83A4), r8(0x84A4), r8(0x8323), r8(0x8423), areaWrites))
    logf:flush()
    lastArea = area
  end
  if frame == 7050 then logf:write("DONE\n"); logf:flush() end
end)
