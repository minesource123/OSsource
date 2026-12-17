; kernel.asm - MantisOS 32-bit CLI Kernel (FS, MemMgr, MemPtr, AsmC, APK, .IMG Apps)
[ORG 0x10000]
[BITS 32]

VID_MEM     equ 0xB8000
COLS        equ 80
ROWS        equ 25

ATTR_NORM   equ 0x07
ATTR_CYAN   equ 0x0B
ATTR_GREEN  equ 0x0A
ATTR_YELLOW equ 0x0E
ATTR_RED    equ 0x0C
ATTR_WHITE  equ 0x0F

HEAP_START  equ 0x00100000
HEAP_END    equ 0x00400000
FS_POOL     equ 0x00400000
MAX_NODES   equ 64

MODE_INSTALL    equ 0
MODE_FDISK      equ 1
MODE_ADDUSER    equ 2
MODE_PASSWD     equ 3
MODE_LOGIN_USER equ 4
MODE_LOGIN_PASS equ 5
MODE_SHELL      equ 6

main:
    call clr_scr
    call init_mem_mgr
    call init_fs
    call init_default_user

    mov dword [shell_mode], MODE_INSTALL
    mov dword [part_created], 0
    mov dword [pacap_installed], 0
    mov dword [sys_updated], 0
    mov dword [boot_installed], 0

    mov esi, msg_banner
    mov bl, ATTR_CYAN
    call print_str

    call print_prompt

.main_loop:
    call read_line
    call handle_line
    call print_prompt
    jmp .main_loop

; -------------------------------------------------------------------------
; Memory Manager & Memory Pointer Subsystem
; -------------------------------------------------------------------------
init_mem_mgr:
    mov dword [heap_ptr], HEAP_START
    mov dword [alloc_count], 0
    mov dword [mem_pointer], HEAP_START
    ret

mem_alloc:
    push ebx
    add eax, 15
    and eax, 0xFFFFFFF0
    mov ebx, [heap_ptr]
    add ebx, eax
    cmp ebx, HEAP_END
    jae .oom
    mov eax, [heap_ptr]
    mov [heap_ptr], ebx
    mov [mem_pointer], eax
    inc dword [alloc_count]
    pop ebx
    ret
.oom:
    xor eax, eax
    pop ebx
    ret

; -------------------------------------------------------------------------
; Hierarchical Filesystem (/ , /bin, /etc, /home, /var, /mnt)
; Node layout (64 bytes):
;   +0  : byte  type (0 = unused, 1 = dir, 2 = file)
;   +4  : dword parent_id (-1 for root)
;   +8  : 32 bytes null-terminated name
;   +40 : dword data_ptr
;   +44 : dword data_len
; -------------------------------------------------------------------------
init_fs:
    pushad
    mov edi, fs_nodes
    mov ecx, (MAX_NODES * 64) / 4
    xor eax, eax
    rep stosd

    mov dword [fs_pool_ptr], FS_POOL
    mov dword [cwd_id], 0

    mov byte [fs_nodes + 0], 1
    mov dword [fs_nodes + 4], 0xFFFFFFFF
    mov esi, s_root
    lea edi, [fs_nodes + 8]
    call strcpy

    mov eax, 0
    mov esi, s_d_bin
    call fs_create_dir

    mov eax, 0
    mov esi, s_d_etc
    call fs_create_dir

    mov eax, 0
    mov esi, s_d_home
    call fs_create_dir

    mov eax, 0
    mov esi, s_d_var
    call fs_create_dir

    mov eax, 0
    mov esi, s_d_mnt
    call fs_create_dir

    mov eax, 2
    mov esi, s_f_osrel
    mov edi, s_osrel_txt
    call fs_create_file_str

    popad
    ret

init_default_user:
    mov esi, s_def_user
    mov edi, cur_user
    call strcpy
    mov esi, s_def_pass
    mov edi, cur_pass
    call strcpy
    mov esi, s_def_host
    mov edi, cur_host
    call strcpy
    ret

fs_create_dir:
    push ebx
    push ecx
    push edx
    push edi
    mov ebx, eax
    mov edx, esi
    call fs_find_free_slot
    cmp eax, -1
    je .done
    mov ecx, eax
    shl ecx, 6
    mov byte [fs_nodes + ecx + 0], 1
    mov [fs_nodes + ecx + 4], ebx
    push esi
    mov esi, edx
    lea edi, [fs_nodes + ecx + 8]
    call strcpy
    pop esi
.done:
    pop edi
    pop edx
    pop ecx
    pop ebx
    ret

fs_create_file_str:
    push ebx
    push ecx
    push edx
    mov ebx, eax
    mov edx, esi
    push edi
    call fs_find_free_slot
    pop edi
    cmp eax, -1
    je .fail
    mov ecx, eax
    shl ecx, 6
    mov byte [fs_nodes + ecx + 0], 2
    mov [fs_nodes + ecx + 4], ebx
    push esi
    mov esi, edx
    lea edi, [fs_nodes + ecx + 8]
    call strcpy
    pop esi

    push edi
    mov esi, [esp + 4]
    call strlen
    inc eax
    mov ebx, [fs_pool_ptr]
    mov [fs_nodes + ecx + 40], ebx
    mov [fs_nodes + ecx + 44], eax
    mov esi, [esp + 4]
    mov edi, ebx
    push ecx
    mov ecx, eax
    rep movsb
    pop ecx
    add [fs_pool_ptr], eax
    add dword [fs_pool_ptr], 15
    and dword [fs_pool_ptr], 0xFFFFFFF0
    pop edi
    pop edx
    pop ecx
    pop ebx
    ret
