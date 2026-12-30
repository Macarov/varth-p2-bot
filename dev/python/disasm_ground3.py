import os, capstone
BASE = os.environ.get("VARTH_DEV_DIR") or os.path.join(os.path.expanduser("~"), "varth-dev")
rom=open(os.path.join(BASE, "varth_maincpu_rom.bin"),"rb").read()
md=capstone.Cs(capstone.CS_ARCH_M68K,capstone.CS_MODE_M68K_020)
for start,end in [(0x454c,0x4630),(0x4a24,0x4b20),(0x47fa,0x4840),(0x4944,0x49c0)]:
 print('='*15,hex(start),rom[start:end].hex(' '))
 for i in md.disasm(rom[start:end],start):
  print(f"{i.address:06X}: {i.mnemonic:8s} {i.op_str}")
