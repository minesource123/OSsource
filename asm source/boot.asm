; boot.asm - 16-bit MBR -> 32-bit Protected Mode (CLI Text Mode 0x03)
[ORG 0x7C00]
[BITS 16]

KERNEL_SEG   equ 0x1000
KERNEL_LOAD  equ 0x0000
SECTORS_LOAD equ 128

start:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00
    sti

    mov [boot_drive], dl

    ; Set 80x25 16-color VGA text mode (CLI only)
    mov ax, 0x0003
    int 0x10

    ; Load kernel + bundled .img apps starting at C=0, H=0, S=2
    mov ax, KERNEL_SEG
    mov es, ax
    mov bx, KERNEL_LOAD
    mov ah, 0x02
    mov al, SECTORS_LOAD
    mov ch, 0x00
    mov cl, 0x02
    mov dh, 0x00
    mov dl, [boot_drive]
    int 0x13
    jnc .a20_enable

    ; Retry once on drive reset
    xor ah, ah
    mov dl, [boot_drive]
    int 0x13
    mov ax, KERNEL_SEG
    mov es, ax
    mov bx, KERNEL_LOAD
    mov ah, 0x02
    mov al, SECTORS_LOAD
    mov ch, 0x00
    mov cl, 0x02
    mov dh, 0x00
    mov dl, [boot_drive]
    int 0x13
    jc disk_error

.a20_enable:
    in al, 0x92
    or al, 2
    and al, 0xFE
    out 0x92, al

    cli
    lgdt [gdt_descriptor]

    mov eax, cr0
    or eax, 1
    mov cr0, eax

    jmp 0x08:init_pm

disk_error:
    mov si, msg_dsk_err
    mov ah, 0x0E
.p:
    lodsb
    test al, al
    jz .h
    int 0x10
    jmp .p
.h:
    hlt
    jmp .h

[BITS 32]
init_pm:
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov esp, 0x90000

    jmp 0x08:0x10000

[BITS 16]
boot_drive: db 0
msg_dsk_err: db "Disk read error!", 0

align 8
gdt_start:
    dq 0x0000000000000000
    dw 0xFFFF
    dw 0x0000
    db 0x00
    db 10011010b
    db 11001111b
    db 0x00
    dw 0xFFFF
    dw 0x0000
    db 0x00
    db 10010010b
    db 11001111b
    db 0x00
gdt_end:

gdt_descriptor:
    dw gdt_end - gdt_start - 1
    dd gdt_start

times 510 - ($ - $$) db 0
dw 0xAA55