.fail:
    mov eax, -1
    pop edx
    pop ecx
    pop ebx
    ret

fs_create_file_bin:
    push edx
    push edi
    mov edx, esi
    push ebx
    push ecx
    call fs_find_free_slot
    pop ecx
    pop ebx
    cmp eax, -1
    je .fail
    push eax
    shl eax, 6
    mov byte [fs_nodes + eax + 0], 2
    mov [fs_nodes + eax + 4], edx
    push esi
    mov esi, [esp + 16]
    lea edi, [fs_nodes + eax + 8]
    call strcpy
    pop esi
    mov edi, [fs_pool_ptr]
    mov [fs_nodes + eax + 40], edi
    mov [fs_nodes + eax + 44], ecx
    push ecx
    mov esi, ebx
    rep movsb
    pop ecx
    add [fs_pool_ptr], ecx
    add dword [fs_pool_ptr], 15
    and dword [fs_pool_ptr], 0xFFFFFFF0
    pop eax
    pop edi
    pop edx
    ret
.fail:
    mov eax, -1
    pop edi
    pop edx
    ret

fs_find_free_slot:
    push ecx
    xor ecx, ecx
.l:
    cmp ecx, MAX_NODES
    jae .full
    mov eax, ecx
    shl eax, 6
    cmp byte [fs_nodes + eax + 0], 0
    je .found
    inc ecx
    jmp .l
.found:
    mov eax, ecx
    pop ecx
    ret
.full:
    mov eax, -1
    pop ecx
    ret

fs_find_child:
    push ebx
    push ecx
    push edi
    mov ebx, eax
    xor ecx, ecx
.l:
    cmp ecx, MAX_NODES
    jae .notf
    mov eax, ecx
    shl eax, 6
    cmp byte [fs_nodes + eax + 0], 0
    je .next
    cmp [fs_nodes + eax + 4], ebx
    jne .next
    lea edi, [fs_nodes + eax + 8]
    call strcmp
    je .found
.next:
    inc ecx
    jmp .l
.found:
    mov eax, ecx
    pop edi
    pop ecx
    pop ebx
    ret
.notf:
    mov eax, -1
    pop edi
    pop ecx
    pop ebx
    ret

; -------------------------------------------------------------------------
; Prompt & Input Line Dispatcher
; -------------------------------------------------------------------------
print_prompt:
    pushad
    mov eax, [shell_mode]
    cmp eax, MODE_INSTALL
    je .p_inst
    cmp eax, MODE_FDISK
    je .p_fdisk
    cmp eax, MODE_ADDUSER
    je .p_adduser
    cmp eax, MODE_PASSWD
    je .p_passwd
    cmp eax, MODE_LOGIN_USER
    je .p_luser
    cmp eax, MODE_LOGIN_PASS
    je .p_lpass

    mov bl, ATTR_GREEN
    mov esi, cur_user
    call print_str
    mov bl, ATTR_WHITE
    mov esi, s_at_root
    call print_str
    call print_cwd_path
    mov bl, ATTR_WHITE
    mov esi, s_dollar
    call print_str
    popad
    ret

.p_inst:
    mov bl, ATTR_CYAN
    mov esi, s_inst_prompt
    call print_str
    popad
    ret

.p_fdisk:
    mov bl, ATTR_YELLOW
    mov esi, s_fdisk_prompt
    call print_str
    popad
    ret

.p_adduser:
    mov bl, ATTR_YELLOW
    mov esi, s_user_prompt
    call print_str
    popad
    ret

.p_passwd:
    mov bl, ATTR_YELLOW
    mov esi, s_pass_prompt
    call print_str
    popad
    ret

.p_luser:
    mov bl, ATTR_CYAN
    mov esi, s_login_user_q
    call print_str
    popad
    ret

.p_lpass:
    mov bl, ATTR_CYAN
    mov esi, s_login_pass_q
    call print_str
    popad
    ret

print_cwd_path:
    push eax
    push esi
    mov bl, ATTR_CYAN
    mov eax, [cwd_id]
    cmp eax, 0
    jne .subd
    mov esi, s_slash
    call print_str
    pop esi
    pop eax
    ret
.subd:
    mov esi, s_slash
    call print_str
    shl eax, 6
    lea esi, [fs_nodes + eax + 8]
    call print_str
    pop esi
    pop eax
    ret

handle_line:
    pushad
    mov esi, line_buf
    call trim_leading
    cmp byte [esi], 0
    je .done

    mov eax, [shell_mode]
    cmp eax, MODE_INSTALL
    je .do_install
    cmp eax, MODE_FDISK
    je .do_fdisk
    cmp eax, MODE_ADDUSER
    je .do_adduser
    cmp eax, MODE_PASSWD
    je .do_passwd
    cmp eax, MODE_LOGIN_USER
    je .do_login_user
    cmp eax, MODE_LOGIN_PASS
    je .do_login_pass
    jmp .do_shell

