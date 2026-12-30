-- research_itemtype1.lua : one-shot pickup test in a fresh run.
-- Reads "<frame> <kind-hex>" from itemtest_target.txt.  At that frame it moves
-- just one matching pickup body onto P2 and logs both players' stat changes.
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
local tf = assert(io.open(BASE .. "itemtest_target.txt", "r"))
local atFrame, kindWanted, fvLo, fvHi, targetArea = tf:read("*l"):match("(%d+)%s+(%x+)%s+(%x+)%s+(%x+)%s*(%x*)")
tf:close()
atFrame, kindWanted = tonumber(atFrame), tonumber(kindWanted, 16)
fvLo, fvHi = tonumber(fvLo, 16), tonumber(fvHi, 16)
targetArea = tonumber(targetArea ~= "" and targetArea or "3", 16)
local OUT = BASE .. string.format("itemtest_a%d_%02X_%05X_%05d/", targetArea, kindWanted, fvLo, atFrame)
local machine = manager.machine
local in0 = machine.ioport.ports[":IN0"]
local in1 = machine.ioport.ports[":IN1"]
local coin1, start2 = in0:field(1), in0:field(32)
local p1b1, p2b1 = in1:field(16), in1:field(4096)
local main = machine.memory.shares[":mainram"] or machine.memory.shares["mainram"]
local logf = assert(io.open(OUT .. "log.txt", "w"))
local function log(s) logf:write(s, "\n"); logf:flush() end
local function r8(a) return main:read_u8(a) end
local function r16(a) return r8(a) * 256 + r8(a + 1) end
local function s16(a) local v = r16(a); if v >= 0x8000 then v = v - 0x10000 end; return v end
local function set(f, on) if on then f:set_value(1) else f:clear_value() end end
local function fptr(off)
  return r8(off + 0x14) * 0x1000000 + r8(off + 0x15) * 0x10000 + r8(off + 0x16) * 0x100 + r8(off + 0x17)
end
local function stats(tag)
  log(string.format("%s P1: l%02X pwr%d type%d pod%d bombs%d score%08X | P2: l%02X pwr%d type%d pod%d bombs%d score%08X",
    tag, r8(0x83A4), r8(0x83B1), r8(0x83B2), r8(0x83B0), r8(0x83B3),
    r8(0x8390) * 0x1000000 + r8(0x8391) * 0x10000 + r8(0x8392) * 0x100 + r8(0x8393),
    r8(0x84A4), r8(0x84B1), r8(0x84B2), r8(0x84B0), r8(0x84B3),
    r8(0x8490) * 0x1000000 + r8(0x8491) * 0x10000 + r8(0x8492) * 0x100 + r8(0x8493)))
  local p1, p2 = {}, {}
  for i = 0x90, 0xBF do p1[#p1 + 1] = string.format("%02X", r8(0x8300 + i)); p2[#p2 + 1] = string.format("%02X", r8(0x8400 + i)) end
  log("  P1 +90..BF: " .. table.concat(p1, " "))
  log("  P2 +90..BF: " .. table.concat(p2, " "))
  log(string.format("  PODSTATE P2: present@70=%02X power@B6=%02X type@B8=%02X (pod objects there: %02X %02X %02X %02X)",
    r8(0x8470), r8(0x84B6), r8(0x84B8), r8(0xAD8E), r8(0xAE0E), r8(0xAE8E), r8(0xAF0E)))
end
local frame = 0
local itemOff, untilFrame = nil, -1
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
  local part, astep = r16(0x8004), r16(0x8008)
  if frame >= 900 and frame <= 1100 and part <= 2 and astep <= 2 then
    main:write_u16(0x8500, targetArea)
  end
  if frame >= 1000 and r8(0x82A6) == 0 and r8(0x82AE) ~= 0 and part == 2 and astep == 2 then
    main:write_u8(0x8323, 0xF0); main:write_u8(0x8423, 0xF0)
  end
  if frame == atFrame then
    for off = 0x800E, 0xFFC0, 0x40 do
      if r8(off) == 1 and r8(off + 2) == kindWanted then
        local fv = fptr(off)
        if fv >= fvLo and fv < fvHi then itemOff = off; break end
      end
    end
    if itemOff then
      log(string.format("SELECT f=%d item=%06X kind=%02X fv=%06X P2=(%d,%d) +1F=%02X +4F=%02X",
        frame, 0xFF0000 + itemOff, r8(itemOff + 2), fptr(itemOff), s16(0x8408), s16(0x840C),
        r8(itemOff + 0x1F), r8(itemOff + 0x4F)))
      log("item bytes: " .. string.sub((function()
        local t = {}
        for i = 0, 0x3F do t[#t + 1] = string.format("%02X", r8(itemOff + i)) end
        return table.concat(t, " ")
      end)(), 1, 400))
      stats("BEFORE")
      untilFrame = frame + 12
    else
      log("NO ITEM")
    end
  end
  if itemOff and frame > atFrame and frame <= untilFrame then
    if r8(itemOff) ~= 1 then
      log(string.format("GONE f=%d P2=(%d,%d)", frame, s16(0x8408), s16(0x840C)))
      stats("AFTER")
      itemOff = nil
    else
      main:write_u16(itemOff + 8, r16(0x8408))
      main:write_u16(itemOff + 12, r16(0x840C))
    end
  end
end)
