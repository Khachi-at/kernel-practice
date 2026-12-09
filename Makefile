CC      = gcc
CFLAGS  = -m32 -ffreestanding -nostdlib -fno-stack-protector -fno-pic -fno-pie -O0 -g -Wall
QEMU    = qemu-system-x86_64

kernel.elf: boot.o kernel32.o linker.ld
	ld -m elf_i386 -T linker.ld -o kernel.elf boot.o kernel32.o

boot.o: boot.asm
	nasm -f elf32 boot.asm -o boot.o

kernel32.o: kernel32.c
	$(CC) $(CFLAGS) -c kernel32.c -o kernel32.o

# Note: do not add -enable-kvm; the default TCG is required to single-step from the reset vector
run: kernel.elf
	$(QEMU) -kernel kernel.elf -display none -serial stdio -monitor none \
	        -no-reboot -s -S -m 256

clean:
	rm -f *.o kernel.elf