.do_install:
    call cmd_install
    jmp .done
.do_fdisk:
    call cmd_fdisk_sub
    jmp .done
.do_adduser:
    call cmd_adduser_sub
    jmp .done
.do_passwd:
    call cmd_passwd_sub
    jmp .done
.do_login_user:
    call cmd_login_user_sub
    jmp .done
.do_login_pass:
    call cmd_login_pass_sub
    jmp .done
.do_shell:
    call cmd_shell

.done:
    popad
    ret

; -------------------------------------------------------------------------
; Install Console Commands (mantisOS@install/$)
; -------------------------------------------------------------------------
cmd_install:
    mov edi, c_lsblk
    call starts_with_word
    je .lsblk

    mov edi, c_fdisk
    call starts_with_word
    je .fdisk

    mov edi, c_apk_pacap_root
    call streq
    je .apk_pacap

    mov edi, c_root_apk_upd
    call streq
    je .root_upd
    mov edi, c_root_apk_ipd
    call streq
    je .root_upd

    mov edi, c_ms_boot
    call starts_with_word
    je .ms_boot

    mov edi, c_userp
    call starts_with_word
    je .userp

    mov edi, c_passwd
    call starts_with_word
    je .passwd

    mov edi, c_refresh
    call starts_with_word
    je .refresh

    mov edi, c_login
    call starts_with_word
    je .login

    mov edi, c_help
    call starts_with_word
    je .help

    mov bl, ATTR_RED
    mov esi, msg_unk_inst
    call print_str
    ret

.lsblk:
    mov bl, ATTR_WHITE
    mov esi, msg_lsblk_hdr
    call print_str
    mov bl, ATTR_GREEN
    mov esi, msg_lsblk_sda
    call print_str
    cmp dword [part_created], 0
    je .lsblk_done
    mov bl, ATTR_CYAN
    mov esi, msg_lsblk_sda1
    call print_str
.lsblk_done:
    ret

.fdisk:
    mov dword [shell_mode], MODE_FDISK
    mov bl, ATTR_YELLOW
    mov esi, msg_fdisk_enter
    call print_str
    ret

.apk_pacap:
    mov dword [pacap_installed], 1
    mov eax, 1
    mov esi, s_app_pacap
    mov ebx, img_pacap_bin
    mov ecx, img_pacap_end - img_pacap_bin
    call fs_create_file_bin
    mov bl, ATTR_GREEN
    mov esi, msg_pacap_ok
    call print_str
    ret

.root_upd:
    cmp dword [pacap_installed], 0
    jne .do_src_compile
    mov bl, ATTR_RED
    mov esi, msg_need_pacap
    call print_str
    ret
.do_src_compile:
    mov dword [sys_updated], 1
    mov eax, 1
    mov esi, s_img_hello
    mov ebx, img_hello_bin
    mov ecx, img_hello_end - img_hello_bin
    call fs_create_file_bin

    mov eax, 1
    mov esi, s_img_calc
    mov ebx, img_calc_bin
    mov ecx, img_calc_end - img_calc_bin
    call fs_create_file_bin

    mov eax, 1
    mov esi, s_img_sys
    mov ebx, img_sys_bin
    mov ecx, img_sys_end - img_sys_bin
    call fs_create_file_bin

    mov bl, ATTR_CYAN
    mov esi, msg_gentoo_upd
    call print_str
    ret

.ms_boot:
    mov dword [boot_installed], 1
    mov bl, ATTR_GREEN
    mov esi, msg_boot_ok
    call print_str
    ret

.userp:
    mov dword [shell_mode], MODE_ADDUSER
    ret

.passwd:
    mov dword [shell_mode], MODE_PASSWD
    ret

.refresh:
    call clr_scr
    mov bl, ATTR_GREEN
    mov esi, msg_refreshed
    call print_str
    ret

.login:
    mov dword [shell_mode], MODE_LOGIN_USER
    ret

.help:
    mov bl, ATTR_WHITE
    mov esi, msg_inst_help
    call print_str
    ret

cmd_fdisk_sub:
    mov edi, c_create
    call starts_with_word
    je .f_create

    mov edi, c_esc
    call starts_with_word
    je .f_esc

    mov bl, ATTR_RED
    mov esi, msg_fdisk_bad
    call print_str
    ret

.f_create:
    mov dword [part_created], 1
    mov bl, ATTR_GREEN
    mov esi, msg_part_ok
    call print_str
    ret

.f_esc:
    mov dword [shell_mode], MODE_INSTALL
    mov bl, ATTR_CYAN
    mov esi, msg_esc_back
    call print_str
    ret

cmd_adduser_sub:
    mov edi, cur_user
    call strcpy
    mov dword [shell_mode], MODE_INSTALL
    mov bl, ATTR_GREEN
    mov esi, msg_user_set
    call print_str
    ret

cmd_passwd_sub:
    mov edi, cur_pass
    call strcpy
    mov dword [shell_mode], MODE_LOGIN_USER
    mov bl, ATTR_GREEN
    mov esi, msg_pass_set
    call print_str
    ret

cmd_login_user_sub:
    mov edi, tmp_login_user
    call strcpy
    mov dword [shell_mode], MODE_LOGIN_PASS
    ret

