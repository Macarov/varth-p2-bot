import os, capstone
BASE = os.environ.get("VARTH_DEV_DIR") or os.path.join(os.path.expanduser("~"), "varth-dev")
rom=open(os.path.join(BASE, "varth_maincpu_rom.bin"),"rb").read(); md=capstone.Cs(capstone.CS_ARCH_M68K,capstone.CS_MODE_M68K_020)
for start,end in [(0x081B96,0x081E18),(0x081E18,0x0822E0),(0x0828EA,0x082D20)]:
 print("="*20,hex(start))
 for i in md.disasm(rom[start:end],start):
  print(f"{i.address:06X}: {i.mnemonic:8s} {i.op_str}")
