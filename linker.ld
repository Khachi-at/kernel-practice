/* Linked at 1MB (QEMU -kernel default load address) */
ENTRY(_start)

SECTIONS {
    . = 0x00100000;

    .text : {
        *(.multiboot)
        *(.text*)
    }
    .rodata : { *(.rodata*) }
    .data   : { *(.data*)   }
    .bss    : { *(.bss*) *(COMMON) }
}