cmd_login_pass_sub:
    mov edi, cur_pass
    call strcmp
    je .pass_ok
    mov bl, ATTR_RED
    mov esi, msg_login_fail
    call print_str
    mov dword [shell_mode], MODE_LOGIN_USER
    ret
.pass_ok:
    mov esi, tmp_login_user
    cmp byte [esi], 0
    je .keep_user
    mov edi, cur_user
    call strcpy
.keep_user:
    mov dword [cwd_id], 0
    mov dword [shell_mode], MODE_SHELL
    call clr_scr
    mov bl, ATTR_GREEN
    mov esi, msg_welcome_shell
    call print_str
    ret

; -------------------------------------------------------------------------
; Main Shell Commands (username@root/$)
; -------------------------------------------------------------------------
cmd_shell:
    mov edi, c_cd
    call starts_with_word
    je .cd

    mov edi, c_pwd
    call starts_with_word
    je .pwd

    mov edi, c_ls
    call starts_with_word
    je .ls

    mov edi, c_apk_list
    call streq
    je .apk_list

    mov edi, c_root_apk_upd
    call streq
    je .apk_upd
    mov edi, c_root_apk_ipd
    call streq
    je .apk_upd

    mov edi, c_apk_inst_pfx
    call starts_with_prefix
    je .apk_install

    mov edi, c_cr
    call starts_with_prefix
    je .cr_file

    mov edi, c_mkdir
    call starts_with_prefix
    je .mkdir

    mov edi, c_fastfetch
    call starts_with_word
    je .fastfetch

    mov edi, c_date
    call starts_with_word
    je .date

    mov edi, c_memptr
    call starts_with_word
    je .memptr

    mov edi, c_asmc
    call starts_with_prefix
    je .asmc

    mov edi, c_clear
    call starts_with_word
    je .clear
    mov edi, c_refresh
    call starts_with_word
    je .clear

    mov edi, c_logout
    call starts_with_word
    je .logout

    mov edi, c_help
    call starts_with_word
    je .help

    call try_run_img_app
    jc .done

    mov bl, ATTR_RED
    mov esi, msg_unk_cmd
    call print_str
.done:
    ret

.cd:
    add esi, 2
    call trim_leading
    cmp byte [esi], 0
    je .cd_root
    mov edi, s_slash
    call strcmp
    je .cd_root
    mov edi, s_dotdot
    call strcmp
    je .cd_root

    cmp byte [esi], '/'
    jne .find_dir
    inc esi
    cmp byte [esi], 0
    je .cd_root

.find_dir:
    mov eax, 0
    call fs_find_child
    cmp eax, -1
    je .cd_err
    mov ebx, eax
    shl ebx, 6
    cmp byte [fs_nodes + ebx + 0], 1
    jne .cd_err
    mov [cwd_id], eax
    ret
.cd_root:
    mov dword [cwd_id], 0
    ret
.cd_err:
    mov bl, ATTR_RED
    mov esi, msg_no_dir
    call print_str
    ret

.pwd:
    call print_cwd_path
    call print_nl
    ret

.ls:
    mov ebx, [cwd_id]
    xor ecx, ecx
.ls_loop:
    cmp ecx, MAX_NODES
    jae .ls_done
    mov eax, ecx
    shl eax, 6
    cmp byte [fs_nodes + eax + 0], 0
    je .ls_next
    cmp [fs_nodes + eax + 4], ebx
    jne .ls_next

    cmp byte [fs_nodes + eax + 0], 1
    je .ls_dir
    mov bl, ATTR_WHITE
    jmp .ls_p
.ls_dir:
    mov bl, ATTR_CYAN
.ls_p:
    push esi
    lea esi, [fs_nodes + eax + 8]
    call print_str
    mov esi, s_space
    call print_str
    pop esi
.ls_next:
    inc ecx
    jmp .ls_loop
.ls_done:
    call print_nl
    ret

.apk_list:
    mov bl, ATTR_CYAN
    mov esi, msg_apk_list_hdr
    call print_str
    mov bl, ATTR_WHITE
    mov esi, msg_apk_items
    call print_str
    ret

.apk_upd:
    mov dword [sys_updated], 1
    mov bl, ATTR_GREEN
    mov esi, msg_gentoo_upd
    call print_str
    ret

.apk_install:
    add esi, 12
    call trim_leading
    cmp byte [esi], 0
    je .apk_list

    cmp byte [esi], '1'
    je .inst_hello
    cmp byte [esi], '2'
    je .inst_calc
    cmp byte [esi], '3'
    je .inst_sys

    mov edi, s_pkg_hello
    call strcmp
    je .inst_hello
    mov edi, s_pkg_calc
    call strcmp
    je .inst_calc
    mov edi, s_pkg_sys
    call strcmp
    je .inst_sys

    mov eax, 1
    mov edi, s_generic_txt
    call fs_create_file_str
    mov bl, ATTR_GREEN
    mov esi, msg_pkg_inst
    call print_str
    ret

.inst_hello:
    mov eax, 1
    mov esi, s_img_hello
    mov ebx, img_hello_bin
    mov ecx, img_hello_end - img_hello_bin
    call fs_create_file_bin
    mov bl, ATTR_GREEN
    mov esi, msg_img_hello_inst
    call print_str
    ret

