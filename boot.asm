; =====================================================================
; boot.asm — Multiboot entry + GDT + enable paging and enter long mode (NASM, 32-bit)
; =====================================================================
BITS 32

; ---- Multiboot v1 header (must be within the first 8KB of the image file) ----
MBALIGN  equ 1 << 0        ; align modules on page boundaries
MEMINFO  equ 1 << 1        ; request memory info
MAGIC    equ 0x1BADB002
FLAGS    equ MBALIGN | MEMINFO
CHECKSUM equ -(MAGIC + FLAGS)

section .multiboot
align 4
    dd MAGIC
    dd FLAGS
    dd CHECKSUM

; ---- GDT: null / 32-bit code / data / 64-bit code ----
section .data
align 8
gdt:
    dq 0x0000000000000000   ; 0x00 null
    dq 0x00CF9A000000FFFF   ; 0x08 32-bit code segment  D=1 L=0
    dq 0x00CF92000000FFFF   ; 0x10 data segment
    dq 0x00AF9A000000FFFF   ; 0x18 64-bit code segment  L=1 D=0
gdt_end:
gdt_desc:
    dw gdt_end - gdt - 1
    dd gdt

section .rodata
hexchars: db "0123456789abcdef"
msg:      db " [64-bit] long mode + paging ON", 13, 10, 0
crnl:     db 13, 10, 0

section .bss
alignb 16
stack_bottom:
    resb 16384
stack_top:

extern kernel_main
extern pml4

section .text
global _start
_start:
    mov esp, stack_top
    lgdt [gdt_desc]
    jmp 0x08:gdt_reloaded          ; reload CS to use our own GDT
gdt_reloaded:
    cli
    push 0
    popf
    call kernel_main               ; enter C: build page tables, then enable paging from here
.hang:
    hlt
    jmp .hang

; =====================================================================
; enter_long_mode: load CR3 -> enable PAE -> enable PG -> far jump to 64-bit
; (called from C, does not return)
; =====================================================================
global enter_long_mode
enter_long_mode:
    ; EFER.LME (bit8)
    mov ecx, 0xC0000080
    rdmsr
    or  eax, 0x00000100
    wrmsr
    ; CR4.PAE (bit5)
    mov eax, cr4
    or  eax, 0x20
    mov cr4, eax
    ; CR3 = address of PML4 (with identity mapping, virtual == physical)
    mov eax, pml4
    mov cr3, eax
    ; CR0.PG (bit31) -- paging takes effect right after the next mov
    mov eax, cr0
    or  eax, 0x80000000
    mov cr0, eax
    ; far jump to the 64-bit code segment
    jmp 0x18:long_mode_entry

; =====================================================================
; 64-bit code: print CR0/CR3/CR4 to prove we really entered long mode
; =====================================================================
section .text
BITS 64
long_mode_entry:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov fs, ax
    mov gs, ax

    mov rax, cr0
    call print_hex64
    mov rax, cr3
    call print_hex64
    mov rax, cr4
    call print_hex64

    lea rsi, [msg]
    call print_str
.hang:
    hlt
    jmp .hang

; ---------- serial helpers (COM1 = 0x3F8) ----------
print_str:                  ; rsi = NUL-terminated string
    lodsb
    test al, al
    jz .done
    call wait_serial
    mov dx, 0x3F8
    out dx, al
    jmp print_str
.done:
    ret

wait_serial:                ; wait until the transmit buffer is empty; al is preserved
    push rax
    push rdx
.w:
    mov dx, 0x3FD
    in  al, dx
    test al, 0x20
    jz .w
    pop rdx
    pop rax
    ret

print_hex64:                ; print rax as 16 hex digits + CRLF
    push rax
    push rbx
    push rcx
    push rdx
    mov rbx, rax
    mov rcx, 16
.next:
    rol rbx, 4
    mov edx, ebx
    and edx, 0xF
    lea rsi, [hexchars]
    add rsi, rdx
    mov al, [rsi]
    call wait_serial
    mov dx, 0x3F8
    out dx, al
    dec rcx
    jnz .next
    lea rsi, [crnl]
    call print_str
    pop rdx
    pop rcx
    pop rbx
    pop rax
    ret
