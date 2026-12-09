# 实验：QEMU + GDB 单步观察 guest 从复位到分页开启

目标：亲眼看到一台 x86 机器从 **16 位实模式 → 32 位保护模式 → 64 位长模式 + 分页**
的完整过程，重点观察 **CR0 / CR3 / CR4 / EFER 和页表内容** 的变化。

## 0. 依赖（Debian/Ubuntu）

```bash
sudo apt install qemu-system-x86 gdb nasm gcc-multilib
```

## 1. 构建

```bash
make          # 生成 kernel.elf
```

## 2. 启动 QEMU（终端 1）

```bash
make run
# CPU 停在复位向量，等待 GDB 连接
```

## 3. 挂 GDB（终端 2）

```bash
gdb kernel.elf
```

### 阶段 A：复位向量 —— 机器刚上电是什么状态？

```gdb
(gdb) target remote localhost:1234
(gdb) x/i 0xfffffff0            # 复位向量：通常是一条跳转，指向 SeaBIOS
(gdb) info registers            # cs=0xf000 eip=0xfff0 —— 16 位实模式！
```

思考：此时分页存在吗？保护模式存在吗？（都不存在，物理地址就是总线上的地址）

### 阶段 B：在内核入口打断点

```gdb
(gdb) hbreak *0x100000          # 硬件断点：内核被加载到 1MB 处
(gdb) c
(gdb) info registers            # eip=0x100000，注意 cs/pe 位
(gdb) p/x $cr0                  # PE=1（保护模式），PG=0（分页关）
(gdb) x/4i $eip
```

> 为什么用 `hbreak` 不用 `break`？软件断点要往内存写 0xCC，
> 而复位向量那段是 ROM，写不进去。硬件断点用 DR 寄存器，无此限制。

### 阶段 C：单步跟踪页表建立（C 代码）

```gdb
(gdb) b kernel_main
(gdb) c
(gdb) x/4gx &pml4               # 此时应全 0
(gdb) next                      # 越过建表循环
(gdb) x/2gx &pml4               # 第 0 项 = pdpt 地址 | 0x03
(gdb) x/2gx &pd                 # 0x...083, 0x...20000083 —— 2MB 大页
```

思考：0x83 = 二进制 1000 0011，每个 bit 是什么含义？（P / RW / PS）

### 阶段 D：翻页的瞬间（核心！）

```gdb
(gdb) stepi                     # si 进入 enter_long_mode
(gdb) p/x $cr4                  # 0x...20 —— PAE 已开
(gdb) p/x $cr3                  # PML4 的物理地址
(gdb) x/4gx $cr3                # 从物理内存直接读页表内容！
```

一路 `stepi` 到 `mov cr0, eax`（打开 PG 的那条）之前：

```gdb
(gdb) p/x $cr0                  # 执行前：PG=0
(gdb) stepi                     # 执行后 —— 分页已生效
(gdb) p/x $cr0                  # PG=1
```

**关键问题**：`mov cr0, eax` 之后的那条指令，取指地址是怎么被翻译的？
（提示：PML4[0]→PDPT[0]→PD[0]→2MB 大页恒等映射，RIP 数值不变——这正是我们
故意恒等映射的原因。如果这里映射错了，下一条指令立刻 page fault，机器重启。）

### 阶段 E：进入 64 位

```gdb
(gdb) stepi                     # 远跳 0x18:long_mode_entry
(gdb) info registers            # cs=0x18, rip 进入 64 位代码
(gdb) c                         # 继续运行
```

串口输出（预期）：

```
[1] 32-bit protected mode, paging = OFF
[2] page tables built, about to load CR3
80010011        <- CR0（数值以实际为准）
0010a000        <- CR3 = PML4 物理地址
00000020        <- CR4 = PAE
 [64-bit] long mode + paging ON
```

（CR0 的具体值会因 QEMU 版本略有差异，重点看 bit0=PE、bit31=PG、CR4 bit5=PAE）

## 常见问题

- **gdb 显示乱码/16位解码错误**：`set architecture i8086`
- **想重新来**：`make clean && make`，QEMU 里 `system_reset`（或在 monitor 外重启 QEMU）
- **想观察缺页**：故意把 `pml4[0]` 改成 0，重跑，看 QEMU 报 guest page fault
- **串口没输出**：确认 `-serial stdio`，且终端 1 没有被 monitor 抢占

## 后续练习（由易到难）

1. 把恒等映射改成"高半区映射"（内核链接到 0xFFFFFF8000000000），体会为什么需要临时恒等映射
2. 用 `info registers efer` 观察 EFER.LME/LMA 的置位时机
3. 对比：在 stage D 用 `x/512gx &pd` 看完整页表 vs `x/512gx $物理地址`，理解恒等映射
4. 进阶：给 guest 触发一次缺页（访问未映射地址），GDB 里看 CR2 的变化