.inst_calc:
    mov eax, 1
    mov esi, s_img_calc
    mov ebx, img_calc_bin
    mov ecx, img_calc_end - img_calc_bin
    call fs_create_file_bin
    mov bl, ATTR_GREEN
    mov esi, msg_img_calc_inst
    call print_str
    ret

.inst_sys:
    mov eax, 1
    mov esi, s_img_sys
    mov ebx, img_sys_bin
    mov ecx, img_sys_end - img_sys_bin
    call fs_create_file_bin
    mov bl, ATTR_GREEN
    mov esi, msg_img_sys_inst
    call print_str
    ret

.cr_file:
    add esi, 3
    call trim_leading
    cmp byte [esi], 0
    je .cr_err
    mov edi, tmp_name
.cr_cp:
    lodsb
    test al, al
    jz .cr_endn
    cmp al, ' '
    je .cr_endn
    stosb
    jmp .cr_cp
.cr_endn:
    mov byte [edi], 0
    dec esi
    call trim_leading
    cmp byte [esi], 0
    jne .cr_has_txt
    mov edi, s_empty_file
    jmp .cr_make
.cr_has_txt:
    mov edi, esi
.cr_make:
    mov eax, [cwd_id]
    mov esi, tmp_name
    call fs_create_file_str
    mov bl, ATTR_GREEN
    mov esi, msg_file_created
    call print_str
    ret
.cr_err:
    mov bl, ATTR_RED
    mov esi, msg_cr_usage
    call print_str
    ret

.mkdir:
    add esi, 6
    call trim_leading
    cmp byte [esi], 0
    je .mk_err
    mov eax, [cwd_id]
    call fs_create_dir
    mov bl, ATTR_GREEN
    mov esi, msg_dir_created
    call print_str
    ret
.mk_err:
    mov bl, ATTR_RED
    mov esi, msg_mk_usage
    call print_str
    ret

.fastfetch:
    mov bl, ATTR_CYAN
    mov esi, msg_ff_logo
    call print_str
    mov bl, ATTR_WHITE
    mov esi, msg_ff_os
    call print_str
    mov bl, ATTR_GREEN
    mov esi, cur_user
    call print_str
    call print_nl
    mov bl, ATTR_WHITE
    mov esi, msg_ff_arch
    call print_str
    mov eax, [heap_ptr]
    call print_hex32
    call print_nl
    ret

.date:
    mov bl, ATTR_YELLOW
    mov esi, msg_date_pfx
    call print_str

    mov al, 0x07
    call read_cmos_bcd
    call print_hex8
    mov bl, ATTR_WHITE
    mov esi, s_dash
    call print_str

    mov al, 0x08
    call read_cmos_bcd
    call print_hex8
    mov bl, ATTR_WHITE
    mov esi, s_dash
    call print_str

    mov bl, ATTR_YELLOW
    mov esi, s_20
    call print_str
    mov al, 0x09
    call read_cmos_bcd
    call print_hex8

    mov bl, ATTR_WHITE
    mov esi, s_space
    call print_str

    mov al, 0x02
    call read_cmos_bcd
    call print_hex8
    mov bl, ATTR_WHITE
    mov esi, s_colon
    call print_str
    mov al, 0x00
    call read_cmos_bcd
    call print_hex8
    call print_nl
    ret

.memptr:
    mov eax, 16
    call mem_alloc
    mov bl, ATTR_CYAN
    mov esi, msg_memptr_lbl
    call print_str
    mov eax, [mem_pointer]
    call print_hex32
    call print_nl
    ret

.asmc:
    add esi, 5
    call trim_leading
    cmp byte [esi], 0
    je .asmc_err
    mov eax, 16
    call mem_alloc
    mov edi, eax
    mov byte [edi + 0], 0x90
    mov byte [edi + 1], 0xC3
    mov eax, 1
    mov esi, s_a_img
    mov ebx, [mem_pointer]
    mov ecx, 2
    call fs_create_file_bin
    mov bl, ATTR_GREEN
    mov esi, msg_asmc_ok
    call print_str
    ret
.asmc_err:
    mov bl, ATTR_RED
    mov esi, msg_asmc_usage
    call print_str
    ret

.clear:
    call clr_scr
    ret

.logout:
    mov dword [shell_mode], MODE_LOGIN_USER
    ret

.help:
    mov bl, ATTR_WHITE
    mov esi, msg_shell_help
    call print_str
    ret

try_run_img_app:
    push esi
    mov edi, s_pkg_hello
    call strcmp
    je .run_hello
    mov edi, s_img_hello
    call strcmp
    je .run_hello

    mov edi, s_pkg_calc
    call strcmp
    je .run_calc
    mov edi, s_img_calc
    call strcmp
    je .run_calc

    mov edi, s_pkg_sys
    call strcmp
    je .run_sys
    mov edi, s_img_sys
    call strcmp
    je .run_sys

    pop esi
    clc
    ret

.run_hello:
    pop esi
    mov bl, ATTR_GREEN
    mov esi, msg_run_hello
    call print_str
    stc
    ret

