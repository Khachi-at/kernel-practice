# Lab: watch a guest go from reset to paging enabled with QEMU + GDB

Goal: see for yourself the complete journey of an x86 machine from **16-bit real mode → 32-bit protected mode → 64-bit long mode + paging**,
focusing on the changes in **CR0 / CR3 / CR4 / EFER and the page-table contents**.

## 0. Dependencies (Debian/Ubuntu)

```bash
sudo apt install qemu-system-x86 gdb nasm gcc-multilib
```

## 1. Build

```bash
make          # produces kernel.elf
```

## 2. Start QEMU (terminal 1)

```bash
make run
# The CPU stops at the reset vector, waiting for GDB to connect
```

## 3. Attach GDB (terminal 2)

```bash
gdb kernel.elf
```

### Stage A: reset vector — what does the machine look like right after power-on?

```gdb
(gdb) target remote localhost:1234
(gdb) x/i 0xfffffff0            # reset vector: usually a jump into SeaBIOS
(gdb) info registers            # cs=0xf000 eip=0xfff0 -- 16-bit real mode!
```

Think: does paging exist now? Does protected mode exist? (Neither; the physical address is just the address on the bus.)

### Stage B: break at the kernel entry

```gdb
(gdb) hbreak *0x100000          # hardware breakpoint: the kernel is loaded at 1MB
(gdb) c
(gdb) info registers            # eip=0x100000, note the cs/pe bits
(gdb) p/x $cr0                  # PE=1 (protected mode), PG=0 (paging off)
(gdb) x/4i $eip
```

> Why `hbreak` instead of `break`? A software breakpoint has to write 0xCC into memory,
> but the reset vector lives in ROM, which cannot be written. Hardware breakpoints use the DR registers, so they have no such limitation.

### Stage C: single-step through page-table construction (C code)

```gdb
(gdb) b kernel_main
(gdb) c
(gdb) x/4gx &pml4               # should be all zeros here
(gdb) next                      # step over the table-building loop
(gdb) x/2gx &pml4               # entry 0 = pdpt address | 0x03
(gdb) x/2gx &pd                 # 0x...083, 0x...20000083 -- 2MB huge pages
```

Think: 0x83 = binary 1000 0011 — what does each bit mean? (P / RW / PS)

### Stage D: the moment paging turns on (the core!)

```gdb
(gdb) stepi                     # si into enter_long_mode
(gdb) p/x $cr4                  # 0x...20 -- PAE is on
(gdb) p/x $cr3                  # physical address of PML4
(gdb) x/4gx $cr3                # read page-table contents straight from physical memory!
```

Keep `stepi`-ing until just before `mov cr0, eax` (the instruction that turns on PG):

```gdb
(gdb) p/x $cr0                  # before: PG=0
(gdb) stepi                     # after: paging is now in effect
(gdb) p/x $cr0                  # PG=1
```

**Key question**: how is the fetch address of the instruction *after* `mov cr0, eax` translated?
(Hint: PML4[0]→PDPT[0]→PD[0]→2MB huge-page identity mapping, so RIP is unchanged — this is exactly
why we deliberately use identity mapping. If the mapping were wrong here, the next instruction would immediately page fault and the machine would reboot.)

### Stage E: enter 64-bit mode

```gdb
(gdb) stepi                     # far jump 0x18:long_mode_entry
(gdb) info registers            # cs=0x18, rip now in 64-bit code
(gdb) c                         # continue
```

Serial output (expected):

```
[1] 32-bit protected mode, paging = OFF
[2] page tables built, about to load CR3
80010011        <- CR0 (take the actual value as authoritative)
0010a000        <- CR3 = PML4 physical address
00000020        <- CR4 = PAE
 [64-bit] long mode + paging ON
```

(CR0's exact value varies slightly between QEMU versions; the bits that matter are bit0=PE, bit31=PG, and CR4 bit5=PAE.)

## FAQ

- **GDB shows garbage / decodes 16-bit instructions wrongly**: `set architecture i8086`
- **Start over**: `make clean && make`, then `system_reset` in QEMU (or restart QEMU outside the monitor)
- **Want to observe a page fault**: deliberately set `pml4[0]` to 0, rerun, and watch QEMU report a guest page fault
- **No serial output**: make sure you passed `-serial stdio` and that terminal 1 is not taken over by the monitor

## Follow-up exercises (easy to hard)

1. Change identity mapping into a "higher-half" mapping (link the kernel at 0xFFFFFF8000000000) and appreciate why a temporary identity mapping is needed
2. Use `info registers efer` to observe when EFER.LME/LMA get set
3. Compare: at stage D, use `x/512gx &pd` to see the full page table vs. `x/512gx $physical_address` to understand identity mapping
4. Advanced: trigger a page fault in the guest (access an unmapped address) and watch CR2 change in GDB
