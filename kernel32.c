/* =====================================================================
 * kernel32.c — 32-bit part: build page tables + serial output
 * Identity-map the first 1GB of physical memory with 2MB huge pages
 * (virtual address == physical address)
 * ===================================================================== */
#include <stdint.h>

/* Three tables, must be 4KB aligned (required for the table base address in
 * CR3) */
volatile uint64_t pml4[512] __attribute__((aligned(4096)));
volatile uint64_t pdpt[512] __attribute__((aligned(4096)));
volatile uint64_t pd[512] __attribute__((aligned(4096)));

static inline void outb(uint16_t port, uint8_t val) {
  __asm__ volatile("outb %0, %1" ::"a"(val), "Nd"(port));
}
static inline uint8_t inb(uint16_t port) {
  uint8_t r;
  __asm__ volatile("inb %1, %0" : "=a"(r) : "Nd"(port));
  return r;
}

void serial_puts(const char *s) {
  while (*s) {
    while (!(inb(0x3FD) & 0x20)) {
    }
    outb(0x3F8, *s++);
  }
}

void enter_long_mode(void) __attribute__((noreturn));

void kernel_main(void) {
  serial_puts("[1] 32-bit protected mode, paging = OFF\r\n");

  /* PDE: 0x83 = P(1) | RW(1) | PS(1) -- PS=1 means this is a 2MB huge page */
  for (int i = 0; i < 512; i++)
    pd[i] = ((uint64_t)i << 21) | 0x83;
  pdpt[0] = (uint64_t)(uintptr_t)pd | 0x03; /* P | RW */
  pml4[0] = (uint64_t)(uintptr_t)pdpt | 0x03;

  serial_puts("[2] page tables built, about to load CR3\r\n");
  enter_long_mode();
}