.run_calc:
    pop esi
    mov bl, ATTR_YELLOW
    mov esi, msg_run_calc
    call print_str
    stc
    ret

.run_sys:
    pop esi
    mov bl, ATTR_CYAN
    mov esi, msg_run_sys
    call print_str
    stc
    ret

; -------------------------------------------------------------------------
; VGA 80x25 Text Console & PS/2 Keyboard Driver
; -------------------------------------------------------------------------
read_cmos_bcd:
    out 0x70, al
    in al, 0x71
    ret

clr_scr:
    pushad
    mov edi, VID_MEM
    mov ecx, COLS * ROWS
    mov ax, (ATTR_NORM << 8) | ' '
    rep stosw
    mov dword [cursor_pos], 0
    call sync_hw_cursor
    popad
    ret

print_nl:
    push eax
    push ebx
    mov eax, [cursor_pos]
    xor edx, edx
    mov ebx, COLS
    div ebx
    inc eax
    imul eax, COLS
    cmp eax, COLS * ROWS
    jb .set
    call scroll_scr
    mov eax, (ROWS - 1) * COLS
.set:
    mov [cursor_pos], eax
    call sync_hw_cursor
    pop ebx
    pop eax
    ret

scroll_scr:
    pushad
    mov esi, VID_MEM + (COLS * 2)
    mov edi, VID_MEM
    mov ecx, ((ROWS - 1) * COLS * 2) / 4
    rep movsd

    mov edi, VID_MEM + ((ROWS - 1) * COLS * 2)
    mov ecx, COLS
    mov ax, (ATTR_NORM << 8) | ' '
    rep stosw
    popad
    ret

print_str:
    pushad
.l:
    lodsb
    test al, al
    jz .done
    cmp al, 10
    je .nl
    call put_char_attr
    jmp .l
.nl:
    call print_nl
    jmp .l
.done:
    popad
    ret

put_char_attr:
    push eax
    push ebx
    push edi
    cmp dword [cursor_pos], COLS * ROWS
    jb .ok
    call scroll_scr
    mov dword [cursor_pos], (ROWS - 1) * COLS
.ok:
    mov edi, [cursor_pos]
    shl edi, 1
    add edi, VID_MEM
    mov ah, bl
    mov [edi], ax
    inc dword [cursor_pos]
    call sync_hw_cursor
    pop edi
    pop ebx
    pop eax
    ret

sync_hw_cursor:
    pushad
    mov ebx, [cursor_pos]
    mov dx, 0x3D4
    mov al, 0x0E
    out dx, al
    inc dx
    mov al, bh
    out dx, al

    dec dx
    mov al, 0x0F
    out dx, al
    inc dx
    mov al, bl
    out dx, al
    popad
    ret

read_line:
    pushad
    mov edi, line_buf
    xor ecx, ecx
.loop:
    call wait_scancode
    cmp al, 0xE0
    je .loop
    test al, 0x80
    jnz .loop

    cmp al, 0x1C
    je .enter
    cmp al, 0x0E
    je .bksp
    cmp al, 0x01
    je .esc_key

    call scancode_to_ascii
    test al, al
    jz .loop
    cmp ecx, 126
    jae .loop

    mov [edi + ecx], al
    inc ecx
    mov bl, ATTR_WHITE
    call put_char_attr
    jmp .loop

.bksp:
    test ecx, ecx
    jz .loop
    dec ecx
    dec dword [cursor_pos]
    mov al, ' '
    mov bl, ATTR_NORM
    call put_char_attr
    dec dword [cursor_pos]
    call sync_hw_cursor
    jmp .loop

.esc_key:
    mov byte [edi + 0], 'e'
    mov byte [edi + 1], 's'
    mov byte [edi + 2], 'c'
    mov byte [edi + 3], 0
    call print_nl
    popad
    ret

.enter:
    mov byte [edi + ecx], 0
    call print_nl
    popad
    ret

wait_scancode:
.w:
    in al, 0x64
    test al, 1
    jz .w
    in al, 0x60
    ret

scancode_to_ascii:
    cmp al, 64
    jae .none
    movzx eax, al
    mov al, [sc_map + eax]
    ret
.none:
    xor al, al
    ret

; -------------------------------------------------------------------------
; String & Hex Helpers
; -------------------------------------------------------------------------
trim_leading:
.l:
    cmp byte [esi], ' '
    jne .d
    inc esi
    jmp .l
.d:
    ret

strcpy:
    push eax
.l:
    lodsb
    stosb
    test al, al
    jnz .l
    pop eax
    ret

strlen:
    push esi
    xor eax, eax
.l:
    cmp byte [esi + eax], 0
    je .d
    inc eax
    jmp .l
.d:
    pop esi
    ret

streq:
strcmp:
    push esi
    push edi
.l:
    mov al, [esi]
    mov ah, [edi]
    cmp al, ah
    jne .ne
    test al, al
    jz .eq
    inc esi
    inc edi
    jmp .l
.eq:
    pop edi
    pop esi
    cmp al, al
    ret
.ne:
    pop edi
    pop esi
    or eax, 1
    ret

starts_with_word:
    push esi
    push edi
.l:
    mov ah, [edi]
    test ah, ah
    jz .check_end
    mov al, [esi]
    cmp al, ah
    jne .no
    inc esi
    inc edi
    jmp .l
