-- test_bot_jump.lua : load the real bot, act as human P1, optionally jump to an
-- area for a live terrain/threat test.  Debug harness only; never shipped.
dofile("scripts/varth_p2_bot.lua")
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
local machine = manager.machine
local in0 = machine.ioport.ports[":IN0"]
local in1 = machine.ioport.ports[":IN1"]
local coin1, start2 = in0:field(1), in0:field(32)
local p1b1 = in1:field(16)
local main = machine.memory.shares["mainram"] or machine.memory.shares[":mainram"]
local logf = assert(io.open(BASE .. "varth_bottest.log", "w"))
local function r8(a) return main:read_u8(a) end
local function r16(a) return r8(a) * 256 + r8(a + 1) end
local frame = 0
emu.register_frame_done(function()
  frame = frame + 1
  if frame == 600 then coin1:set_value(1) end
  if frame == 604 then coin1:clear_value() end
  if frame == 630 then coin1:set_value(1) end
  if frame == 634 then coin1:clear_value() end
  if frame == 700 then start2:set_value(1) end
  if frame == 706 then start2:clear_value() end
  if frame >= 760 and frame < 930 then
    p1b1:set_value(1)
  elseif frame >= 930 then
    if frame % 2 == 0 then p1b1:set_value(1) else p1b1:clear_value() end
  end
  local part, astep = r16(0x8004), r16(0x8008)
  if frame >= 900 and frame <= 1100 and part <= 2 and astep <= 2 then
    main:write_u16(0x8500, target)
  end
  if frame % 300 == 0 then
    logf:write(string.format("f=%d show=%02X pin=%02X step=%d part=%d as=%d area=%d cam=%d,%d P1=(%d,%d,l%02X,p%d,b%d) P2=(%d,%d,l%02X,p%d,w%d,b%d,inv%02X) t2=%02X d2=%02X\n",
      frame, r8(0x82A6), r8(0x82AE), r16(0x8000), r16(0x8004), r16(0x8008), r16(0x8500),
      r16(0x82BA), r16(0x82BC), r16(0x8308), r16(0x830C), r8(0x83A4), r16(0x83B0), r8(0x83B3),
      r16(0x8408), r16(0x840C), r8(0x84A4), r8(0x84B1), r8(0x84B2), r8(0x84B3), r8(0x8423), r8(0x8400), r8(0x8404)))
    logf:flush()
  end
end)