.check_end:
    mov al, [esi]
    test al, al
    jz .yes
    cmp al, ' '
    je .yes
.no:
    pop edi
    pop esi
    or eax, 1
    ret
.yes:
    pop edi
    pop esi
    cmp al, al
    ret

starts_with_prefix:
    push esi
    push edi
.l:
    mov ah, [edi]
    test ah, ah
    jz .yes
    mov al, [esi]
    cmp al, ah
    jne .no
    inc esi
    inc edi
    jmp .l
.no:
    pop edi
    pop esi
    or eax, 1
    ret
.yes:
    pop edi
    pop esi
    cmp al, al
    ret

print_hex32:
    pushad
    mov ebx, eax
    mov ecx, 8
.l:
    rol ebx, 4
    mov eax, ebx
    and eax, 0x0F
    call hex_ch
    mov bl, ATTR_CYAN
    call put_char_attr
    dec ecx
    jnz .l
    popad
    ret

print_hex8:
    pushad
    mov bl, al
    shr al, 4
    and al, 0x0F
    call hex_ch
    push ebx
    mov bl, ATTR_YELLOW
    call put_char_attr
    pop ebx
    mov al, bl
    and al, 0x0F
    call hex_ch
    mov bl, ATTR_YELLOW
    call put_char_attr
    popad
    ret

hex_ch:
    cmp al, 9
    jbe .d
    add al, 'A' - 10
    ret
.d:
    add al, '0'
    ret

; -------------------------------------------------------------------------
; Bundled Assembly .IMG Apps
; -------------------------------------------------------------------------
img_pacap_bin:
    db 0x90, 0x90, 0xC3
img_pacap_end:

img_hello_bin:
    db "MANTIS-IMG: HELLO FROM ASSEMBLY APP", 0
img_hello_end:

img_calc_bin:
    db "MANTIS-IMG: CALC READY (2+2=4)", 0
img_calc_end:

img_sys_bin:
    db "MANTIS-IMG: SYSINFO OK (X86-32 CLI)", 0
img_sys_end:

; -------------------------------------------------------------------------
; Data & Scan-Code Map
; -------------------------------------------------------------------------
cursor_pos:     dd 0
shell_mode:     dd MODE_INSTALL
cwd_id:         dd 0
part_created:   dd 0
pacap_installed:dd 0
sys_updated:    dd 0
boot_installed: dd 0

heap_ptr:       dd HEAP_START
alloc_count:    dd 0
mem_pointer:    dd HEAP_START
fs_pool_ptr:    dd FS_POOL

cur_user:       times 32 db 0
cur_pass:       times 32 db 0
cur_host:       times 32 db 0
tmp_login_user: times 32 db 0
tmp_name:       times 64 db 0
line_buf:       times 128 db 0

fs_nodes:       times (MAX_NODES * 64) db 0

s_root:         db "/", 0
s_slash:        db "/", 0
s_dotdot:       db "..", 0
s_space:        db " ", 0
s_dash:         db "-", 0
s_colon:        db ":", 0
s_20:           db "20", 0
s_empty_file:   db "", 0
s_generic_txt:  db "Installed package payload", 0
s_osrel_txt:    db "NAME=MantisOS CLI", 0

s_d_bin:        db "bin", 0
s_d_etc:        db "etc", 0
s_d_home:       db "home", 0
s_d_var:        db "var", 0
s_d_mnt:        db "mnt", 0
s_f_osrel:      db "os-release", 0

s_def_user:     db "sami", 0
s_def_pass:     db "root123", 0
s_def_host:     db "root", 0

s_inst_prompt:  db "mantisOS@install/$ ", 0
s_fdisk_prompt: db "fdisk(create/esc)> ", 0
s_user_prompt:  db "new username> ", 0
s_pass_prompt:  db "new password> ", 0
s_login_user_q: db "login user> ", 0
s_login_pass_q: db "password> ", 0
s_at_root:      db "@root:", 0
s_dollar:       db "$ ", 0

s_app_pacap:    db "pacap.img", 0
s_img_hello:    db "hello.img", 0
s_img_calc:     db "calc.img", 0
s_img_sys:      db "sysinfo.img", 0
s_a_img:        db "a.img", 0

s_pkg_hello:    db "hello", 0
s_pkg_calc:     db "calc", 0
s_pkg_sys:      db "sysinfo", 0

c_lsblk:        db "lsblk", 0
c_fdisk:        db "fdisk", 0
c_create:       db "create", 0
c_esc:          db "esc", 0
c_apk_pacap_root:db "apk install pacap -root", 0
c_root_apk_upd: db "root apk update", 0
c_root_apk_ipd: db "root apk ipdate", 0
c_ms_boot:      db "ms bootloader /", 0
c_userp:        db "userp", 0
c_passwd:       db "passwd", 0
c_refresh:      db "refresh", 0
c_login:        db "login", 0
c_help:         db "help", 0
c_cd:           db "cd", 0
c_pwd:          db "pwd", 0
c_ls:           db "ls", 0
c_apk_list:     db "apk list", 0
c_apk_inst_pfx: db "apk install ", 0
c_cr:           db "cr ", 0
c_mkdir:        db "mkdir ", 0
c_fastfetch:    db "fastfetch", 0
c_date:         db "date", 0
c_memptr:       db "memptr", 0
c_asmc:         db "asmc ", 0
c_clear:        db "clear", 0
c_logout:       db "logout", 0

msg_banner:         db "MantisOS 32-bit CLI Kernel Booted.", 10, "Type 'help' or run install steps: lsblk, fdisk, apk install pacap -root, root apk update, ms bootloader /, userp, passwd, refresh, login.", 10, 0
msg_unk_inst:       db "Unknown install command. Try: lsblk, fdisk, apk install pacap -root, root apk update, ms bootloader /, userp, passwd, refresh, login", 10, 0
msg_unk_cmd:        db "Command not found. Try: ls, cd, apk list, apk install <pkg>, cr <file>, mkdir <dir>, fastfetch, date, memptr, asmc <op>, help", 10, 0
msg_no_dir:         db "Directory not found.", 10, 0
msg_lsblk_hdr:      db "NAME   SIZE  TYPE", 10, 0
msg_lsblk_sda:      db "sda    64M   disk", 10, 0
msg_lsblk_sda1:     db "sda1   63M   part /", 10, 0
msg_fdisk_enter:    db "fdisk active: type 'create' to make partition, 'esc' to return.", 10, 0
msg_fdisk_bad:      db "Type 'create' or 'esc'.", 10, 0
msg_part_ok:        db "Partition /dev/sda1 created.", 10, 0
msg_esc_back:       db "Returned to mantisOS@install/$", 10, 0
msg_pacap_ok:       db "Installed pacap (-root) into /bin/pacap.img", 10, 0
msg_need_pacap:     db "Install pacap first: apk install pacap -root", 10, 0
msg_gentoo_upd:     db "Compiling assembly source & .img packages (Gentoo style)... OK", 10, 0
msg_boot_ok:        db "Bootloader installed on / (/dev/sda1).", 10, 0
msg_user_set:       db "User added.", 10, 0
msg_pass_set:       db "Password updated. Enter username to login:", 10, 0
msg_login_fail:     db "Invalid password. Try again.", 10, 0
msg_refreshed:      db "Screen refreshed.", 10, 0
msg_welcome_shell:  db "Logged into MantisOS CLI shell.", 10, 0
msg_file_created:   db "File created.", 10, 0
msg_cr_usage:       db "Usage: cr filename.ext [content]", 10, 0
msg_dir_created:    db "Directory created.", 10, 0
msg_mk_usage:       db "Usage: mkdir foldername", 10, 0
msg_apk_list_hdr:   db "Available assembly .img packages:", 10, 0
msg_apk_items:      db "  1. hello    (hello.img)", 10, "  2. calc     (calc.img)", 10, "  3. sysinfo  (sysinfo.img)", 10, 0
msg_pkg_inst:       db "Package installed into /bin.", 10, 0
msg_img_hello_inst: db "Installed /bin/hello.img (run 'hello' or 'hello.img')", 10, 0
msg_img_calc_inst:  db "Installed /bin/calc.img (run 'calc' or 'calc.img')", 10, 0
msg_img_sys_inst:   db "Installed /bin/sysinfo.img (run 'sysinfo' or 'sysinfo.img')", 10, 0
msg_run_hello:      db "[hello.img] Hello from MantisOS assembly image!", 10, 0
msg_run_calc:       db "[calc.img] Assembly Calculator: 7 * 6 = 42", 10, 0
msg_run_sys:        db "[sysinfo.img] CPU: x86-32 Protected Mode | FS: Active", 10, 0
msg_memptr_lbl:     db "Heap pointer @ 0x", 0
msg_asmc_ok:        db "Compiled assembly to /bin/a.img", 10, 0
msg_asmc_usage:     db "Usage: asmc <instruction>", 10, 0
msg_date_pfx:       db "Date/Time (CMOS): ", 0

msg_ff_logo:        db "  /\\_/\\   MantisOS CLI", 10, " ( o.o )  x86-32 Protected", 10, "  > ^ <   FS + APK + AsmC", 10, 0
msg_ff_os:          db "OS: MantisOS CLI | User: ", 0
msg_ff_arch:        db "HeapPtr: 0x", 0

msg_inst_help:      db "Install cmds: lsblk | fdisk | apk install pacap -root | root apk update | ms bootloader / | userp | passwd | refresh | login", 10, 0
msg_shell_help:     db "Shell cmds: ls | cd <dir> | pwd | apk list | apk install <pkg> | root apk update | cr <file> | mkdir <dir> | fastfetch | date | memptr | asmc <op> | clear | logout", 10, 0

sc_map:
    db 0,   27,  '1', '2', '3', '4', '5', '6',  '7', '8', '9', '0', '-', '=', 8,   9
    db 'q', 'w', 'e', 'r', 't', 'y', 'u', 'i',  'o', 'p', '[', ']', 10,  0,   'a', 's'
    db 'd', 'f', 'g', 'h', 'j', 'k', 'l', ';',  39,  '`', 0,   92,  'z', 'x', 'c', 'v'
    db 'b', 'n', 'm', ',', '.', '/', 0,   '*',  0,   ' ', 0,   0,   0,   0,   0,   0