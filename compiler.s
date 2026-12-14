# aelir stage0 compiler (S0) — x86-64 assembly, macOS / Mach-O
# usage: aelirc in.ael out.s
#
# S0 subset: ino/lut functions, params, locals, uma/kun, nge, ngi (transparent),
# buy, assignment, calls, expressions (+ - * / % == != < <= > >= && ||), bal.

.intel_syntax noprefix

.text
.globl _main
_main:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    cmp qword ptr [rbp-8], 3
    jl .usage
    mov rax, qword ptr [rbp-16]
    mov rdi, qword ptr [rax+8]
    call set_maindir
    mov rax, qword ptr [rbp-16]
    mov rdi, qword ptr [rax+8]
    call read_file
    test rax, rax
    jle .ferr
    call do_includes
    mov rax, qword ptr [rip+srclen]
    mov rdx, rax
    lea rdi, [rip+srcbuf]
    mov rsi, rdx
    call load_lines
    mov qword ptr [rip+li], 0
    call scan_defs
    mov qword ptr [rip+li], 0
    lea rdi, [rip+s_header]
    call out_cstr
    call parse_program
    call emit_strings
    call emit_floats
    call emit_arrays
    mov rax, qword ptr [rbp-16]
    mov rdi, qword ptr [rax+16]
    call write_file
    cmp qword ptr [rip+errcnt], 0
    je no_err_exit
    mov edi, 1
    call _exit
no_err_exit:
    xor eax, eax
    leave
    ret
.usage:
    lea rdi, [rip+msg_usage]
    call err_exit
.ferr:
    lea rdi, [rip+msg_err]
    call err_exit

# ---------------- output ----------------
out_char:                       # dil = char
    mov al, dil
    lea rdi, [rip+outbuf]
    add rdi, qword ptr [rip+outpos]
    mov byte ptr [rdi], al
    inc qword ptr [rip+outpos]
    ret

out_str:                        # rdi = ptr, rsi = len
    mov r9, rsi
    mov rcx, r9
    mov rsi, rdi
    lea rdi, [rip+outbuf]
    add rdi, qword ptr [rip+outpos]
    rep movsb
    add qword ptr [rip+outpos], r9
    ret

out_cstr:                       # rdi = asciz
    mov rax, rdi
    xor ecx, ecx
oc_l1:
    cmp byte ptr [rax+rcx], 0
    je oc_l2
    inc ecx
    jmp oc_l1
oc_l2:
    mov rsi, rcx
    jmp out_str

out_num:                        # rdi = value
    mov r8, rdi
    test r8, r8
    jns on_pos
    mov edi, 45
    call out_char
    neg r8
on_pos:
    lea r9, [rip+numbuf+31]
    mov byte ptr [r9], 0
    mov rax, r8
    xor ecx, ecx
on_loop:
    xor edx, edx
    mov r10, 10
    div r10
    add dl, 48
    dec r9
    mov byte ptr [r9], dl
    inc ecx
    test rax, rax
    jnz on_loop
    mov rdi, r9
    mov rsi, rcx
    call out_str
    ret

push_sidx:                      # 保存 le_sidx 到深度栈
    mov rax, qword ptr [rip+ps_d]
    lea rdx, [rip+ps_stk]
    mov rcx, qword ptr [rip+le_sidx]
    mov qword ptr [rdx+rax*8], rcx
    inc qword ptr [rip+ps_d]
    ret
pop_sidx:
    dec qword ptr [rip+ps_d]
    mov rax, qword ptr [rip+ps_d]
    lea rdx, [rip+ps_stk]
    mov rcx, qword ptr [rdx+rax*8]
    mov qword ptr [rip+le_sidx], rcx
    ret

patch_frame:                    # rdi=size rsi=pos -> 右对齐写入 outbuf
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    lea rdx, [rip+outbuf]
    mov rcx, qword ptr [rbp-16]
    mov r8, 9
pfr_sp:
    mov byte ptr [rdx+rcx], 32
    inc rcx
    dec r8
    jnz pfr_sp
    mov rax, qword ptr [rbp-8]
    lea r9, [rip+numbuf+31]
    mov byte ptr [r9], 0
    xor ecx, ecx
pfr_loop:
    xor edx, edx
    mov r10, 10
    div r10
    add dl, 48
    dec r9
    mov byte ptr [r9], dl
    inc ecx
    test rax, rax
    jnz pfr_loop
    lea rdx, [rip+outbuf]
    mov r8, qword ptr [rbp-16]
    add r8, 8
    mov rax, rcx
    sub r8, rax
pfr_copy:
    test rcx, rcx
    jz pfr_done
    mov al, byte ptr [r9]
    mov byte ptr [rdx+r8], al
    inc r9
    inc r8
    dec rcx
    jmp pfr_copy
pfr_done:
    leave
    ret

new_label:
    mov rax, qword ptr [rip+labcnt]
    inc qword ptr [rip+labcnt]
    ret

# ---------------- file io ----------------
# ---- modules: uti "file.ael" textual include ----
set_maindir:                    # rdi=main path -> maindir = dirname + "/"
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov qword ptr [rbp-8], rdi
    mov rsi, rdi
    mov r8, -1
sm_scan:
    mov al, byte ptr [rsi]
    test al, al
    jz sm_found
    cmp al, 47
    jne sm_next
    mov r8, rsi
sm_next:
    inc rsi
    jmp sm_scan
sm_found:
    lea rdx, [rip+maindir]
    mov byte ptr [rdx], 0
    test r8, r8
    js sm_done
    mov rsi, qword ptr [rbp-8]
sm_copy:
    cmp rsi, r8
    ja sm_term
    mov al, byte ptr [rsi]
    mov byte ptr [rdx], al
    inc rsi
    inc rdx
    jmp sm_copy
sm_term:
    mov byte ptr [rdx], 0
sm_done:
    leave
    ret

join_dir:                       # rdi=path -> incpath2 = maindir + path
    lea rsi, [rip+maindir]
    lea rdx, [rip+incpath2]
jd_dir:
    mov al, byte ptr [rsi]
    test al, al
    jz jd_path
    mov byte ptr [rdx], al
    inc rsi
    inc rdx
    jmp jd_dir
jd_path:
    mov al, byte ptr [rdi]
    mov byte ptr [rdx], al
    inc rdi
    inc rdx
    test al, al
    jnz jd_path
    ret

read_inc:                       # rdi=path -> rax=len or -1（循环读到 EOF）
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov rsi, 0
    xor edx, edx
    call _open
    test rax, rax
    js ri_err
    mov qword ptr [rbp-8], rax
    mov qword ptr [rbp-16], 0
ri_loop:
    mov rax, qword ptr [rbp-16]
    cmp rax, 260000
    jae ri_done
    mov edi, dword ptr [rbp-8]
    lea rsi, [rip+incbuf]
    add rsi, rax
    mov rdx, 262000
    sub rdx, rax
    call _read
    test rax, rax
    jle ri_done
    add qword ptr [rbp-16], rax
    jmp ri_loop
ri_done:
    mov rdi, qword ptr [rbp-8]
    call _close
    mov rax, qword ptr [rbp-16]
    leave
    ret
ri_err:
    mov rax, -1
    leave
    ret

file_seen:                      # rdi=path -> rax=1 已包含
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov qword ptr [rbp-8], rdi
    xor r8, r8
fsn_loop:
    cmp r8, qword ptr [rip+nse]
    jae fsn_no
    mov rax, r8
    shl rax, 6
    lea r9, [rip+sntab]
    add r9, rax
    mov rdi, qword ptr [rbp-8]
    xor rcx, rcx
fsn_cmp:
    mov al, byte ptr [rdi+rcx]
    cmp al, byte ptr [r9+rcx]
    jne fsn_next
    test al, al
    jz fsn_yes
    inc rcx
    cmp rcx, 63
    jb fsn_cmp
    jmp fsn_yes
fsn_next:
    inc r8
    jmp fsn_loop
fsn_yes:
    mov eax, 1
    leave
    ret
fsn_no:
    xor eax, eax
    leave
    ret

file_note:                      # rdi=path（截断 63 字节）
    mov rax, qword ptr [rip+nse]
    cmp rax, 32
    jae fn_done
    shl rax, 6
    lea rdx, [rip+sntab]
    add rdx, rax
    xor rcx, rcx
fn_cp:
    mov al, byte ptr [rdi+rcx]
    mov byte ptr [rdx+rcx], al
    test al, al
    jz fn_term
    inc rcx
    cmp rcx, 63
    jb fn_cp
fn_term:
    mov byte ptr [rdx+63], 0
    inc qword ptr [rip+nse]
fn_done:
    ret

copy_out_to_src:                # rdi=len
    mov r8, rdi
    lea rsi, [rip+outbuf2]
    lea rdi, [rip+srcbuf]
    mov rcx, r8
    rep movsb
    ret

do_includes:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp, 56
    mov dword ptr [rbp-48], 0
di_pass:
    mov qword ptr [rip+di_found], 0
    lea rsi, [rip+srcbuf]
    lea rdx, [rip+outbuf2]
    lea r15, [rip+srcbuf]
    add r15, qword ptr [rip+srclen]
    mov r12d, 1
di_scan:
    cmp rsi, r15
    jae di_scan_done
    test r12d, r12d
    jz di_copy
    cmp byte ptr [rsi], 117
    jne di_copy
    cmp byte ptr [rsi+1], 116
    jne di_copy
    cmp byte ptr [rsi+2], 105
    jne di_copy
    cmp byte ptr [rsi+3], 32
    jne di_copy
    cmp byte ptr [rsi+4], 34
    jne di_copy
    lea r11, [rsi+5]
di_q:
    cmp r11, r15
    jae di_copy
    cmp byte ptr [r11], 34
    je di_gotq
    cmp byte ptr [r11], 10
    je di_copy
    inc r11
    jmp di_q
di_gotq:
    mov qword ptr [rbp-56], rdx
    mov qword ptr [rbp-64], r11
    lea r8, [rsi+5]
    mov r9, r11
    sub r9, r8
    lea r13, [rip+incpath]
    xor r14d, r14d
di_pc:
    cmp r14, r9
    jae di_pc_d
    mov al, byte ptr [r8+r14]
    mov byte ptr [r13+r14], al
    inc r14
    jmp di_pc
di_pc_d:
    mov byte ptr [r13+r14], 0
    lea rax, [rip+incpath]
    mov qword ptr [rip+di_curpath], rax
    lea rdi, [rip+incpath]
    call read_inc
    test rax, rax
    jg di_have
    lea rdi, [rip+incpath]
    call join_dir
    lea rax, [rip+incpath2]
    mov qword ptr [rip+di_curpath], rax
    lea rdi, [rip+incpath2]
    call read_inc
    test rax, rax
    jle di_err
di_have:
    mov rbx, rax
    mov rdi, qword ptr [rip+di_curpath]
    call file_seen
    test rax, rax
    jnz di_skipdup
    mov rdi, qword ptr [rip+di_curpath]
    call file_note
    jmp di_copy_go
di_skipdup:
    mov qword ptr [rip+di_found], 1
    mov rdx, qword ptr [rbp-56]
    mov rsi, qword ptr [rbp-64]
    inc rsi
    jmp di_skip
di_copy_go:
    mov rdx, qword ptr [rbp-56]
    lea r13, [rip+incbuf]
    xor r14d, r14d
di_ac:
    cmp r14, rbx
    jae di_ac_d
    mov al, byte ptr [r13+r14]
    mov byte ptr [rdx], al
    inc rdx
    inc r14
    jmp di_ac
di_ac_d:
    mov qword ptr [rip+di_found], 1
    mov qword ptr [rbp-56], rdx
    mov rsi, qword ptr [rbp-64]
    inc rsi
di_skip:
    cmp rsi, r15
    jae di_scan_done
    mov al, byte ptr [rsi]
    inc rsi
    cmp al, 10
    jne di_skip
    mov r12d, 1
    jmp di_scan
di_copy:
    mov al, byte ptr [rsi]
    mov byte ptr [rdx], al
    inc rsi
    inc rdx
    xor ecx, ecx
    cmp al, 10
    sete cl
    mov r12d, ecx
    jmp di_scan
di_scan_done:
    lea rax, [rip+outbuf2]
    mov rcx, rdx
    sub rcx, rax
    mov qword ptr [rip+srclen], rcx
    mov rdi, rcx
    call copy_out_to_src
    cmp qword ptr [rip+di_found], 0
    je di_done
    inc dword ptr [rbp-48]
    cmp dword ptr [rbp-48], 8
    jl di_pass
di_done:
    add rsp, 56
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    leave
    ret
di_err:
    lea rdi, [rip+s_incfmt]
    lea rsi, [rip+s_incerr]
    lea rdx, [rip+incpath]
    xor eax, eax
    call _printf
    mov edi, 1
    call _exit

read_file:                      # rdi=path -> rax=len
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov qword ptr [rbp-8], rdi
    mov rsi, 0
    xor edx, edx
    call _open
    test rax, rax
    js rf_err
    mov qword ptr [rbp-16], rax
    mov edi, eax
    lea rsi, [rip+srcbuf]
    mov edx, 65535
    call _read
    mov qword ptr [rip+srclen], rax
    mov edi, dword ptr [rbp-16]
    call _close
    mov rax, qword ptr [rip+srclen]
    leave
    ret
rf_err:
    lea rdi, [rip+msg_err]
    call err_exit

write_file:                     # rdi=path
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov rsi, 0x601
    mov edx, 438
    call _open
    test rax, rax
    js wf_err
    mov qword ptr [rbp-8], rax
    mov edi, eax
    lea rsi, [rip+outbuf]
    mov edx, dword ptr [rip+outpos]
    call _write
    mov edi, dword ptr [rbp-8]
    call _close
    leave
    ret
wf_err:
    lea rdi, [rip+msg_err]
    call err_exit

err_exit:                       # rdi=msg
    cmp qword ptr [rip+recover_on], 0
    jne err_recover
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov qword ptr [rbp-8], rdi
    xor ecx, ecx
ee_l:
    cmp byte ptr [rdi+rcx], 0
    je ee_d
    inc ecx
    jmp ee_l
ee_d:
    mov edx, ecx
    mov rsi, qword ptr [rbp-8]
    mov edi, 2
    call _write
    mov edi, 2
    call _exit

err_recover:                    # rdi=msg，记录并回到上一条语句之后
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov qword ptr [rbp-8], rdi
er_same:
    mov rdi, qword ptr [rbp-8]
    xor ecx, ecx
er_l:
    cmp byte ptr [rdi+rcx], 0
    je er_d
    inc ecx
    jmp er_l
er_d:
    mov edx, ecx
    mov rsi, qword ptr [rbp-8]
    mov edi, 2
    call _write
    inc qword ptr [rip+errcnt]
    cmp qword ptr [rip+errcnt], 8
    jae er_die
    mov rax, qword ptr [rip+rec_li]
    inc rax
    mov qword ptr [rip+li], rax
    mov qword ptr [rip+recover_on], 0
    mov rsp, qword ptr [rip+rec_rsp]
    mov rbp, qword ptr [rip+rec_rbp]
    jmp qword ptr [rip+rec_jmp]
er_die:
    mov edi, 2
    call _exit

# ---------------- lines ----------------
load_lines:                     # rdi=ptr rsi=len
    push rbx
    push r12
    mov r8, rdi
    mov r9, rsi
    xor r10, r10
    xor r11, r11
ll_loop:
    cmp r10, r9
    jae ll_done
    xor ecx, ecx
ll_skip:
    cmp r10, r9
    jae ll_lstart
    mov al, byte ptr [r8+r10]
    cmp al, 32
    jne ll_lstart
    inc r10
    inc ecx
    jmp ll_skip
ll_lstart:
    mov r12, r10
ll_scan:
    cmp r10, r9
    jae ll_scan_end
    mov al, byte ptr [r8+r10]
    cmp al, 10
    je ll_scan_end
    inc r10
    jmp ll_scan
ll_scan_end:
    mov rbx, r10
    cmp rbx, r12
    jbe ll_store
    mov al, byte ptr [r8+rbx-1]
    cmp al, 13
    jne ll_store
    dec rbx
ll_store:
    mov rax, r11
    imul rax, 24
    lea rdx, [rip+lines]
    add rdx, rax
    mov qword ptr [rdx], r12
    mov rax, rbx
    sub rax, r12
    mov qword ptr [rdx+8], rax
    mov qword ptr [rdx+16], rcx
    inc r11
    cmp r10, r9
    jae ll_loop
    inc r10
    jmp ll_loop
ll_done:
    mov qword ptr [rip+nlines], r11
    pop r12
    pop rbx
    ret

# ---------------- tokens ----------------
set_tp:
    mov rax, qword ptr [rip+li]
    imul rax, 24
    lea rdx, [rip+lines]
    add rdx, rax
    mov rax, qword ptr [rdx]
    lea rcx, [rip+srcbuf]
    add rcx, rax
    mov qword ptr [rip+tp], rcx
    mov rax, qword ptr [rdx+8]
    add rcx, rax
    mov qword ptr [rip+tpend], rcx
    ret

skip_ws:
    mov rdi, qword ptr [rip+tp]
    mov rsi, qword ptr [rip+tpend]
sw_l:
    cmp rdi, rsi
    jae sw_d
    mov al, byte ptr [rdi]
    cmp al, 32
    je sw_s
    cmp al, 9
    je sw_s
    jmp sw_d
sw_s:
    inc rdi
    jmp sw_l
sw_d:
    mov qword ptr [rip+tp], rdi
    ret

peek_ch:
    call skip_ws
    mov rdi, qword ptr [rip+tp]
    cmp rdi, qword ptr [rip+tpend]
    jae pc_z
    movzx eax, byte ptr [rdi]
    ret
pc_z:
    xor eax, eax
    ret

parse_ident:                    # rax=ptr rdx=len
    call skip_ws
    mov rdi, qword ptr [rip+tp]
    mov rsi, rdi
pi_l:
    cmp rdi, qword ptr [rip+tpend]
    jae pi_d
    movzx eax, byte ptr [rdi]
    cmp al, 95
    je pi_ok
    cmp al, 65
    jb pi_dig
    cmp al, 90
    jbe pi_ok
    cmp al, 97
    jb pi_dig
    cmp al, 122
    jbe pi_ok
pi_dig:
    cmp al, 48
    jb pi_d
    cmp al, 57
    ja pi_d
pi_ok:
    inc rdi
    jmp pi_l
pi_d:
    mov qword ptr [rip+tp], rdi
    mov rdx, rdi
    sub rdx, rsi
    mov rax, rsi
    ret

cmp4:                           # rdi=ptr rsi=len rdx=lit4 -> eax
    cmp rsi, 4
    jne c4_no
    mov al, byte ptr [rdi]
    cmp al, byte ptr [rdx]
    jne c4_no
    mov al, byte ptr [rdi+1]
    cmp al, byte ptr [rdx+1]
    jne c4_no
    mov al, byte ptr [rdi+2]
    cmp al, byte ptr [rdx+2]
    jne c4_no
    mov al, byte ptr [rdi+3]
    cmp al, byte ptr [rdx+3]
    jne c4_no
    mov eax, 1
    ret
c4_no:
    xor eax, eax
    ret

cmp3:                           # rdi=ptr rsi=len rdx=lit -> eax
    xor ecx, ecx
cm_l:
    cmp rcx, rsi
    jae cm_eq
    mov al, byte ptr [rdi+rcx]
    cmp al, byte ptr [rdx+rcx]
    jne cm_ne
    inc rcx
    jmp cm_l
cm_eq:
    cmp byte ptr [rdx+rsi], 0
    jne cm_ne
    mov eax, 1
    ret
cm_ne:
    xor eax, eax
    ret

dbg_li:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    and rsp, -16
    lea rdi, [rip+fmt_li]
    mov rsi, qword ptr [rip+li]
    inc rsi
    xor eax, eax
    call _printf
    leave
    ret

expect_char:                    # edi=char
    mov r8d, edi
    call peek_ch
    cmp eax, r8d
    jne ec_err
    mov rdi, qword ptr [rip+tp]
    inc rdi
    mov qword ptr [rip+tp], rdi
    ret
ec_err:
    call dbg_li
    lea rdi, [rip+msg_err]
    call err_exit

skip_blank:
sb_loop:
    mov rax, qword ptr [rip+li]
    cmp rax, qword ptr [rip+nlines]
    jae sb_done
    mov rcx, rax
    imul rcx, 24
    lea rdx, [rip+lines]
    add rdx, rcx
    mov rcx, qword ptr [rdx+8]
    test rcx, rcx
    jz sb_next
    mov rcx, qword ptr [rdx]
    lea rsi, [rip+srcbuf]
    cmp byte ptr [rsi+rcx], 35
    jne sb_done
sb_next:
    inc qword ptr [rip+li]
    jmp sb_loop
sb_done:
    ret

# ---------------- locals ----------------
register_local:                 # rdi=ptr rsi=len -> rax=offset
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    mov rdx, qword ptr [rip+nsym]
    mov rcx, rdx
    imul rcx, 8
    lea r8, [rip+locnames]
    mov [r8+rcx], rdi
    lea r8, [rip+loclens]
    mov [r8+rcx], rsi
    lea r8, [rip+locoffs]
    mov rax, rdx
    inc rax
    shl rax, 3
    mov [r8+rcx], rax
    lea r8, [rip+lockind]
    mov qword ptr [r8+rcx], 0
    lea r8, [rip+locarr]
    mov [r8+rcx], rax
    lea r8, [rip+locw]
    mov r9, qword ptr [rip+regw]
    mov [r8+rcx], r9
    inc qword ptr [rip+nsym]
    leave
    ret

lookup_local:                   # rdi=ptr rsi=len -> rax=offset or 0
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    xor ecx, ecx
lu_loop:
    mov rax, qword ptr [rip+nloc]
    cmp rcx, rax
    jae lu_nf
    mov rdx, rcx
    imul rdx, 8
    lea r8, [rip+loclens]
    mov rax, qword ptr [r8+rdx]
    cmp rax, qword ptr [rbp-16]
    jne lu_next
    lea r8, [rip+locnames]
    mov r8, qword ptr [r8+rdx]
    xor r9, r9
lu_bl:
    mov rax, qword ptr [rbp-16]
    cmp r9, rax
    jae lu_found
    mov al, byte ptr [r8+r9]
    mov rdx, qword ptr [rbp-8]
    cmp al, byte ptr [rdx+r9]
    jne lu_next
    inc r9
    jmp lu_bl
lu_found:
    lea r8, [rip+locoffs]
    mov rax, qword ptr [r8+rcx*8]
    leave
    ret
lu_next:
    inc rcx
    jmp lu_loop
lu_nf:
    xor eax, eax
    leave
    ret

# ---------------- symbols (kind: 0 scalar, 1 array) ----------------
register_sym:                   # rdi=ptr rsi=len rdx=kind rcx=aux r8=sidx -> rax=aux
    push rbp
    mov rbp, rsp
    sub rsp, 48
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    mov qword ptr [rbp-24], rdx
    mov qword ptr [rbp-32], rcx
    mov qword ptr [rbp-40], r8
    mov r8, qword ptr [rip+nsym]
    mov r9, r8
    imul r9, 8
    lea rax, [rip+locnames]
    mov qword ptr [rax+r9], rdi
    lea rax, [rip+loclens]
    mov qword ptr [rax+r9], rsi
    lea rax, [rip+lockind]
    mov qword ptr [rax+r9], rdx
    lea rax, [rip+locarr]
    mov qword ptr [rax+r9], rcx
    lea rax, [rip+locsidx]
    mov r8, qword ptr [rbp-40]
    mov qword ptr [rax+r9], r8
    lea rax, [rip+locoffs]
    mov qword ptr [rax+r9], rcx
    lea rax, [rip+locw]
    mov rdx, qword ptr [rip+regw]
    mov qword ptr [rax+r9], rdx
    inc qword ptr [rip+nsym]
    mov rax, qword ptr [rbp-32]
    leave
    ret

lookup_entry:                   # rdi=ptr rsi=len -> rax=aux, rdx=kind (0=none)
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    xor ecx, ecx
le_loop:
    mov rax, qword ptr [rip+nsym]
    cmp rcx, rax
    jae le_nf
    mov rdx, rcx
    imul rdx, 8
    lea r8, [rip+loclens]
    mov rax, qword ptr [r8+rdx]
    cmp rax, qword ptr [rbp-16]
    jne le_next
    lea r8, [rip+locnames]
    mov r8, qword ptr [r8+rdx]
    xor r9, r9
le_bl:
    cmp r9, qword ptr [rbp-16]
    jae le_found
    mov al, byte ptr [r8+r9]
    mov rdx, qword ptr [rbp-8]
    cmp al, byte ptr [rdx+r9]
    jne le_next
    inc r9
    jmp le_bl
le_found:
    lea r8, [rip+locoffs]
    mov rax, qword ptr [r8+rcx*8]
    lea r8, [rip+lockind]
    mov rdx, qword ptr [r8+rcx*8]
    mov qword ptr [rip+le_idx], rcx
    lea r8, [rip+locsidx]
    mov r9, qword ptr [r8+rcx*8]
    mov qword ptr [rip+le_sidx], r9
    lea r8, [rip+locw]
    mov r9, qword ptr [r8+rcx*8]
    mov qword ptr [rip+le_width], r9
    mov qword ptr [rip+le_stride], 0
    cmp rdx, 2
    jb le_have
    cmp rdx, 4
    ja le_have
    lea r8, [rip+stsize]
    mov r9, qword ptr [r8+r9*8]
    mov qword ptr [rip+le_stride], r9
le_have:
    leave
    ret
le_next:
    inc rcx
    jmp le_loop
le_nf:
    xor r9, r9
lg_loop:
    cmp r9, qword ptr [rip+gn]
    jae lg_no
    mov rdx, r9
    imul rdx, 8
    lea r8, [rip+glens]
    mov rax, qword ptr [r8+rdx]
    cmp rax, qword ptr [rbp-16]
    jne lg_next
    lea r8, [rip+gnames]
    mov r10, qword ptr [r8+rdx]
    xor rcx, rcx
lg_bl:
    cmp rcx, qword ptr [rbp-16]
    jae lg_yes
    mov al, byte ptr [r10+rcx]
    mov rdx, qword ptr [rbp-8]
    cmp al, byte ptr [rdx+rcx]
    jne lg_next
    inc rcx
    jmp lg_bl
lg_yes:
    lea r8, [rip+garr]
    mov rax, qword ptr [r8+r9*8]
    lea r8, [rip+gk]
    mov rdx, qword ptr [r8+r9*8]
    mov qword ptr [rip+le_stride], 0
    mov qword ptr [rip+le_sidx], 0
    mov qword ptr [rip+le_width], 0
    cmp rdx, 6
    jne lg_ret
    lea r8, [rip+gstride]
    mov rcx, qword ptr [r8+r9*8]
    mov qword ptr [rip+le_stride], rcx
    lea r8, [rip+gsidx]
    mov rcx, qword ptr [r8+r9*8]
    mov qword ptr [rip+le_sidx], rcx
lg_ret:
    leave
    ret
lg_next:
    inc r9
    jmp lg_loop
lg_no:
    xor eax, eax
    mov rdx, -1
    leave
    ret

# ---------------- expressions ----------------
expr:
    jmp or_expr

or_expr:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    call and_expr
oe_loop:
    call peek_ch
    cmp eax, 124
    jne oe_done
    mov rdi, qword ptr [rip+tp]
    cmp byte ptr [rdi+1], 124
    jne oe_done
    add qword ptr [rip+tp], 2
    call new_label
    mov dword ptr [rbp-4], eax
    lea rdi, [rip+s_cmp0]
    call out_cstr
    lea rdi, [rip+s_jne]
    call out_cstr
    lea rdi, [rip+s_LLtrue]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    call and_expr
    lea rdi, [rip+s_cmp0]
    call out_cstr
    lea rdi, [rip+s_jne]
    call out_cstr
    lea rdi, [rip+s_LLtrue]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_xor_rax]
    call out_cstr
    lea rdi, [rip+s_jmp]
    call out_cstr
    lea rdi, [rip+s_LLend]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_LLtrue]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    lea rdi, [rip+s_mov_rax1]
    call out_cstr
    lea rdi, [rip+s_LLend]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    jmp oe_loop
oe_done:
    leave
    ret

and_expr:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    call cmp_expr
ae_loop:
    call peek_ch
    cmp eax, 38
    jne ae_done
    mov rdi, qword ptr [rip+tp]
    cmp byte ptr [rdi+1], 38
    jne ae_done
    add qword ptr [rip+tp], 2
    call new_label
    mov dword ptr [rbp-4], eax
    lea rdi, [rip+s_cmp0]
    call out_cstr
    lea rdi, [rip+s_je]
    call out_cstr
    lea rdi, [rip+s_LLfalse]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    call cmp_expr
    lea rdi, [rip+s_cmp0]
    call out_cstr
    lea rdi, [rip+s_je]
    call out_cstr
    lea rdi, [rip+s_LLfalse]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_mov_rax1]
    call out_cstr
    lea rdi, [rip+s_jmp]
    call out_cstr
    lea rdi, [rip+s_LLend]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_LLfalse]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    lea rdi, [rip+s_xor_rax]
    call out_cstr
    lea rdi, [rip+s_LLend]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    jmp ae_loop
ae_done:
    leave
    ret

cmp_expr:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    call add_expr
ce_loop:
    call peek_ch
    cmp eax, 60
    je ce_lt
    cmp eax, 62
    je ce_gt
    cmp eax, 61
    je ce_eq
    cmp eax, 33
    je ce_ne
    jmp ce_done
ce_lt:
    mov rdi, qword ptr [rip+tp]
    cmp byte ptr [rdi+1], 61
    jne ce_lt1
    add qword ptr [rip+tp], 2
    mov dword ptr [rbp-8], 1
    jmp ce_ops
ce_lt1:
    inc qword ptr [rip+tp]
    mov dword ptr [rbp-8], 0
    jmp ce_ops
ce_gt:
    mov rdi, qword ptr [rip+tp]
    cmp byte ptr [rdi+1], 61
    jne ce_gt1
    add qword ptr [rip+tp], 2
    mov dword ptr [rbp-8], 3
    jmp ce_ops
ce_gt1:
    inc qword ptr [rip+tp]
    mov dword ptr [rbp-8], 2
    jmp ce_ops
ce_eq:
    mov rdi, qword ptr [rip+tp]
    cmp byte ptr [rdi+1], 61
    jne ce_done
    add qword ptr [rip+tp], 2
    mov dword ptr [rbp-8], 4
    jmp ce_ops
ce_ne:
    mov rdi, qword ptr [rip+tp]
    cmp byte ptr [rdi+1], 61
    jne ce_done
    add qword ptr [rip+tp], 2
    mov dword ptr [rbp-8], 5
    jmp ce_ops
ce_ops:
    mov rax, qword ptr [rip+exfp]
    mov qword ptr [rbp-16], rax
    lea rdi, [rip+s_push_rax]
    call out_cstr
    inc qword ptr [rip+depth]
    call add_expr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    mov rax, qword ptr [rip+exfp]
    or rax, qword ptr [rbp-16]
    mov qword ptr [rip+exfp], rax
    test rax, rax
    jnz ce_fp
    lea rdi, [rip+s_cmp_rcx_rax]
    call out_cstr
    mov eax, dword ptr [rbp-8]
    lea rdx, [rip+setcc_tab]
    mov rdi, qword ptr [rdx+rax*8]
    call out_cstr
    jmp ce_loop
ce_fp:
    lea rdi, [rip+s_movrsi_rax]
    call out_cstr
    lea rdi, [rip+s_movrdi_rcx]
    call out_cstr
    mov eax, dword ptr [rbp-8]
    lea rdx, [rip+fcmp_tab]
    mov rdi, qword ptr [rdx+rax*8]
    call out_cstr
    jmp ce_loop
ce_done:
    leave
    ret

add_expr:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    call mul_expr
pe_loop:
    call peek_ch
    cmp eax, 43
    je pe_plus
    cmp eax, 45
    je pe_minus
    jmp pe_done
pe_plus:
    inc qword ptr [rip+tp]
    mov dword ptr [rbp-8], 1
    jmp pe_ops
pe_minus:
    inc qword ptr [rip+tp]
    mov dword ptr [rbp-8], 2
    jmp pe_ops
pe_ops:
    mov rax, qword ptr [rip+exfp]
    mov qword ptr [rbp-16], rax
    lea rdi, [rip+s_push_rax]
    call out_cstr
    inc qword ptr [rip+depth]
    call mul_expr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    mov rax, qword ptr [rip+exfp]
    or rax, qword ptr [rbp-16]
    mov qword ptr [rip+exfp], rax
    test rax, rax
    jnz pe_fp
    mov eax, dword ptr [rbp-8]
    cmp eax, 1
    jne pe_sub
    lea rdi, [rip+s_add_rax_rcx]
    call out_cstr
    jmp pe_loop
pe_sub:
    lea rdi, [rip+s_sub_rcx_rax]
    call out_cstr
    jmp pe_loop
pe_fp:
    lea rdi, [rip+s_movrsi_rax]
    call out_cstr
    lea rdi, [rip+s_movrdi_rcx]
    call out_cstr
    mov eax, dword ptr [rbp-8]
    cmp eax, 1
    jne pe_fp_sub
    lea rdi, [rip+s_call_fadd]
    call out_cstr
    jmp pe_loop
pe_fp_sub:
    lea rdi, [rip+s_call_fsub]
    call out_cstr
    jmp pe_loop
pe_done:
    leave
    ret

mul_expr:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    call unary
me_loop:
    call peek_ch
    cmp eax, 42
    je me_star
    cmp eax, 47
    je me_slash
    cmp eax, 37
    je me_pct
    jmp me_done
me_star:
    inc qword ptr [rip+tp]
    mov dword ptr [rbp-8], 1
    jmp me_ops
me_slash:
    inc qword ptr [rip+tp]
    mov dword ptr [rbp-8], 2
    jmp me_ops
me_pct:
    inc qword ptr [rip+tp]
    mov dword ptr [rbp-8], 3
    jmp me_ops
me_ops:
    mov rax, qword ptr [rip+exfp]
    mov qword ptr [rbp-16], rax
    lea rdi, [rip+s_push_rax]
    call out_cstr
    inc qword ptr [rip+depth]
    call unary
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    mov rax, qword ptr [rip+exfp]
    or rax, qword ptr [rbp-16]
    mov qword ptr [rip+exfp], rax
    test rax, rax
    jnz me_fp
    mov eax, dword ptr [rbp-8]
    cmp eax, 1
    jne me_n1
    lea rdi, [rip+s_imul]
    call out_cstr
    jmp me_loop
me_n1:
    cmp eax, 2
    jne me_n2
    lea rdi, [rip+s_idiv]
    call out_cstr
    jmp me_loop
me_n2:
    lea rdi, [rip+s_imod]
    call out_cstr
    jmp me_loop
me_fp:
    lea rdi, [rip+s_movrsi_rax]
    call out_cstr
    lea rdi, [rip+s_movrdi_rcx]
    call out_cstr
    mov eax, dword ptr [rbp-8]
    cmp eax, 1
    jne me_fp_n1
    lea rdi, [rip+s_call_fmul]
    call out_cstr
    jmp me_loop
me_fp_n1:
    lea rdi, [rip+s_call_fdiv]
    call out_cstr
    jmp me_loop
me_done:
    leave
    ret

unary:
    push rbp
    mov rbp, rsp
    sub rsp, 64
    call peek_ch
    cmp eax, 45
    jne un_not
    inc qword ptr [rip+tp]
    call unary
    cmp qword ptr [rip+exfp], 0
    je un_neg_int
    lea rdi, [rip+s_call_fneg]
    call out_cstr
    leave
    ret
un_neg_int:
    lea rdi, [rip+s_neg]
    call out_cstr
    leave
    ret
un_not:
    cmp eax, 33
    jne un_plain
    inc qword ptr [rip+tp]
    call unary
    lea rdi, [rip+s_not]
    call out_cstr
    leave
    ret
un_plain:
    call peek_ch
    cmp eax, 42
    je un_deref
    cmp eax, 38
    je un_addr
    call primary
    leave
    ret
un_deref:
    cmp qword ptr [rip+ngidepth], 0
    je un_derr
    inc qword ptr [rip+tp]
    call unary
    lea rdi, [rip+s_movld]
    call out_cstr
    leave
    ret
un_addr:
    inc qword ptr [rip+tp]
    call parse_ident
    mov qword ptr [rbp-8], rax
    mov qword ptr [rbp-16], rdx
    mov rdi, rax
    mov rsi, rdx
    call lookup_entry
    mov qword ptr [rbp-32], rdx
    mov qword ptr [rbp-24], rax
    mov rdi, rax
    mov rsi, rdx
    call skip_ws
    mov rdi, qword ptr [rip+tp]
    cmp rdi, qword ptr [rip+tpend]
    jae un_addr_noidx
    movzx eax, byte ptr [rdi]
    cmp al, 91
    jne un_addr_noidx
    call skip_ws
    inc qword ptr [rip+tp]
    mov rax, qword ptr [rip+le_stride]
    mov qword ptr [rbp-40], rax
    call expr
    mov edi, 93
    call expect_char
    mov rdx, qword ptr [rbp-32]
    cmp rdx, 10
    je un_idx_larr2
    cmp rdx, 5
    je un_idx_byte
    cmp rdx, 4
    je un_idx_larr
    cmp rdx, 6
    je un_idx_garr
    mov edx, 1
    jmp un_idx_garr
un_idx_larr2:
    lea rdi, [rip+s_imulrax]
    call out_cstr
    lea rdi, [rip+s_const8]
    call out_cstr
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_addrax]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_movrcx]
    call out_cstr
    lea rdi, [rip+s_learbp]
    call out_cstr
    leave
    ret
un_idx_byte:
    lea rdi, [rip+s_subrax]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_learbpax]
    call out_cstr
    leave
    ret
un_idx_larr:
    lea rdi, [rip+s_imulrax]
    call out_cstr
    mov rdi, qword ptr [rbp-40]
    shl rdi, 3
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_addrax]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_movrcx]
    call out_cstr
    lea rdi, [rip+s_learbp]
    call out_cstr
    leave
    ret
un_idx_garr:
    # rdx 决定步长: 1 = 标量数组(8字节), 6 = 结构体数组
    cmp rdx, 1
    jne un_idx_garr_st
    lea rdi, [rip+s_lealarrck]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    lea rdi, [rip+s_lea8]
    call out_cstr
    leave
    ret
un_idx_garr_st:
    lea rdi, [rip+s_imulrax]
    call out_cstr
    mov rdi, qword ptr [rbp-40]
    shl rdi, 3
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_lealarrck]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_plus]
    call out_cstr
    mov rcx, qword ptr [rbp-24]
    lea r8, [rip+arrsizes]
    mov rdi, qword ptr [r8+rcx*8]
    sub rdi, 8
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    lea rdi, [rip+s_subrcx_rax]
    call out_cstr
    lea rdi, [rip+s_movrcx_rax]
    call out_cstr
    leave
    ret
un_addr_noidx:
    mov rdx, qword ptr [rbp-32]
    mov rax, qword ptr [rbp-24]
    cmp rdx, 1
    je un_addr_arr
    cmp rdx, 2
    je un_addr_struct
    cmp rdx, 5
    je un_addr_struct
    cmp rdx, -1
    je un_aerr
    mov qword ptr [rbp-24], rax
    lea rdi, [rip+s_loada]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    leave
    ret
un_addr_struct:
    mov qword ptr [rbp-24], rax
    lea rdi, [rip+s_loada]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    leave
    ret
un_addr_arr:
    mov qword ptr [rbp-24], rax
    lea rdi, [rip+s_Larr]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    leave
    ret
un_derr:
    call dbg_li
    lea rdi, [rip+msg_deref]
    call err_exit
un_aerr:
    call dbg_li
    lea rdi, [rip+msg_err]
    call err_exit

parse_number:
    call skip_ws
    mov rdi, qword ptr [rip+tp]
    xor rax, rax
pn_l:
    cmp rdi, qword ptr [rip+tpend]
    jae pn_d
    movzx ecx, byte ptr [rdi]
    cmp ecx, 48
    jb pn_d
    cmp ecx, 57
    ja pn_d
    imul rax, rax, 10
    sub ecx, 48
    add rax, rcx
    inc rdi
    jmp pn_l
pn_d:
    mov qword ptr [rip+tp], rdi
    ret

primary:
    push rbp
    mov rbp, rsp
    sub rsp, 64
    call peek_ch
    cmp eax, 40
    je pr_paren
    cmp eax, 34
    je pr_str
    cmp eax, 48
    jb pr_ident
    cmp eax, 57
    ja pr_ident
    call skip_ws
    mov rdi, qword ptr [rip+tp]
    movzx eax, byte ptr [rdi]
    cmp al, 48
    jb pr_ident_num
    cmp al, 57
    ja pr_ident_num
    mov rcx, rdi
    xor r8, r8
pr_flt_scan:
    movzx eax, byte ptr [rcx]
    cmp al, 46
    je pr_flt_dot
    cmp al, 101
    je pr_flt_exp
    cmp al, 69
    je pr_flt_exp
    cmp al, 48
    jb pr_ident_num
    cmp al, 57
    ja pr_ident_num
    inc rcx
    jmp pr_flt_scan
pr_flt_exp:
    inc rcx
    movzx eax, byte ptr [rcx]
    cmp al, 43
    je pr_flt_exps
    cmp al, 45
    je pr_flt_exps
    jmp pr_flt_expd
pr_flt_exps:
    inc rcx
pr_flt_expd:
    movzx eax, byte ptr [rcx]
    cmp al, 48
    jb pr_ident_num
    cmp al, 57
    ja pr_ident_num
    jmp pr_flt_dot2
pr_flt_dot2:
    call pr_floatlit
    leave
    ret
pr_flt_dot:
    movzx eax, byte ptr [rcx+1]
    cmp al, 48
    jb pr_ident_num
    cmp al, 57
    ja pr_ident_num
    call pr_floatlit
    leave
    ret
pr_ident_num:
    mov qword ptr [rip+exfp], 0
    call parse_number
    mov qword ptr [rbp-8], rax
    lea rdi, [rip+s_movrax]
    call out_cstr
    mov rdi, qword ptr [rbp-8]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    leave
    ret
pr_floatlit:                    # 读入 数字.数字 文本 -> .LfN
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov rax, qword ptr [rip+fltcnt]
    mov qword ptr [rbp-8], rax
    mov rcx, rax
    imul rcx, 40
    lea rdi, [rip+fltdata]
    add rdi, rcx
    mov rdx, qword ptr [rip+tp]
    xor r9, r9
pfl_copy:
    mov al, byte ptr [rdx]
    cmp r9, 39
    jae pfl_term
    cmp al, 48
    jb pfl_chk
    cmp al, 57
    jbe pfl_st
pfl_chk:
    cmp al, 46
    je pfl_st
    cmp al, 101
    je pfl_st
    cmp al, 69
    je pfl_st
    cmp al, 43
    je pfl_st
    cmp al, 45
    jne pfl_term
pfl_st:
    mov byte ptr [rdi+r9], al
    inc r9
    inc rdx
    jmp pfl_copy
pfl_term:
    mov byte ptr [rdi+r9], 0
    inc qword ptr [rip+fltcnt]
    mov qword ptr [rip+tp], rdx
    lea rdi, [rip+s_movflt]
    call out_cstr
    mov rdi, qword ptr [rbp-8]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    mov qword ptr [rip+exfp], 1
    leave
    ret

pr_paren:
    inc qword ptr [rip+tp]
    call expr
    mov qword ptr [rbp-24], rax
    call parse_ident
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [rip+w_nje]
    call cmp3
    test eax, eax
    jz pr_paren_close
    call parse_ident
pr_stars:
    call peek_ch
    cmp eax, 42
    jne pr_paren_close
    inc qword ptr [rip+tp]
    jmp pr_stars
pr_paren_close:
    mov edi, 41
    call expect_char
    mov rax, qword ptr [rbp-24]
    leave
    ret
pr_str:
    inc qword ptr [rip+tp]
    mov rax, qword ptr [rip+zl_strpos]
    mov qword ptr [rbp-32], rax
pr_sloop:
    mov rdi, qword ptr [rip+tp]
    cmp rdi, qword ptr [rip+tpend]
    jae pr_serr
    movzx eax, byte ptr [rdi]
    cmp al, 34
    je pr_send
    cmp al, 92
    je pr_sesc
    inc qword ptr [rip+tp]
    mov rcx, qword ptr [rip+zl_strpos]
    lea rdx, [rip+zl_strdata]
    mov byte ptr [rdx+rcx], al
    inc qword ptr [rip+zl_strpos]
    jmp pr_sloop
pr_sesc:
    inc qword ptr [rip+tp]
    mov rdi, qword ptr [rip+tp]
    cmp rdi, qword ptr [rip+tpend]
    jae pr_serr
    movzx eax, byte ptr [rdi]
    inc qword ptr [rip+tp]
    cmp al, 110
    jne pr_esc_t
    mov al, 10
    jmp pr_esc_put
pr_esc_t:
    cmp al, 116
    jne pr_esc_u
    mov al, 9
    jmp pr_esc_put
pr_esc_u:
    cmp al, 117
    je pr_su
    jmp pr_esc_put
pr_su:
    xor r8, r8
    mov r9d, 4
pr_su_loop:
    mov rdi, qword ptr [rip+tp]
    cmp rdi, qword ptr [rip+tpend]
    jae pr_serr
    movzx eax, byte ptr [rdi]
    inc qword ptr [rip+tp]
    shl r8, 4
    cmp al, 57
    jbe pr_su_dig
    cmp al, 70
    jbe pr_su_up
    sub al, 87
    jmp pr_su_add
pr_su_up:
    sub al, 55
    jmp pr_su_add
pr_su_dig:
    sub al, 48
pr_su_add:
    movzx rax, al
    add r8, rax
    dec r9d
    jnz pr_su_loop
    mov rcx, qword ptr [rip+zl_strpos]
    lea rdx, [rip+zl_strdata]
    cmp r8, 128
    jb pr_su_1
    cmp r8, 2048
    jb pr_su_2
    mov rax, r8
    shr rax, 12
    or al, 0xE0
    mov byte ptr [rdx+rcx], al
    inc rcx
    mov rax, r8
    shr rax, 6
    and al, 63
    or al, 0x80
    mov byte ptr [rdx+rcx], al
    inc rcx
    mov rax, r8
    and al, 63
    or al, 0x80
    mov byte ptr [rdx+rcx], al
    inc rcx
    jmp pr_su_done
pr_su_1:
    mov rax, r8
    mov byte ptr [rdx+rcx], al
    inc rcx
    jmp pr_su_done
pr_su_2:
    mov rax, r8
    shr rax, 6
    or al, 0xC0
    mov byte ptr [rdx+rcx], al
    inc rcx
    mov rax, r8
    and al, 63
    or al, 0x80
    mov byte ptr [rdx+rcx], al
    inc rcx
pr_su_done:
    mov qword ptr [rip+zl_strpos], rcx
    jmp pr_sloop
pr_esc_put:
    mov rcx, qword ptr [rip+zl_strpos]
    lea rdx, [rip+zl_strdata]
    mov byte ptr [rdx+rcx], al
    inc qword ptr [rip+zl_strpos]
    jmp pr_sloop
pr_send:
    inc qword ptr [rip+tp]
    mov rax, qword ptr [rip+zl_strpos]
    sub rax, qword ptr [rbp-32]
    mov rcx, qword ptr [rip+zl_nstr]
    mov qword ptr [rbp-40], rcx
    lea rdx, [rip+zl_stroffs]
    mov r8, qword ptr [rbp-32]
    mov qword ptr [rdx+rcx*8], r8
    lea rdx, [rip+zl_strlen]
    mov qword ptr [rdx+rcx*8], rax
    inc qword ptr [rip+zl_nstr]
    lea rdi, [rip+s_leastr]
    call out_cstr
    mov rdi, qword ptr [rbp-40]
    call out_num
    lea rdi, [rip+s_rbracket_nl]
    call out_cstr
    leave
    ret
pr_serr:
    call dbg_li
    lea rdi, [rip+msg_err]
    call err_exit
pr_ident:
    call parse_ident
    mov qword ptr [rbp-8], rax     # name ptr
    mov qword ptr [rbp-16], rdx    # name len
    mov rdi, rax
    mov rsi, rdx
    call find_const
    test rdx, rdx
    jz pr_ident_cont
    mov qword ptr [rbp-24], rax
    lea rdi, [rip+s_movrax]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    mov qword ptr [rip+exfp], 0
    leave
    ret
pr_ident_cont:
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_mag]
    call cmp3
    test eax, eax
    jz pr_mag_skip
    call skip_ws
    mov edi, 40
    call expect_char
    call skip_ws
    call parse_ident
    mov qword ptr [rbp-32], rax
    mov qword ptr [rbp-40], rdx
    mov qword ptr [rbp-48], 0
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [rip+w_ino]
    call cmp3
    test eax, eax
    jz pm_fus
    mov qword ptr [rbp-48], 4
    jmp pm_done
pm_fus:
    mov rdi, qword ptr [rbp-32]
    mov rsi, qword ptr [rbp-40]
    lea rdx, [rip+w_fus]
    call cmp3
    test eax, eax
    jz pm_ude
    mov qword ptr [rbp-48], 2
    jmp pm_done
pm_ude:
    mov rdi, qword ptr [rbp-32]
    mov rsi, qword ptr [rbp-40]
    lea rdx, [rip+w_ude]
    call cmp3
    test eax, eax
    jz pm_uhl
    mov qword ptr [rbp-48], 8
    jmp pm_done
pm_uhl:
    mov rdi, qword ptr [rbp-32]
    mov rsi, qword ptr [rbp-40]
    lea rdx, [rip+w_uhl]
    call cmp3
    test eax, eax
    jz pm_nta
    mov qword ptr [rbp-48], 1
    jmp pm_done
pm_nta:
    mov rdi, qword ptr [rbp-32]
    mov rsi, qword ptr [rbp-40]
    lea rdx, [rip+w_nta]
    call cmp3
    test eax, eax
    jz pm_var
    mov qword ptr [rbp-48], 8
    jmp pm_done
pm_var:
    mov rdi, qword ptr [rbp-32]
    mov rsi, qword ptr [rbp-40]
    call lookup_entry
    cmp rdx, 2
    je pm_struct
    cmp rdx, 4
    je pm_struct
    mov rax, qword ptr [rip+le_width]
    cmp rax, 1
    je pm_w4
    cmp rax, 2
    je pm_w2
    mov qword ptr [rbp-48], 8
    jmp pm_done
pm_w4:
    mov qword ptr [rbp-48], 4
    jmp pm_done
pm_w2:
    mov qword ptr [rbp-48], 2
    jmp pm_done
pm_struct:
    mov rax, qword ptr [rip+le_sidx]
    lea r8, [rip+stsize]
    mov rax, qword ptr [r8+rax*8]
    shl rax, 3
    mov qword ptr [rbp-48], rax
pm_done:
    mov edi, 41
    call expect_char
    lea rdi, [rip+s_movrax]
    call out_cstr
    mov rdi, qword ptr [rbp-48]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    mov qword ptr [rip+exfp], 0
    leave
    ret
pr_mag_skip:
    call skip_ws
    mov rdi, qword ptr [rip+tp]
    cmp byte ptr [rdi], 40
    je pr_call
    cmp byte ptr [rdi], 91
    je pr_index
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call lookup_entry
    mov qword ptr [rbp-40], rdx
    cmp rdx, 2
    je pr_maybe_member
    cmp rdx, 3
    je pr_maybe_member
    cmp rdx, 1
    je pr_var_arr
    cmp rdx, -1
    je pr_err
    mov qword ptr [rbp-24], rax
    mov rax, qword ptr [rip+le_width]
    cmp rax, 1
    je pr_id_i32
    cmp rax, 2
    je pr_id_i16
    lea rdi, [rip+s_load]
    jmp pr_id_emit
pr_id_i32:
    lea rdi, [rip+s_load32]
    jmp pr_id_emit
pr_id_i16:
    lea rdi, [rip+s_load16]
pr_id_emit:
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    mov qword ptr [rip+exfp], 0
    cmp qword ptr [rbp-40], 9
    jne pr_id_done
    mov qword ptr [rip+exfp], 1
pr_id_done:
    leave
    ret
pr_maybe_member:
    mov qword ptr [rbp-24], rax
    mov qword ptr [rbp-32], rdx
    call skip_ws
    mov rdi, qword ptr [rip+tp]
    cmp rdi, qword ptr [rip+tpend]
    jae pr_maybe_plain
    cmp byte ptr [rdi], 46
    jne pr_maybe_plain
    mov rax, qword ptr [rbp-24]
    mov rdx, qword ptr [rbp-32]
    jmp pr_member
pr_maybe_plain:
    mov qword ptr [rip+exfp], 0
    mov rax, qword ptr [rbp-24]
    mov qword ptr [rbp-32], rax
    mov rax, qword ptr [rip+le_width]
    cmp rax, 1
    je pr_mp_i32
    cmp rax, 2
    je pr_mp_i16
    lea rdi, [rip+s_load]
    jmp pr_mp_emit
pr_mp_i32:
    lea rdi, [rip+s_load32]
    jmp pr_mp_emit
pr_mp_i16:
    lea rdi, [rip+s_load16]
pr_mp_emit:
    call out_cstr
    mov rdi, qword ptr [rbp-32]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    leave
    ret
pr_var_arr:
    mov qword ptr [rip+exfp], 0
    mov qword ptr [rbp-24], rax
    lea rdi, [rip+s_Larr]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    leave
    ret
pr_index:
    inc qword ptr [rip+tp]
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call lookup_entry
    cmp rdx, 6
    je pr_idx_garr
    cmp rdx, 5
    je pr_idx_byte
    cmp rdx, 10
    je pr_idx_larr
    cmp rdx, 3
    je pr_idx_ptr
    cmp rdx, 4
    je pr_idx_struct
    cmp rdx, 1
    je pr_idx_arr
    cmp rdx, -1
    je pr_err
    mov qword ptr [rbp-24], rax
    lea rdi, [rip+s_load]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    jmp pr_idx_base
pr_idx_larr:
    mov qword ptr [rbp-24], rax
    call expr
    lea rdi, [rip+s_imulrax]
    call out_cstr
    lea rdi, [rip+s_const8]
    call out_cstr
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_addrax]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_movrcx]
    call out_cstr
    lea rdi, [rip+s_ldrcx]
    call out_cstr
    mov edi, 93
    call expect_char
    leave
    ret
pr_idx_ptr:
    mov qword ptr [rbp-24], rax
    call push_sidx
    mov rax, qword ptr [rip+le_stride]
    shl rax, 3
    mov qword ptr [rbp-32], rax
    lea rdi, [rip+s_load]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    lea rdi, [rip+s_push_rax]
    call out_cstr
    inc qword ptr [rip+depth]
    call expr
    lea rdi, [rip+s_imulrax]
    call out_cstr
    mov rdi, qword ptr [rbp-32]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    lea rdi, [rip+s_subrcx_rax]
    call out_cstr
    call pop_sidx
    mov edi, 93
    call expect_char
    mov edi, 46
    call expect_char
    call parse_ident
    mov qword ptr [rbp-56], rax
    mov qword ptr [rbp-64], rdx
    mov rdi, qword ptr [rip+le_sidx]
    mov rsi, qword ptr [rbp-56]
    mov rdx, qword ptr [rbp-64]
    call find_field
    cmp rax, -1
    je pr_err
    mov qword ptr [rbp-40], rax
    lea rdi, [rip+s_ldstroff]
    call out_cstr
    mov rdi, qword ptr [rbp-40]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    leave
    ret
pr_idx_garr:
    mov qword ptr [rbp-24], rax
    call push_sidx
    mov rax, qword ptr [rip+le_stride]
    shl rax, 3
    mov qword ptr [rbp-32], rax
    call expr
    call pop_sidx
    lea rdi, [rip+s_imulrax]
    call out_cstr
    mov rdi, qword ptr [rbp-32]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_lealarrck]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_plus]
    call out_cstr
    mov rcx, qword ptr [rbp-24]
    lea r8, [rip+arrsizes]
    mov rdi, qword ptr [r8+rcx*8]
    sub rdi, 8
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    lea rdi, [rip+s_subrcx_rax]
    call out_cstr
    mov edi, 93
    call expect_char
    mov edi, 46
    call expect_char
    call parse_ident
    mov qword ptr [rbp-56], rax
    mov qword ptr [rbp-64], rdx
    mov rdi, qword ptr [rip+le_sidx]
    mov rsi, qword ptr [rbp-56]
    mov rdx, qword ptr [rbp-64]
    call find_field
    cmp rax, -1
    je pr_err
    mov qword ptr [rbp-40], rax
    lea rdi, [rip+s_ldstroff]
    call out_cstr
    mov rdi, qword ptr [rbp-40]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    leave
    ret
pr_idx_byte:
    mov qword ptr [rbp-24], rax
    call expr
    lea rdi, [rip+s_movrcx2]
    call out_cstr
    lea rdi, [rip+s_subrcx]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_ldbyte]
    call out_cstr
    mov edi, 93
    call expect_char
    leave
    ret
pr_idx_struct:
    mov qword ptr [rbp-24], rax
    mov qword ptr [rbp-48], rax
    call push_sidx
    mov rax, qword ptr [rip+le_stride]
    shl rax, 3
    mov qword ptr [rbp-32], rax
    call expr
    mov qword ptr [rbp-48], rax
    call pop_sidx
    mov edi, 93
    call expect_char
    mov edi, 46
    call expect_char
    call parse_ident
    mov qword ptr [rbp-56], rax
    mov qword ptr [rbp-64], rdx
    mov rdi, qword ptr [rip+le_sidx]
    mov rsi, qword ptr [rbp-56]
    mov rdx, qword ptr [rbp-64]
    call find_field
    cmp rax, -1
    je pr_err
    add rax, qword ptr [rbp-24]
    mov qword ptr [rbp-40], rax
    lea rdi, [rip+s_imulrax]
    call out_cstr
    mov rdi, qword ptr [rbp-32]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_addrax]
    call out_cstr
    mov rdi, qword ptr [rbp-40]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_movrcx]
    call out_cstr
    lea rdi, [rip+s_ldrcx]
    call out_cstr
    leave
    ret
pr_idx_arr:
    mov qword ptr [rbp-24], rax
    lea rdi, [rip+s_Larr]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
pr_idx_base:
    lea rdi, [rip+s_push_rax]
    call out_cstr
    inc qword ptr [rip+depth]
    call expr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    lea rdi, [rip+s_lea8]
    call out_cstr
    lea rdi, [rip+s_movld]
    call out_cstr
    mov edi, 93
    call expect_char
    leave
    ret
pr_member:
    mov qword ptr [rbp-24], rax
    mov qword ptr [rbp-32], rdx
pr_chain_first:
    inc qword ptr [rip+tp]
    call parse_ident
    mov qword ptr [rbp-40], rax
    mov qword ptr [rbp-48], rdx
    mov rdi, qword ptr [rip+le_sidx]
    mov rsi, qword ptr [rbp-40]
    mov rdx, qword ptr [rbp-48]
    call find_field
    cmp rax, -1
    je pr_err
    mov qword ptr [rbp-56], rax
    cmp qword ptr [rbp-32], 3
    jne pr_member_val
    lea rdi, [rip+s_load]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    lea rdi, [rip+s_loadraxfo]
    call out_cstr
    mov rdi, qword ptr [rbp-56]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    jmp pr_chain_more
pr_member_val:
    add rax, qword ptr [rbp-24]
    mov qword ptr [rbp-56], rax
    lea rdi, [rip+s_load]
    call out_cstr
    mov rdi, qword ptr [rbp-56]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    jmp pr_chain_more
pr_chain_more:
    call peek_ch
    cmp eax, 46
    jne pr_chain_done
    inc qword ptr [rip+tp]
    call parse_ident
    mov qword ptr [rbp-40], rax
    mov qword ptr [rbp-48], rdx
    mov rdi, qword ptr [rip+le_sidx]
    mov rsi, qword ptr [rbp-40]
    mov rdx, qword ptr [rbp-48]
    call find_field
    cmp rax, -1
    je pr_err
    mov qword ptr [rbp-56], rax
    lea rdi, [rip+s_loadraxfo]
    call out_cstr
    mov rdi, qword ptr [rbp-56]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    jmp pr_chain_more
pr_chain_done:
    leave
    ret
pr_call:
    mov qword ptr [rip+exfp], 0
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_guq]
    call cmp3
    test eax, eax
    jz pr_call_chk_phe
    mov qword ptr [rip+exfp], 1
    jmp pr_call_go
pr_call_chk_phe:
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_fra]
    call cmp3
    test eax, eax
    jz pr_call_go
    mov qword ptr [rip+exfp], 0
pr_call_go:
    mov rax, qword ptr [rip+exfp]
    mov qword ptr [rip+exfp2], rax
    inc qword ptr [rip+tp]
    mov qword ptr [rbp-24], 0
pr_argloop:
    call peek_ch
    cmp eax, 41
    je pr_argdone
    call expr
    lea rdi, [rip+s_push_rax]
    call out_cstr
    inc qword ptr [rip+depth]
    inc qword ptr [rbp-24]
    call peek_ch
    cmp eax, 44
    jne pr_argdone
    inc qword ptr [rip+tp]
    jmp pr_argloop
pr_argdone:
    inc qword ptr [rip+tp]
    mov rax, qword ptr [rip+exfp2]
    mov qword ptr [rip+exfp], rax
    mov r8, qword ptr [rbp-24]
pr_popl:
    test r8, r8
    jz pr_callit
    dec r8
    lea rdi, [rip+s_pop]
    call out_cstr
    lea rdx, [rip+regtab]
    mov rdi, qword ptr [rdx+r8*8]
    call out_cstr
    lea rdi, [rip+s_lnl]
    call out_cstr
    dec qword ptr [rip+depth]
    jmp pr_popl
pr_callit:
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call emit_sse
    test eax, eax
    jnz pr_sse_done
    mov rax, qword ptr [rip+depth]
    test rax, 1
    jz pr_nopad
    lea rdi, [rip+s_sub_rsp8]
    call out_cstr
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call emit_call
    lea rdi, [rip+s_add_rsp8]
    call out_cstr
    leave
    ret
pr_sse_done:
    leave
    ret
pr_nopad:
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call emit_call
    leave
    ret
pr_err:
    call dbg_li
    lea rdi, [rip+msg_undef]
    call err_exit

# ---------------- statements ----------------
parse_stmt:
    push rbp
    mov rbp, rsp
    sub rsp, 64
    call set_tp
    call skip_ws
ps_dispatch:
    call skip_ws
    mov rdi, qword ptr [rip+tp]
    cmp rdi, qword ptr [rip+tpend]
    jae ps_disp_id
    movzx eax, byte ptr [rdi]
    cmp al, 64
    je ps_label_qam
ps_disp_id:
    call parse_ident
    mov qword ptr [rbp-8], rax
    mov qword ptr [rbp-16], rdx
    mov rdi, rax
    mov rsi, rdx
    call is_modifier
    test eax, eax
    jz ps_after_mod
    jmp ps_dispatch
ps_after_mod:
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_buy]
    call cmp3
    test eax, eax
    jnz ps_buy
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_uma]
    call cmp3
    test eax, eax
    jnz ps_uma
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_nge]
    call cmp3
    test eax, eax
    jnz ps_nge
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_pro]
    call cmp3
    test eax, eax
    jnz ps_pro
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_ngi]
    call cmp3
    test eax, eax
    jnz ps_ngi
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_phu]
    call cmp3
    test eax, eax
    jnz ps_phu
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_qhu]
    call cmp3
    test eax, eax
    jnz ps_qhu
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_enz]
    call cmp3
    test eax, eax
    jnz ps_enz
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_shi]
    call cmp3
    test eax, eax
    jnz ps_shi
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_ham]
    call cmp3
    test eax, eax
    jnz ps_ham
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call find_alias
    cmp rax, -1
    je ps_no_alias
    mov rcx, rax
    lea r8, [rip+alw]
    mov rax, qword ptr [r8+rcx*8]
    mov qword ptr [rip+regw], rax
    mov qword ptr [rip+regkind], 0
    cmp rax, 9
    jne ps_alias_decl
    mov qword ptr [rip+regkind], 9
    mov qword ptr [rip+regw], 0
ps_alias_decl:
    jmp ps_decl
ps_no_alias:
    lea rdx, [rip+w_ino]
    call cmp3
    test eax, eax
    jnz ps_decl_ino
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_fus]
    call cmp3
    test eax, eax
    jnz ps_decl_fus
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_ude]
    call cmp3
    test eax, eax
    jnz ps_decl_ude
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_nta]
    call cmp3
    test eax, eax
    jnz ps_decl_nta
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_lut]
    call cmp3
    test eax, eax
    jnz ps_decl
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_isa]
    call cmp3
    test eax, eax
    jnz ps_decl_isa
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_uhl]
    call cmp3
    test eax, eax
    jnz ps_decl_buf
    jmp ps_ident

ps_buy:
    call peek_ch
    test eax, eax
    jz ps_buy_zero
    call expr
    jmp ps_buy_end
ps_buy_zero:
    lea rdi, [rip+s_xor_rax]
    call out_cstr
ps_buy_end:
    lea rdi, [rip+s_leave_ret]
    call out_cstr
    inc qword ptr [rip+li]
    leave
    ret

ps_uma:
    mov rax, qword ptr [rip+li]
    mov qword ptr [rbp-8], rax
    imul rax, 24
    lea rdx, [rip+lines]
    mov rax, qword ptr [rdx+rax+16]
    mov qword ptr [rbp-16], rax
    call expr
    mov edi, 58
    call expect_char
    call new_label
    mov dword ptr [rbp-4], eax
    lea rdi, [rip+s_cmp0]
    call out_cstr
    lea rdi, [rip+s_je]
    call out_cstr
    lea rdi, [rip+s_LLfalse]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    inc qword ptr [rip+li]
    mov rdi, qword ptr [rbp-16]
    call parse_block
    lea rdi, [rip+s_jmp]
    call out_cstr
    lea rdi, [rip+s_LLend]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_LLfalse]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    call skip_blank
    mov rax, qword ptr [rip+li]
    cmp rax, qword ptr [rip+nlines]
    jae ps_uma_end
    mov rcx, rax
    imul rcx, 24
    lea rdx, [rip+lines]
    add rdx, rcx
    mov rax, qword ptr [rdx+16]
    cmp rax, qword ptr [rbp-16]
    jne ps_uma_end
    call set_tp
    call parse_ident
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [rip+w_kun]
    call cmp3
    test eax, eax
    jz ps_uma_end
    mov edi, 58
    call expect_char
    inc qword ptr [rip+li]
    mov rdi, qword ptr [rbp-16]
    call parse_block
ps_uma_end:
    lea rdi, [rip+s_LLend]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    leave
    ret

ps_enz:
    mov rax, qword ptr [rip+li]
    mov qword ptr [rbp-8], rax
    imul rax, 24
    lea rdx, [rip+lines]
    mov rax, qword ptr [rdx+rax+16]
    mov qword ptr [rbp-16], rax
    call new_label
    mov dword ptr [rbp-4], eax
    lea rdi, [rip+s_LLstart]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    mov rax, qword ptr [rip+lp_depth]
    lea rdx, [rip+lp_start]
    mov ecx, dword ptr [rbp-4]
    mov qword ptr [rdx+rax*8], rcx
    lea rdx, [rip+lp_end]
    mov qword ptr [rdx+rax*8], rcx
    inc qword ptr [rip+lp_depth]
    inc qword ptr [rip+li]
    mov rdi, qword ptr [rbp-16]
    call parse_block
    dec qword ptr [rip+lp_depth]
    call set_tp
    call parse_ident
    call expr
    mov edi, 58
    call expect_char
    lea rdi, [rip+s_cmp0]
    call out_cstr
    lea rdi, [rip+s_jne]
    call out_cstr
    lea rdi, [rip+s_LLstart]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_LLend]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    inc qword ptr [rip+li]
    leave
    ret

ps_label_qam:
    inc qword ptr [rip+tp]
    call parse_ident
    mov qword ptr [rbp-8], rax
    mov qword ptr [rbp-16], rdx
    mov edi, 58
    call expect_char
    lea rdi, [rip+s_hamlab]
    call out_cstr
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call out_str
    lea rdi, [rip+s_hamdef]
    call out_cstr
    inc qword ptr [rip+li]
    leave
    ret

ps_ham:
    call skip_ws
    mov edi, 64
    call expect_char
    call parse_ident
    mov qword ptr [rbp-8], rax
    mov qword ptr [rbp-16], rdx
    lea rdi, [rip+s_jmp]
    call out_cstr
    lea rdi, [rip+s_hamlab]
    call out_cstr
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call out_str
    lea rdi, [rip+s_lnl]
    call out_cstr
    inc qword ptr [rip+li]
    leave
    ret

ps_shi:
    mov rax, qword ptr [rip+li]
    mov qword ptr [rbp-8], rax
    imul rax, 24
    lea rdx, [rip+lines]
    mov rax, qword ptr [rdx+rax+16]
    mov qword ptr [rbp-16], rax
    call new_label
    mov dword ptr [rbp-4], eax
    mov rax, qword ptr [rip+lp_depth]
    lea rdx, [rip+lp_end]
    mov ecx, dword ptr [rbp-4]
    mov qword ptr [rdx+rax*8], rcx
    inc qword ptr [rip+lp_depth]
    call expr
    mov edi, 58
    call expect_char
    mov rax, qword ptr [rip+nloc]
    inc rax
    shl rax, 3
    mov qword ptr [rbp-24], rax
    inc qword ptr [rip+nloc]
    lea rdi, [rip+s_store]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_storeval]
    call out_cstr
    inc qword ptr [rip+li]
ps_shi_case:
    call skip_blank
    mov rax, qword ptr [rip+li]
    cmp rax, qword ptr [rip+nlines]
    jae ps_shi_end
    mov rcx, rax
    imul rcx, 24
    lea rdx, [rip+lines]
    mov rcx, qword ptr [rdx+rcx+16]
    mov rdx, qword ptr [rbp-16]
    add rdx, 4
    cmp rcx, rdx
    jne ps_shi_end
    call set_tp
    call parse_ident
    mov qword ptr [rbp-32], rax
    mov qword ptr [rbp-40], rdx
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [rip+w_cet]
    call cmp3
    test eax, eax
    jnz ps_shi_default
    mov rdi, qword ptr [rbp-32]
    mov rsi, qword ptr [rbp-40]
    lea rdx, [rip+w_ica]
    call cmp3
    test eax, eax
    jz ps_shi_end
    call parse_number
    mov qword ptr [rbp-32], rax
    mov edi, 58
    call expect_char
    lea rdi, [rip+s_load]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    lea rdi, [rip+s_cmp_rax]
    call out_cstr
    mov rdi, qword ptr [rbp-32]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    call new_label
    mov dword ptr [rbp-48], eax
    lea rdi, [rip+s_jne]
    call out_cstr
    lea rdi, [rip+s_LLend]
    call out_cstr
    mov eax, dword ptr [rbp-48]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    inc qword ptr [rip+li]
    mov rdi, qword ptr [rbp-16]
    add rdi, 4
    call parse_block
    lea rdi, [rip+s_jmp]
    call out_cstr
    lea rdi, [rip+s_LLstart]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_LLend]
    call out_cstr
    mov eax, dword ptr [rbp-48]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    jmp ps_shi_case
ps_shi_default:
    mov edi, 58
    call expect_char
    inc qword ptr [rip+li]
    mov rdi, qword ptr [rbp-16]
    add rdi, 4
    call parse_block
    jmp ps_shi_end
ps_shi_end:
    dec qword ptr [rip+lp_depth]
    lea rdi, [rip+s_LLstart]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    leave
    ret

ps_phu:
    mov rax, qword ptr [rip+lp_depth]
    test rax, rax
    jz ps_loop_err
    dec rax
    lea rdx, [rip+lp_end]
    mov rdi, qword ptr [rdx+rax*8]
    lea rdi, [rip+s_jmp]
    call out_cstr
    lea rdi, [rip+s_LLend]
    call out_cstr
    mov rax, qword ptr [rip+lp_depth]
    dec rax
    lea rdx, [rip+lp_end]
    mov rdi, qword ptr [rdx+rax*8]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    inc qword ptr [rip+li]
    leave
    ret
ps_qhu:
    mov rax, qword ptr [rip+lp_depth]
    test rax, rax
    jz ps_loop_err
    dec rax
    lea rdi, [rip+s_jmp]
    call out_cstr
    lea rdi, [rip+s_LLstart]
    call out_cstr
    mov rax, qword ptr [rip+lp_depth]
    dec rax
    lea rdx, [rip+lp_start]
    mov rdi, qword ptr [rdx+rax*8]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    inc qword ptr [rip+li]
    leave
    ret
ps_loop_err:
    call dbg_li
    lea rdi, [rip+msg_loop]
    call err_exit

ps_nge:
    mov rax, qword ptr [rip+li]
    mov qword ptr [rbp-8], rax
    imul rax, 24
    lea rdx, [rip+lines]
    mov rax, qword ptr [rdx+rax+16]
    mov qword ptr [rbp-16], rax
    call new_label
    mov dword ptr [rbp-4], eax
    lea rdi, [rip+s_LLstart]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    call expr
    mov edi, 58
    call expect_char
    lea rdi, [rip+s_cmp0]
    call out_cstr
    lea rdi, [rip+s_je]
    call out_cstr
    lea rdi, [rip+s_LLend]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    mov rax, qword ptr [rip+lp_depth]
    lea rdx, [rip+lp_start]
    mov ecx, dword ptr [rbp-4]
    mov qword ptr [rdx+rax*8], rcx
    lea rdx, [rip+lp_end]
    mov qword ptr [rdx+rax*8], rcx
    inc qword ptr [rip+lp_depth]
    inc qword ptr [rip+li]
    mov rdi, qword ptr [rbp-16]
    call parse_block
    dec qword ptr [rip+lp_depth]
    lea rdi, [rip+s_jmp]
    call out_cstr
    lea rdi, [rip+s_LLstart]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_LLend]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    leave
    ret

ps_pro:
    call parse_ident
    mov qword ptr [rbp-8], rax
    mov qword ptr [rbp-16], rdx
    call parse_ident
    mov qword ptr [rbp-32], rax
    mov qword ptr [rbp-40], rdx
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [rip+w_kwa]
    call cmp3
    test eax, eax
    jnz ps_pro_kwa
    mov rdi, qword ptr [rbp-32]
    mov rsi, qword ptr [rbp-40]
    lea rdx, [rip+w_qui]
    call cmp3
    test eax, eax
    jnz ps_pro_qui
    jmp ps_err
ps_pro_kwa:
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call lookup_entry
    cmp rdx, -1
    jne ps_pro_have
    mov rax, qword ptr [rip+nloc]
    inc rax
    shl rax, 3
    mov qword ptr [rbp-24], rax
    inc qword ptr [rip+nloc]
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    xor edx, edx
    mov rcx, rax
    call register_sym
    jmp ps_pro_ready
ps_pro_have:
    cmp rdx, 1
    je ps_err
    mov qword ptr [rbp-24], rax
ps_pro_ready:
    call expr
    lea rdi, [rip+s_store]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_storeval]
    call out_cstr
    mov edi, 44
    call expect_char
    call new_label
    mov dword ptr [rbp-4], eax
    lea rdi, [rip+s_LLstart]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    lea rdi, [rip+s_load]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    lea rdi, [rip+s_push_rax]
    call out_cstr
    inc qword ptr [rip+depth]
    call expr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    lea rdi, [rip+s_cmp_rcx_rax]
    call out_cstr
    lea rdi, [rip+setcc_lt]
    call out_cstr
    lea rdi, [rip+s_cmp0]
    call out_cstr
    lea rdi, [rip+s_je]
    call out_cstr
    lea rdi, [rip+s_LLend]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    mov edi, 58
    call expect_char
    mov rax, qword ptr [rip+li]
    mov qword ptr [rbp-32], rax
    call new_label
    mov dword ptr [rbp-48], eax
    mov rax, qword ptr [rip+lp_depth]
    lea rdx, [rip+lp_start]
    mov ecx, dword ptr [rbp-48]
    mov qword ptr [rdx+rax*8], rcx
    lea rdx, [rip+lp_end]
    mov ecx, dword ptr [rbp-4]
    mov qword ptr [rdx+rax*8], rcx
    inc qword ptr [rip+lp_depth]
    inc qword ptr [rip+li]
    mov rax, qword ptr [rbp-32]
    imul rax, 24
    lea rdx, [rip+lines]
    mov rdi, qword ptr [rdx+rax+16]
    call parse_block
    dec qword ptr [rip+lp_depth]
    lea rdi, [rip+s_LLstart]
    call out_cstr
    mov eax, dword ptr [rbp-48]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    lea rdi, [rip+s_load]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    lea rdi, [rip+s_push_rax]
    call out_cstr
    inc qword ptr [rip+depth]
    lea rdi, [rip+s_mov_rax1]
    call out_cstr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    lea rdi, [rip+s_add_rax_rcx]
    call out_cstr
    lea rdi, [rip+s_store]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_storeval]
    call out_cstr
    lea rdi, [rip+s_jmp]
    call out_cstr
    lea rdi, [rip+s_LLstart]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_LLend]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    leave
    ret

ps_pro_qui:
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call lookup_entry
    cmp rdx, -1
    jne ps_qui_have
    mov rax, qword ptr [rip+nloc]
    inc rax
    shl rax, 3
    mov qword ptr [rbp-24], rax
    inc qword ptr [rip+nloc]
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    xor edx, edx
    mov rcx, rax
    call register_sym
    jmp ps_qui_ready
ps_qui_have:
    cmp rdx, 1
    je ps_err
    mov qword ptr [rbp-24], rax
ps_qui_ready:
    call parse_qident
    mov rdi, rax
    mov rsi, rdx
    call lookup_entry
    cmp rdx, 1
    je ps_qui_kind_ok
    cmp rdx, 10
    jne ps_err
ps_qui_kind_ok:
    mov qword ptr [rbp-56], rdx
    mov qword ptr [rbp-48], rax
    cmp qword ptr [rbp-56], 10
    jne ps_qui_cnt_static
    mov rcx, qword ptr [rip+le_idx]
    lea rdx, [rip+lstsize]
    mov rax, qword ptr [rdx+rcx*8]
    mov qword ptr [rbp-32], rax
    jmp ps_qui_cnt_done
ps_qui_cnt_static:
    lea rdx, [rip+arrsizes]
    mov rax, qword ptr [rdx+rax*8]
    shr rax, 3
    mov qword ptr [rbp-32], rax
ps_qui_cnt_done:
    mov rax, qword ptr [rip+nloc]
    inc rax
    shl rax, 3
    mov qword ptr [rbp-40], rax
    inc qword ptr [rip+nloc]
    lea rdi, [rip+s_xor_rax]
    call out_cstr
    lea rdi, [rip+s_store]
    call out_cstr
    mov rdi, qword ptr [rbp-40]
    call out_num
    lea rdi, [rip+s_storeval]
    call out_cstr
    call new_label
    mov dword ptr [rbp-4], eax
    lea rdi, [rip+s_LLstart]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    lea rdi, [rip+s_load]
    call out_cstr
    mov rdi, qword ptr [rbp-40]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    lea rdi, [rip+s_push_rax]
    call out_cstr
    inc qword ptr [rip+depth]
    lea rdi, [rip+s_movrax]
    call out_cstr
    mov rdi, qword ptr [rbp-32]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    lea rdi, [rip+s_cmp_rcx_rax]
    call out_cstr
    lea rdi, [rip+setcc_lt]
    call out_cstr
    lea rdi, [rip+s_cmp0]
    call out_cstr
    lea rdi, [rip+s_je]
    call out_cstr
    lea rdi, [rip+s_LLend]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    cmp qword ptr [rbp-56], 10
    jne ps_qui_label
    lea rdi, [rip+s_loada_off]
    call out_cstr
    mov rdi, qword ptr [rbp-48]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    jmp ps_qui_base_done
ps_qui_label:
    lea rdi, [rip+s_Larr]
    call out_cstr
    mov rdi, qword ptr [rbp-48]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
ps_qui_base_done:
    lea rdi, [rip+s_push_rax]
    call out_cstr
    inc qword ptr [rip+depth]
    lea rdi, [rip+s_load]
    call out_cstr
    mov rdi, qword ptr [rbp-40]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    cmp qword ptr [rbp-56], 10
    jne ps_qui_lea8
    lea rdi, [rip+s_imulrax]
    call out_cstr
    lea rdi, [rip+s_const8]
    call out_cstr
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_sub_rcx_rax2]
    call out_cstr
    lea rdi, [rip+s_movrax_rcx]
    call out_cstr
    jmp ps_qui_after8
ps_qui_lea8:
    lea rdi, [rip+s_lea8]
    call out_cstr
ps_qui_after8:
    lea rdi, [rip+s_movld]
    call out_cstr
    lea rdi, [rip+s_store]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_storeval]
    call out_cstr
    mov edi, 58
    call expect_char
    mov rax, qword ptr [rip+li]
    mov qword ptr [rbp-56], rax
    inc qword ptr [rip+li]
    mov rax, qword ptr [rbp-56]
    imul rax, 24
    lea rdx, [rip+lines]
    mov rdi, qword ptr [rdx+rax+16]
    call parse_block
    lea rdi, [rip+s_load]
    call out_cstr
    mov rdi, qword ptr [rbp-40]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    lea rdi, [rip+s_push_rax]
    call out_cstr
    inc qword ptr [rip+depth]
    lea rdi, [rip+s_mov_rax1]
    call out_cstr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    lea rdi, [rip+s_add_rax_rcx]
    call out_cstr
    lea rdi, [rip+s_store]
    call out_cstr
    mov rdi, qword ptr [rbp-40]
    call out_num
    lea rdi, [rip+s_storeval]
    call out_cstr
    lea rdi, [rip+s_jmp]
    call out_cstr
    lea rdi, [rip+s_LLstart]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_LLend]
    call out_cstr
    mov eax, dword ptr [rbp-4]
    mov rdi, rax
    call out_num
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    leave
    ret

ps_ngi:
    mov edi, 58
    call expect_char
    mov rax, qword ptr [rip+li]
    mov qword ptr [rbp-8], rax
    inc qword ptr [rip+li]
    inc qword ptr [rip+ngidepth]
    mov rax, qword ptr [rbp-8]
    imul rax, 24
    lea rdx, [rip+lines]
    mov rdi, qword ptr [rdx+rax+16]
    call parse_block
    dec qword ptr [rip+ngidepth]
    leave
    ret

ps_decl_nta:
    mov qword ptr [rip+regw], 0
    mov qword ptr [rip+regkind], 9
    jmp ps_decl
ps_decl_ino:
    mov qword ptr [rip+regw], 1
    mov qword ptr [rip+regkind], 0
    jmp ps_decl
ps_decl_fus:
    mov qword ptr [rip+regw], 2
    mov qword ptr [rip+regkind], 0
    jmp ps_decl
ps_decl_ude:
    mov qword ptr [rip+regw], 0
    mov qword ptr [rip+regkind], 0
    jmp ps_decl

ps_decl_buf:
    call parse_ident
    mov qword ptr [rbp-8], rax
    mov qword ptr [rbp-16], rdx
    call peek_ch
    cmp eax, 91
    jne ps_decl_buf_scalar
    inc qword ptr [rip+tp]
    call parse_number
    mov qword ptr [rbp-32], rax
    mov edi, 93
    call expect_char
    mov rcx, qword ptr [rbp-32]
    add rcx, 7
    shr rcx, 3
    mov rax, qword ptr [rip+nloc]
    add rax, rcx
    shl rax, 3
    mov qword ptr [rbp-24], rax
    add qword ptr [rip+nloc], rcx
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    mov edx, 5
    mov rcx, qword ptr [rbp-24]
    xor r8d, r8d
    call register_sym
    inc qword ptr [rip+li]
    leave
    ret
ps_decl_buf_scalar:
    mov rax, qword ptr [rip+nloc]
    inc rax
    shl rax, 3
    mov qword ptr [rbp-24], rax
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    xor edx, edx
    mov rcx, rax
    call register_sym
    inc qword ptr [rip+li]
    leave
    ret

ps_decl:
pd_stars:
    call peek_ch
    cmp eax, 42
    jne pd_after_stars
    inc qword ptr [rip+tp]
    mov qword ptr [rip+regw], 0
    jmp pd_stars
pd_after_stars:
    call peek_ch
    cmp eax, 91
    jne pd_scalar
    mov qword ptr [rip+regw], 0
    inc qword ptr [rip+tp]
    call parse_number
    mov qword ptr [rbp-32], rax
    mov edi, 93
    call expect_char
    call parse_ident
    mov qword ptr [rbp-8], rax
    mov qword ptr [rbp-16], rdx
    # 栈上分配 N 个 8 字节槽（可重入）
    mov rax, qword ptr [rip+nloc]
    inc rax
    shl rax, 3
    mov qword ptr [rbp-24], rax
    mov rcx, qword ptr [rbp-32]
    add qword ptr [rip+nloc], rcx
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    mov edx, 10
    mov rcx, qword ptr [rbp-24]
    xor r8d, r8d
    call register_sym
    mov rax, qword ptr [rip+nsym]
    dec rax
    lea rdx, [rip+lstsize]
    mov rcx, qword ptr [rbp-32]
    mov qword ptr [rdx+rax*8], rcx
    inc qword ptr [rip+li]
    leave
    ret
pd_scalar:
    call parse_ident
    mov qword ptr [rbp-8], rax
    mov qword ptr [rbp-16], rdx
    call peek_ch
    cmp eax, 91
    jne pd_scalar_go
    inc qword ptr [rip+tp]
    call parse_number
    mov qword ptr [rbp-32], rax
    mov edi, 93
    call expect_char
    mov rax, qword ptr [rip+nloc]
    inc rax
    shl rax, 3
    mov qword ptr [rbp-24], rax
    mov rcx, qword ptr [rbp-32]
    add qword ptr [rip+nloc], rcx
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    mov edx, 10
    mov rcx, qword ptr [rbp-24]
    xor r8d, r8d
    call register_sym
    mov rax, qword ptr [rip+nsym]
    dec rax
    lea rdx, [rip+lstsize]
    mov rcx, qword ptr [rbp-32]
    mov qword ptr [rdx+rax*8], rcx
    inc qword ptr [rip+li]
    leave
    ret
pd_scalar_go:
    mov rax, qword ptr [rip+nloc]
    inc rax
    shl rax, 3
    mov qword ptr [rbp-24], rax
    inc qword ptr [rip+nloc]
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    mov rdx, qword ptr [rip+regkind]
    mov rcx, rax
    call register_sym
    call peek_ch
    cmp eax, 61
    jne pd_end
    inc qword ptr [rip+tp]
    call expr
    lea rdi, [rip+s_store]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_storeval]
    call out_cstr
pd_end:
    inc qword ptr [rip+li]
    leave
    ret

ps_decl_isa:
    call parse_ident
    mov rdi, rax
    mov rsi, rdx
    call find_struct
    cmp rax, -1
    je ps_err
    mov qword ptr [rbp-32], rax
    mov qword ptr [rbp-56], 2
    call peek_ch
    cmp eax, 42
    jne ps_isa_nostar
    inc qword ptr [rip+tp]
    mov qword ptr [rbp-56], 3
ps_isa_nostar:
    call parse_ident
    mov qword ptr [rbp-8], rax
    mov qword ptr [rbp-16], rdx
    call peek_ch
    cmp eax, 91
    je ps_isa_array
    mov rax, qword ptr [rip+nloc]
    inc rax
    shl rax, 3
    mov qword ptr [rbp-24], rax
    cmp qword ptr [rbp-56], 3
    je ps_isa_alloc1
    mov rcx, qword ptr [rbp-32]
    lea r8, [rip+stsize]
    mov rdx, qword ptr [r8+rcx*8]
    add qword ptr [rip+nloc], rdx
    jmp ps_isa_reg
ps_isa_alloc1:
    inc qword ptr [rip+nloc]
ps_isa_reg:
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    mov rdx, qword ptr [rbp-56]
    mov rcx, qword ptr [rbp-24]
    mov r8, qword ptr [rbp-32]
    call register_sym
    inc qword ptr [rip+li]
    leave
    ret
ps_isa_array:
    inc qword ptr [rip+tp]
    call parse_number
    mov qword ptr [rbp-64], rax
    mov edi, 93
    call expect_char
    mov rax, qword ptr [rip+nloc]
    inc rax
    shl rax, 3
    mov qword ptr [rbp-24], rax
    mov rcx, qword ptr [rbp-32]
    lea r8, [rip+stsize]
    mov rdx, qword ptr [r8+rcx*8]
    imul rdx, qword ptr [rbp-64]
    add qword ptr [rip+nloc], rdx
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    mov edx, 4
    mov rcx, qword ptr [rbp-24]
    mov r8, qword ptr [rbp-32]
    call register_sym
    inc qword ptr [rip+li]
    leave
    ret

ps_member_set:
    inc qword ptr [rip+tp]
    call parse_ident
    mov qword ptr [rbp-32], rax
    mov qword ptr [rbp-40], rdx
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call lookup_entry
    cmp rdx, 2
    je ps_mset_ok
    cmp rdx, 3
    jne ps_err
ps_mset_ok:
    mov qword ptr [rbp-48], rdx
    mov qword ptr [rbp-24], rax
    mov rdi, qword ptr [rip+le_sidx]
    mov rsi, qword ptr [rbp-32]
    mov rdx, qword ptr [rbp-40]
    call find_field
    cmp rax, -1
    je ps_err
    cmp qword ptr [rbp-48], 3
    jne ps_mset_val
    mov qword ptr [rbp-56], rax
    lea rdi, [rip+s_load]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    lea rdi, [rip+s_push_rax]
    call out_cstr
    mov edi, 61
    call expect_char
    call expr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    lea rdi, [rip+s_storefo]
    call out_cstr
    mov rdi, qword ptr [rbp-56]
    call out_num
    lea rdi, [rip+s_fostore]
    call out_cstr
    inc qword ptr [rip+li]
    leave
    ret
ps_mset_val:
    add rax, qword ptr [rbp-24]
    mov qword ptr [rbp-48], rax
    call peek_ch
    cmp eax, 46
    jne ps_mset_plain
    lea rdi, [rip+s_load]
    call out_cstr
    mov rdi, qword ptr [rbp-48]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
ps_mset_chainloop:
    inc qword ptr [rip+tp]
    call parse_ident
    mov qword ptr [rbp-40], rax
    mov qword ptr [rbp-56], rdx
    mov rdi, qword ptr [rip+le_sidx]
    mov rsi, qword ptr [rbp-40]
    mov rdx, qword ptr [rbp-56]
    call find_field
    cmp rax, -1
    je ps_err
    mov qword ptr [rbp-48], rax
    call peek_ch
    cmp eax, 46
    je ps_mset_chain_more
    lea rdi, [rip+s_push_rax]
    call out_cstr
    inc qword ptr [rip+depth]
    mov edi, 61
    call expect_char
    call expr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    lea rdi, [rip+s_storefo]
    call out_cstr
    mov rdi, qword ptr [rbp-48]
    call out_num
    lea rdi, [rip+s_fostore]
    call out_cstr
    inc qword ptr [rip+li]
    leave
    ret
ps_mset_chain_more:
    lea rdi, [rip+s_loadraxfo]
    call out_cstr
    mov rdi, qword ptr [rbp-48]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    jmp ps_mset_chainloop
ps_mset_plain:
    mov edi, 61
    call expect_char
    call expr
    lea rdi, [rip+s_store]
    call out_cstr
    mov rdi, qword ptr [rbp-48]
    call out_num
    lea rdi, [rip+s_storeval]
    call out_cstr
    inc qword ptr [rip+li]
    leave
    ret

ps_ident:
    call skip_ws
    mov rdi, qword ptr [rip+tp]
    movzx eax, byte ptr [rdi]
    cmp al, 40
    je ps_stmt_call
    cmp al, 91
    je ps_index_assign
    cmp al, 42
    jne ps_ident_str
    mov rdi, qword ptr [rip+tp]
    cmp byte ptr [rdi+1], 61
    je ps_compound
    jmp ps_deref_assign
ps_ident_str:
    cmp al, 46
    je ps_member_set
    cmp al, 43
    je ps_comp_try
    cmp al, 45
    je ps_comp_try
    cmp al, 42
    je ps_comp_try
    cmp al, 47
    je ps_comp_try
    mov edi, 61
    call expect_char
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call lookup_entry
    cmp rdx, 2
    je ps_assign_struct
    call expr
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call lookup_entry
    cmp rdx, -1
    je ps_err
    cmp rdx, 1
    je ps_err
    mov qword ptr [rbp-24], rax
    cmp rdx, 9
    je ps_conv_tof
    cmp qword ptr [rip+exfp], 0
    je ps_conv_done
    lea rdi, [rip+s_movrdi_rax]
    call out_cstr
    lea rdi, [rip+s_call_phe]
    call out_cstr
    mov qword ptr [rip+exfp], 0
    jmp ps_conv_done
ps_conv_tof:
    cmp qword ptr [rip+exfp], 0
    jne ps_conv_done
    lea rdi, [rip+s_movrdi_rax]
    call out_cstr
    lea rdi, [rip+s_call_guq]
    call out_cstr
    mov qword ptr [rip+exfp], 1
ps_conv_done:
    mov rdx, qword ptr [rip+le_width]
    cmp rdx, 1
    je ps_as_i32
    cmp rdx, 2
    je ps_as_i16
    lea rdi, [rip+s_store]
    lea rdx, [rip+s_storeval]
    jmp ps_as_emit
ps_as_i32:
    lea rdi, [rip+s_store32]
    lea rdx, [rip+s_storeval32]
    jmp ps_as_emit
ps_as_i16:
    lea rdi, [rip+s_store16]
    lea rdx, [rip+s_storeval16]
ps_as_emit:
    mov qword ptr [rbp-32], rdx
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    mov rdi, qword ptr [rbp-32]
    call out_cstr
    inc qword ptr [rip+li]
    leave
    ret
ps_comp_try:
    mov rdi, qword ptr [rip+tp]
    cmp byte ptr [rdi+1], 61
    jne ps_comp_not
    jmp ps_compound
ps_comp_not:
    mov edi, 61
    call expect_char
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call lookup_entry
    call expr
    jmp ps_plain_store
ps_plain_store:
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call lookup_entry
    cmp rdx, -1
    je ps_err
    cmp rdx, 1
    je ps_err
    mov qword ptr [rbp-24], rax
    mov rdx, qword ptr [rip+le_width]
    cmp rdx, 1
    je ps_ps_i32
    cmp rdx, 2
    je ps_ps_i16
    lea rdi, [rip+s_store]
    lea rdx, [rip+s_storeval]
    jmp ps_ps_emit
ps_ps_i32:
    lea rdi, [rip+s_store32]
    lea rdx, [rip+s_storeval32]
    jmp ps_ps_emit
ps_ps_i16:
    lea rdi, [rip+s_store16]
    lea rdx, [rip+s_storeval16]
ps_ps_emit:
    mov qword ptr [rbp-32], rdx
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    mov rdi, qword ptr [rbp-32]
    call out_cstr
    inc qword ptr [rip+li]
    leave
    ret
ps_compound:
    mov rdi, qword ptr [rip+tp]
    movzx eax, byte ptr [rdi]
    mov qword ptr [rbp-48], rax
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call lookup_entry
    cmp rdx, -1
    je ps_err
    cmp rdx, 2
    je ps_err
    cmp rdx, 1
    je ps_err
    mov qword ptr [rbp-24], rax
    mov qword ptr [rbp-56], rdx
    mov rax, qword ptr [rip+le_width]
    cmp rax, 1
    je ps_cp_load32
    cmp rax, 2
    je ps_cp_load16
    lea rdi, [rip+s_load]
    jmp ps_cp_load
ps_cp_load32:
    lea rdi, [rip+s_load32]
    jmp ps_cp_load
ps_cp_load16:
    lea rdi, [rip+s_load16]
ps_cp_load:
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    lea rdi, [rip+s_push_rax]
    call out_cstr
    inc qword ptr [rip+depth]
    add qword ptr [rip+tp], 2
    call expr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    mov rax, qword ptr [rbp-48]
    cmp rax, 43
    je ps_cp_add
    cmp rax, 45
    je ps_cp_sub
    cmp rax, 42
    je ps_cp_mul
    lea rdi, [rip+s_idiv]
    call out_cstr
    jmp ps_cp_store
ps_cp_add:
    lea rdi, [rip+s_add_rax_rcx]
    call out_cstr
    jmp ps_cp_store
ps_cp_sub:
    lea rdi, [rip+s_sub_rcx_rax2]
    call out_cstr
    lea rdi, [rip+s_movrax_rcx]
    call out_cstr
    jmp ps_cp_store
ps_cp_mul:
    lea rdi, [rip+s_imul]
    call out_cstr
ps_cp_store:
    jmp ps_plain_store

ps_assign_struct:
    # 左值为结构体值：右值必须是同类型结构体变量 → 逐字段拷贝
    mov qword ptr [rbp-24], rax
    call skip_ws
    mov rax, qword ptr [rip+le_sidx]
    mov qword ptr [rbp-32], rax
    mov rdi, qword ptr [rip+tp]
    movzx eax, byte ptr [rdi]
    cmp al, 65
    jb ps_as_err
    cmp al, 90
    jbe ps_as_ok
    cmp al, 97
    jb ps_as_err
    cmp al, 122
    ja ps_as_err
ps_as_ok:
    call parse_ident
    mov rdi, rax
    mov rsi, rdx
    call lookup_entry
    cmp rdx, 2
    jne ps_as_err
    mov qword ptr [rbp-64], rax
    cmp rax, qword ptr [rbp-24]
    je ps_as_err
    mov rax, qword ptr [rip+le_sidx]
    cmp rax, qword ptr [rbp-32]
    jne ps_as_err
    mov qword ptr [rbp-40], rax
    mov rcx, qword ptr [rbp-40]
    lea r8, [rip+stsize]
    mov rcx, qword ptr [r8+rcx*8]
    mov qword ptr [rbp-48], rcx
    mov qword ptr [rbp-56], 0
ps_as_loop:
    mov rax, qword ptr [rbp-56]
    cmp rax, qword ptr [rbp-48]
    jae ps_as_done
    shl rax, 3
    mov qword ptr [rbp-32], rax
    lea rdi, [rip+s_movload]
    call out_cstr
    mov rdi, qword ptr [rbp-64]
    add rdi, qword ptr [rbp-32]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    lea rdi, [rip+s_movdst]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    add rdi, qword ptr [rbp-32]
    call out_num
    lea rdi, [rip+s_fostore]
    call out_cstr
    inc qword ptr [rbp-56]
    jmp ps_as_loop
ps_as_done:
    inc qword ptr [rip+li]
    leave
    ret
ps_as_err:
    call dbg_li
    lea rdi, [rip+msg_err]
    call err_exit
ps_index_assign:
    inc qword ptr [rip+tp]
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call lookup_entry
    cmp rdx, 6
    je ps_ia_garr
    cmp rdx, 5
    je ps_ia_byte
    cmp rdx, 10
    je ps_ia_larr
    cmp rdx, 3
    je ps_ia_ptr
    cmp rdx, 4
    je ps_ia_struct
    cmp rdx, 1
    je ps_ia_arr
    cmp rdx, -1
    je ps_err
    mov qword ptr [rbp-24], rax
    lea rdi, [rip+s_load]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    jmp ps_ia_base
ps_ia_larr:
    mov qword ptr [rbp-24], rax
    call expr
    lea rdi, [rip+s_imulrax]
    call out_cstr
    lea rdi, [rip+s_const8]
    call out_cstr
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_addrax]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_movrcx]
    call out_cstr
    lea rdi, [rip+s_pushrcx]
    call out_cstr
    inc qword ptr [rip+depth]
    mov edi, 93
    call expect_char
    mov edi, 61
    call expect_char
    call expr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    lea rdi, [rip+s_storebx]
    call out_cstr
    inc qword ptr [rip+li]
    leave
    ret
ps_ia_ptr:
    mov qword ptr [rbp-24], rax
    call push_sidx
    mov rax, qword ptr [rip+le_stride]
    shl rax, 3
    mov qword ptr [rbp-32], rax
    lea rdi, [rip+s_load]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    lea rdi, [rip+s_push_rax]
    call out_cstr
    inc qword ptr [rip+depth]
    call expr
    lea rdi, [rip+s_imulrax]
    call out_cstr
    mov rdi, qword ptr [rbp-32]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    lea rdi, [rip+s_subrcx_rax]
    call out_cstr
    call pop_sidx
    mov edi, 93
    call expect_char
    mov edi, 46
    call expect_char
    call parse_ident
    mov qword ptr [rbp-56], rax
    mov qword ptr [rbp-64], rdx
    mov rdi, qword ptr [rip+le_sidx]
    mov rsi, qword ptr [rbp-56]
    mov rdx, qword ptr [rbp-64]
    call find_field
    cmp rax, -1
    je ps_err
    mov qword ptr [rbp-40], rax
    lea rdi, [rip+s_pushrcx]
    call out_cstr
    inc qword ptr [rip+depth]
    mov edi, 61
    call expect_char
    call expr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    lea rdi, [rip+s_store_n]
    call out_cstr
    mov rdi, qword ptr [rbp-40]
    call out_num
    lea rdi, [rip+s_fostore]
    call out_cstr
    inc qword ptr [rip+li]
    leave
    ret
ps_ia_garr:
    mov qword ptr [rbp-24], rax
    call push_sidx
    mov rax, qword ptr [rip+le_stride]
    shl rax, 3
    mov qword ptr [rbp-32], rax
    call expr
    call pop_sidx
    lea rdi, [rip+s_imulrax]
    call out_cstr
    mov rdi, qword ptr [rbp-32]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_lealarrck]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_plus]
    call out_cstr
    mov rcx, qword ptr [rbp-24]
    lea r8, [rip+arrsizes]
    mov rdi, qword ptr [r8+rcx*8]
    sub rdi, 8
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    lea rdi, [rip+s_subrcx_rax]
    call out_cstr
    mov edi, 93
    call expect_char
    mov edi, 46
    call expect_char
    call parse_ident
    mov qword ptr [rbp-56], rax
    mov qword ptr [rbp-64], rdx
    mov rdi, qword ptr [rip+le_sidx]
    mov rsi, qword ptr [rbp-56]
    mov rdx, qword ptr [rbp-64]
    call find_field
    cmp rax, -1
    je ps_err
    mov qword ptr [rbp-40], rax
    lea rdi, [rip+s_pushrcx]
    call out_cstr
    inc qword ptr [rip+depth]
    mov edi, 61
    call expect_char
    call expr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    lea rdi, [rip+s_store_n]
    call out_cstr
    mov rdi, qword ptr [rbp-40]
    call out_num
    lea rdi, [rip+s_fostore]
    call out_cstr
    inc qword ptr [rip+li]
    leave
    ret
ps_ia_byte:
    mov qword ptr [rbp-24], rax
    call expr
    lea rdi, [rip+s_movrcx2]
    call out_cstr
    lea rdi, [rip+s_subrcx]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_pushrcx]
    call out_cstr
    inc qword ptr [rip+depth]
    mov edi, 93
    call expect_char
    mov edi, 61
    call expect_char
    call expr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    lea rdi, [rip+s_stbyte]
    call out_cstr
    inc qword ptr [rip+li]
    leave
    ret
ps_ia_struct:
    mov qword ptr [rbp-24], rax
    call push_sidx
    mov rax, qword ptr [rip+le_stride]
    shl rax, 3
    mov qword ptr [rbp-40], rax
    call expr
    mov qword ptr [rbp-48], rax
    call pop_sidx
    mov edi, 93
    call expect_char
    mov edi, 46
    call expect_char
    call parse_ident
    mov qword ptr [rbp-56], rax
    mov qword ptr [rbp-64], rdx
    mov rdi, qword ptr [rip+le_sidx]
    mov rsi, qword ptr [rbp-56]
    mov rdx, qword ptr [rbp-64]
    call find_field
    cmp rax, -1
    je ps_err
    add rax, qword ptr [rbp-24]
    mov qword ptr [rbp-56], rax
    lea rdi, [rip+s_imulrax]
    call out_cstr
    mov rdi, qword ptr [rbp-40]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_addrax]
    call out_cstr
    mov rdi, qword ptr [rbp-56]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_movrcx]
    call out_cstr
    lea rdi, [rip+s_pushrcx]
    call out_cstr
    inc qword ptr [rip+depth]
    mov edi, 61
    call expect_char
    call expr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    lea rdi, [rip+s_stidx]
    call out_cstr
    inc qword ptr [rip+li]
    leave
    ret
ps_ia_arr:
    mov qword ptr [rbp-24], rax
    lea rdi, [rip+s_Larr]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
ps_ia_base:
    lea rdi, [rip+s_push_rax]
    call out_cstr
    inc qword ptr [rip+depth]
    call expr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    lea rdi, [rip+s_lea8]
    call out_cstr
    mov edi, 93
    call expect_char
    lea rdi, [rip+s_push_rax]
    call out_cstr
    inc qword ptr [rip+depth]
    mov edi, 61
    call expect_char
    call expr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    lea rdi, [rip+s_movst]
    call out_cstr
    inc qword ptr [rip+li]
    leave
    ret
ps_deref_assign:
    cmp qword ptr [rip+ngidepth], 0
    je ps_derr
    inc qword ptr [rip+tp]
    call parse_ident
    mov qword ptr [rbp-8], rax
    mov qword ptr [rbp-16], rdx
    mov rdi, rax
    mov rsi, rdx
    call lookup_entry
    cmp rdx, 1
    je ps_derr
    cmp rdx, -1
    je ps_derr
    mov qword ptr [rbp-24], rax
    lea rdi, [rip+s_load]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    lea rdi, [rip+s_push_rax]
    call out_cstr
    inc qword ptr [rip+depth]
    mov edi, 61
    call expect_char
    call expr
    lea rdi, [rip+s_pop_rcx]
    call out_cstr
    dec qword ptr [rip+depth]
    lea rdi, [rip+s_movst]
    call out_cstr
    inc qword ptr [rip+li]
    leave
    ret
ps_derr:
    call dbg_li
    lea rdi, [rip+msg_deref]
    call err_exit
ps_stmt_call:
    inc qword ptr [rip+tp]
    mov qword ptr [rbp-24], 0
ps_sarg:
    call peek_ch
    cmp eax, 41
    je ps_sargdone
    call expr
    lea rdi, [rip+s_push_rax]
    call out_cstr
    inc qword ptr [rip+depth]
    inc qword ptr [rbp-24]
    call peek_ch
    cmp eax, 44
    jne ps_sargdone
    inc qword ptr [rip+tp]
    jmp ps_sarg
ps_sargdone:
    inc qword ptr [rip+tp]
    mov r8, qword ptr [rbp-24]
ps_spop:
    test r8, r8
    jz ps_scall
    dec r8
    lea rdi, [rip+s_pop]
    call out_cstr
    lea rdx, [rip+regtab]
    mov rdi, qword ptr [rdx+r8*8]
    call out_cstr
    lea rdi, [rip+s_lnl]
    call out_cstr
    dec qword ptr [rip+depth]
    jmp ps_spop
ps_scall:
    mov rax, qword ptr [rip+depth]
    test rax, 1
    jz ps_scall_nopad
    lea rdi, [rip+s_sub_rsp8]
    call out_cstr
    jmp ps_scall_do
ps_scall_nopad:
ps_scall_do:
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call emit_call
    mov rax, qword ptr [rip+depth]
    test rax, 1
    jz ps_scall_done
    lea rdi, [rip+s_add_rsp8]
    call out_cstr
ps_scall_done:
    inc qword ptr [rip+li]
    leave
    ret
ps_err:
    call dbg_li
    lea rdi, [rip+msg_undef]
    call err_exit

parse_block:                    # rdi = parent indent
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov qword ptr [rbp-8], rdi
pb_loop:
    call skip_blank
    mov rax, qword ptr [rip+li]
    cmp rax, qword ptr [rip+nlines]
    jae pb_done
    mov rcx, rax
    imul rcx, 24
    lea rdx, [rip+lines]
    add rdx, rcx
    mov rax, qword ptr [rdx+16]
    cmp rax, qword ptr [rbp-8]
    jbe pb_done
    mov rax, qword ptr [rip+li]
    mov qword ptr [rip+rec_li], rax
    lea rax, [rip+pb_after]
    mov qword ptr [rip+rec_jmp], rax
    mov qword ptr [rip+rec_rsp], rsp
    mov qword ptr [rip+rec_rbp], rbp
    mov qword ptr [rip+recover_on], 1
    call parse_stmt
    mov qword ptr [rip+recover_on], 0
pb_after:
    jmp pb_loop
pb_done:
    leave
    ret

# ---------------- top level ----------------
parse_program:
    push rbp
    mov rbp, rsp
pb_outer:
    call skip_blank
    mov rax, qword ptr [rip+li]
    cmp rax, qword ptr [rip+nlines]
    jae pp_done
    mov rcx, rax
    imul rcx, 24
    lea rdx, [rip+lines]
    add rdx, rcx
    mov rax, qword ptr [rdx+16]
    test rax, rax
    jnz pp_err
    call set_tp
pp_dispatch:
    call parse_qident
    mov r8, rax
    mov r9, rdx
    mov rdi, rax
    mov rsi, rdx
    call is_modifier
    test eax, eax
    jz pp_after_mod
    jmp pp_dispatch
pp_after_mod:
    mov qword ptr [rip+pp_tpos], r8
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rip+w_ino]
    call cmp3
    test eax, eax
    jnz pp_func_or_global
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rip+w_lut]
    call cmp3
    test eax, eax
    jnz pp_func_or_global
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rip+w_ude]
    call cmp3
    test eax, eax
    jnz pp_func_or_global
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rip+w_fus]
    call cmp3
    test eax, eax
    jnz pp_func_or_global
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rip+w_nga]
    call cmp3
    test eax, eax
    jnz pp_ext
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rip+w_ngi]
    call cmp3
    test eax, eax
    jz pp_not_ngi
    call skip_ws
    mov rdi, qword ptr [rip+tp]
    movzx eax, byte ptr [rdi]
    cmp al, 58
    je pp_skip_line
    jmp pp_dispatch
pp_skip_line:
    inc qword ptr [rip+li]
    jmp pb_outer
pp_not_ngi:
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rip+w_isa]
    call cmp3
    test eax, eax
    jnz pp_isa
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rip+w_nhl]
    call cmp3
    test eax, eax
    jnz pp_isa
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rip+w_qam]
    call cmp3
    test eax, eax
    jnz pp_isa
    mov rdi, r8
    mov rsi, r9
    lea rdx, [rip+w_qoq]
    call cmp3
    test eax, eax
    jnz pp_isa
    jmp pp_err
pp_isa:
    mov rax, qword ptr [rip+li]
pp_isa_skip:
    inc rax
    cmp rax, qword ptr [rip+nlines]
    jae pp_isa_done
    mov rcx, rax
    imul rcx, 24
    lea rdx, [rip+lines]
    mov rcx, qword ptr [rdx+rcx+16]
    test rcx, rcx
    jz pp_isa_done
    jmp pp_isa_skip
pp_isa_done:
    mov qword ptr [rip+li], rax
    jmp pb_outer
pp_ext:
    inc qword ptr [rip+li]
    jmp pb_outer
pp_func_or_global:
    mov rax, qword ptr [rip+pp_tpos]
    mov qword ptr [rip+tp], rax
    call parse_ident
    call skip_ws
    mov rdi, qword ptr [rip+tp]
    cmp rdi, qword ptr [rip+tpend]
    jae pp_func
    movzx eax, byte ptr [rdi]
    cmp al, 91
    je pp_garr_line
    call parse_ident
    call skip_ws
    mov rdi, qword ptr [rip+tp]
    cmp rdi, qword ptr [rip+tpend]
    jae pp_func
    movzx eax, byte ptr [rdi]
    cmp al, 91
    je pp_garr_line
    jmp pp_func
pp_garr_line:
    inc qword ptr [rip+li]
    jmp pb_outer
pp_func:
    mov rax, qword ptr [rip+pp_tpos]
    mov qword ptr [rip+tp], rax
    call parse_ident
    call skip_ws
ppf_stars:
    mov rdi, qword ptr [rip+tp]
    movzx eax, byte ptr [rdi]
    cmp al, 42
    jne ppf_nostar
    inc qword ptr [rip+tp]
    jmp ppf_stars
ppf_nostar:
    call parse_func
    jmp pb_outer
pp_done:
    leave
    ret
pp_err:
    call dbg_li
    lea rdi, [rip+msg_err]
    call err_exit

parse_func:
    push rbp
    mov rbp, rsp
    sub rsp, 64
    mov qword ptr [rip+nloc], 0
    mov qword ptr [rip+nsym], 0
    call parse_ident
    mov qword ptr [rbp-8], rax
    mov qword ptr [rbp-16], rdx
    lea rdi, [rip+s_globl]
    call out_cstr
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call out_str
    lea rdi, [rip+s_lnl]
    call out_cstr
    lea rdi, [rip+s_und]
    call out_cstr
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call out_str
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    lea rdi, [rip+s_prologue]
    call out_cstr
    mov rax, qword ptr [rip+outpos]
    mov qword ptr [rip+frame_pos], rax
    lea rdi, [rip+s_prologue_pad]
    call out_cstr
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_main4]
    call cmp4
    test eax, eax
    jz pf_no_capture
    lea rdi, [rip+s_save_ina]
    call out_cstr
    lea rdi, [rip+s_save_tho]
    call out_cstr
pf_no_capture:
    mov edi, 40
    call expect_char
pf_ploop:
    call peek_ch
    cmp eax, 41
    je pf_pdone
    call parse_ident
    mov qword ptr [rbp-32], rax
    mov qword ptr [rbp-40], rdx
    mov rdi, rax
    mov rsi, rdx
    lea rdx, [rip+w_isa]
    call cmp3
    test eax, eax
    jnz pf_isa_param
    mov qword ptr [rip+regw], 0
    mov rdi, qword ptr [rbp-32]
    mov rsi, qword ptr [rbp-40]
    lea rdx, [rip+w_ino]
    call cmp3
    test eax, eax
    jz pf_w_fus
    mov qword ptr [rip+regw], 1
    jmp pf_stars
pf_w_fus:
    mov rdi, qword ptr [rbp-32]
    mov rsi, qword ptr [rbp-40]
    lea rdx, [rip+w_fus]
    call cmp3
    test eax, eax
    jz pf_stars
    mov qword ptr [rip+regw], 2
pf_stars:
    call peek_ch
    cmp eax, 42
    jne pf_stars_done
    inc qword ptr [rip+tp]
    jmp pf_stars
pf_stars_done:
    call parse_ident
    mov qword ptr [rbp-8], rax
    mov qword ptr [rbp-16], rdx
    mov rdi, rax
    mov rsi, rdx
    call register_local
    mov qword ptr [rbp-24], rax
    inc qword ptr [rip+nloc]
    lea rdi, [rip+s_store_reg]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_comma]
    call out_cstr
    mov rax, qword ptr [rip+nloc]
    dec rax
    cmp rax, 6
    jb pf_regok
    call dbg_li
    lea rdi, [rip+msg_6]
    call err_exit
pf_regok:
    lea rdx, [rip+regtab]
    mov rdi, qword ptr [rdx+rax*8]
    call out_cstr
    lea rdi, [rip+s_lnl]
    call out_cstr
    call peek_ch
    cmp eax, 44
    jne pf_pdone
    inc qword ptr [rip+tp]
    jmp pf_ploop
pf_isa_param:
    call parse_ident
    mov rdi, rax
    mov rsi, rdx
    call find_struct
    cmp rax, -1
    je pf_perr
    mov qword ptr [rbp-48], rax
    mov qword ptr [rbp-56], 0
    call skip_ws
pf_isa_stars:
    mov rdi, qword ptr [rip+tp]
    movzx eax, byte ptr [rdi]
    cmp al, 42
    jne pf_isa_nostars
    inc qword ptr [rip+tp]
    inc qword ptr [rbp-56]
    jmp pf_isa_stars
pf_isa_nostars:
    call parse_ident
    mov qword ptr [rbp-8], rax
    mov qword ptr [rbp-16], rdx
    mov rdi, rax
    mov rsi, rdx
    call register_local
    mov qword ptr [rbp-24], rax
    mov rax, qword ptr [rip+nsym]
    dec rax
    mov qword ptr [rbp-32], rax
    lea r8, [rip+lockind]
    cmp qword ptr [rbp-56], 0
    jne pf_isa_ptr
    mov qword ptr [r8+rax*8], 2
    jmp pf_isa_sidx
pf_isa_ptr:
    mov qword ptr [r8+rax*8], 3
    inc qword ptr [rip+nloc]
pf_isa_sidx:
    lea r8, [rip+locsidx]
    mov rdx, qword ptr [rbp-48]
    mov qword ptr [r8+rax*8], rdx
    cmp qword ptr [rbp-56], 0
    jne pf_isa_regemit
    mov rcx, qword ptr [rbp-48]
    lea r8, [rip+stsize]
    mov rcx, qword ptr [r8+rcx*8]
    add qword ptr [rip+nloc], rcx
pf_isa_regemit:
    lea rdi, [rip+s_store_reg]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    call out_num
    lea rdi, [rip+s_comma]
    call out_cstr
    mov rax, qword ptr [rbp-32]
    cmp rax, 6
    jb pf_regok2
    call dbg_li
    lea rdi, [rip+msg_6]
    call err_exit
pf_regok2:
    lea rdx, [rip+regtab]
    mov rdi, qword ptr [rdx+rax*8]
    call out_cstr
    lea rdi, [rip+s_lnl]
    call out_cstr
    cmp qword ptr [rbp-56], 0
    jne pf_isa_nocopy
    lea rdi, [rip+s_movraxreg]
    call out_cstr
    mov rax, qword ptr [rbp-32]
    lea rdx, [rip+regtab]
    mov rdi, qword ptr [rdx+rax*8]
    call out_cstr
    lea rdi, [rip+s_lnl]
    call out_cstr
    mov rcx, qword ptr [rbp-48]
    lea r8, [rip+stsize]
    mov rax, qword ptr [r8+rcx*8]
    mov qword ptr [rbp-56], rax
    mov qword ptr [rbp-64], 0
pf_copy_loop:
    mov rax, qword ptr [rbp-64]
    cmp rax, qword ptr [rbp-56]
    jae pf_isa_nocopy
    shl rax, 3
    mov qword ptr [rbp-40], rax
    lea rdi, [rip+s_movrdxsrc]
    call out_cstr
    mov rdi, qword ptr [rbp-40]
    call out_num
    lea rdi, [rip+s_closebr]
    call out_cstr
    lea rdi, [rip+s_movdst]
    call out_cstr
    mov rdi, qword ptr [rbp-24]
    add rdi, qword ptr [rbp-40]
    call out_num
    lea rdi, [rip+s_fostore_dx]
    call out_cstr
    inc qword ptr [rbp-64]
    jmp pf_copy_loop
pf_isa_nocopy:
    call peek_ch
    cmp eax, 44
    jne pf_pdone
    inc qword ptr [rip+tp]
    jmp pf_ploop
pf_perr:
    call dbg_li
    lea rdi, [rip+msg_err]
    call err_exit

pf_pdone:
    mov edi, 41
    call expect_char
    mov edi, 58
    call expect_char
    mov rax, qword ptr [rip+li]
    mov qword ptr [rbp-24], rax
    inc qword ptr [rip+li]
    mov rax, qword ptr [rbp-24]
    imul rax, 24
    lea rdx, [rip+lines]
    mov rdi, qword ptr [rdx+rax+16]
    call parse_block
    mov rax, qword ptr [rip+nloc]
    shl rax, 3
    add rax, 64
    cmp rax, 256
    jae pf_size_ok
    mov rax, 256
pf_size_ok:
    add rax, 15
    and rax, -16
    mov rdi, rax
    mov rsi, qword ptr [rip+frame_pos]
    call patch_frame
    lea rdi, [rip+s_leave_ret]
    call out_cstr
    mov qword ptr [rip+nloc], 0
    mov qword ptr [rip+nsym], 0
    leave
    ret


# ---------------- name tables / externs ----------------
parse_qident:                   # rax=ptr rdx=len (may contain dots)
    push rbp
    mov rbp, rsp
    sub rsp, 16
    call parse_ident
    mov qword ptr [rbp-8], rax
    mov qword ptr [rbp-16], rdx
pq_loop:
    call skip_ws
    mov rdi, qword ptr [rip+tp]
    cmp rdi, qword ptr [rip+tpend]
    jae pq_done
    movzx eax, byte ptr [rdi]
    cmp al, 46
    jne pq_done
    inc qword ptr [rip+tp]
    call parse_ident
    add rax, rdx
    sub rax, qword ptr [rbp-8]
    mov qword ptr [rbp-16], rax
    jmp pq_loop
pq_done:
    mov rax, qword ptr [rbp-8]
    mov rdx, qword ptr [rbp-16]
    leave
    ret

add_fn:                         # rdi=ptr rsi=len
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    lea rdx, [rip+fnnames]
    lea rcx, [rip+fnlens]
    mov r8, qword ptr [rip+fnn]
    call check_rep
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    mov rdx, qword ptr [rip+fnn]
    mov rcx, rdx
    imul rcx, 8
    lea r8, [rip+fnnames]
    mov qword ptr [r8+rcx], rdi
    lea r8, [rip+fnlens]
    mov qword ptr [r8+rcx], rsi
    inc qword ptr [rip+fnn]
    leave
    ret

add_ext:                        # rdi=ptr rsi=len
    mov rdx, qword ptr [rip+exn]
    mov rcx, rdx
    imul rcx, 8
    lea r8, [rip+exnames]
    mov qword ptr [r8+rcx], rdi
    lea r8, [rip+exlens]
    mov qword ptr [r8+rcx], rsi
    inc qword ptr [rip+exn]
    ret

find_struct:                    # rdi=ptr rsi=len -> rax=idx or -1
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    xor r9, r9
fy_loop:
    cmp r9, qword ptr [rip+stn]
    jae fy_no
    mov rdx, r9
    imul rdx, 8
    lea r8, [rip+stlens]
    mov rax, qword ptr [r8+rdx]
    cmp rax, qword ptr [rbp-16]
    jne fy_next
    lea r8, [rip+stnames]
    mov r10, qword ptr [r8+rdx]
    xor rcx, rcx
fy_bl:
    cmp rcx, qword ptr [rbp-16]
    jae fy_yes
    mov al, byte ptr [r10+rcx]
    mov rdx, qword ptr [rbp-8]
    cmp al, byte ptr [rdx+rcx]
    jne fy_next
    inc rcx
    jmp fy_bl
fy_yes:
    mov rax, r9
    leave
    ret
fy_next:
    inc r9
    jmp fy_loop
fy_no:
    mov rax, -1
    leave
    ret

add_struct:                     # rdi=ptr rsi=len -> rax=idx
    mov rdx, qword ptr [rip+stn]
    mov rcx, rdx
    imul rcx, 8
    lea r8, [rip+stnames]
    mov qword ptr [r8+rcx], rdi
    lea r8, [rip+stlens]
    mov qword ptr [r8+rcx], rsi
    lea r8, [rip+stfcount]
    mov qword ptr [r8+rcx], 0
    lea r8, [rip+stunion]
    mov r9, qword ptr [rip+in_union]
    mov qword ptr [r8+rcx], r9
    lea r8, [rip+stsize]
    mov qword ptr [r8+rcx], 0
    mov qword ptr [rip+in_union], 0
    inc qword ptr [rip+stn]
    mov rax, rdx
    ret

add_field:                      # rdi=sidx rsi=ptr rdx=len -> rax=offset
    mov rcx, rdi
    imul rcx, 8
    lea r8, [rip+stfcount]
    mov rax, qword ptr [r8+rcx]
    mov r9, rax
    imul r9, 8
    mov r10, rdi
    imul r10, 128
    add r9, r10
    lea r8, [rip+stfnames]
    mov qword ptr [r8+r9], rsi
    lea r8, [rip+stflens]
    mov qword ptr [r8+r9], rdx
    imul rax, rax, 8
    mov r11, rax
    lea r8, [rip+stunion]
    cmp qword ptr [r8+rcx], 0
    je af_storeoff
    xor r11, r11
af_storeoff:
    lea r8, [rip+stfoffs]
    mov qword ptr [r8+r9], r11
    lea r8, [rip+stfcount]
    inc qword ptr [r8+rcx]
    mov rax, r11
    ret

find_const:                     # rdi=ptr rsi=len -> rax=value, rdx=1 找到
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    xor r9, r9
fc_loop:
    cmp r9, qword ptr [rip+cn]
    jae fc_no
    mov rax, r9
    imul rax, 8
    lea r8, [rip+clens]
    mov rdx, qword ptr [r8+rax]
    cmp rdx, qword ptr [rbp-16]
    jne fc_next
    lea r8, [rip+cnames]
    mov rdi, qword ptr [r8+rax]
    xor rcx, rcx
fc_bl:
    cmp rcx, qword ptr [rbp-16]
    jae fc_yes
    mov al, byte ptr [rdi+rcx]
    mov rdx, qword ptr [rbp-8]
    cmp al, byte ptr [rdx+rcx]
    jne fc_next
    inc rcx
    jmp fc_bl
fc_yes:
    mov rax, r9
    imul rax, 8
    lea r8, [rip+cvals]
    mov rax, qword ptr [r8+rax]
    mov rdx, 1
    leave
    ret
fc_next:
    inc r9
    jmp fc_loop
fc_no:
    xor eax, eax
    xor edx, edx
    leave
    ret

check_rep:                      # rdi=ptr rsi=len rdx=names rcx=lens r8=count
    push rbp
    mov rbp, rsp
    sub rsp, 48
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    mov qword ptr [rbp-24], rdx
    mov qword ptr [rbp-32], rcx
    mov qword ptr [rbp-40], r8
    xor r9, r9
cd_loop:
    cmp r9, qword ptr [rbp-40]
    jae cd_done
    mov rax, r9
    imul rax, 8
    mov rdx, qword ptr [rbp-32]
    mov rax, qword ptr [rdx+rax]
    cmp rax, qword ptr [rbp-16]
    jne cd_next
    mov rdx, qword ptr [rbp-24]
    mov rax, r9
    imul rax, 8
    mov rdi, qword ptr [rdx+rax]
    xor rcx, rcx
cd_bl:
    cmp rcx, qword ptr [rbp-16]
    jae cd_hit
    mov al, byte ptr [rdi+rcx]
    mov rdx, qword ptr [rbp-8]
    cmp al, byte ptr [rdx+rcx]
    jne cd_next
    inc rcx
    jmp cd_bl
cd_hit:
    lea rdi, [rip+msg_rep]
    call err_exit
cd_next:
    inc r9
    jmp cd_loop
cd_done:
    leave
    ret

find_alias:                     # rdi=ptr rsi=len -> rax=idx or -1
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    xor r9, r9
fa_loop:
    cmp r9, qword ptr [rip+aln]
    jae fa_no
    mov rax, r9
    imul rax, 8
    lea r8, [rip+allens]
    mov rdx, qword ptr [r8+rax]
    cmp rdx, qword ptr [rbp-16]
    jne fa_next
    lea r8, [rip+alnames]
    mov rdi, qword ptr [r8+rax]
    xor rcx, rcx
fa_bl:
    cmp rcx, qword ptr [rbp-16]
    jae fa_yes
    mov al, byte ptr [rdi+rcx]
    mov rdx, qword ptr [rbp-8]
    cmp al, byte ptr [rdx+rcx]
    jne fa_next
    inc rcx
    jmp fa_bl
fa_yes:
    mov rax, r9
    leave
    ret
fa_next:
    inc r9
    jmp fa_loop
fa_no:
    mov rax, -1
    leave
    ret

find_field:                     # rdi=sidx rsi=ptr rdx=len -> rax=offset or -1
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov qword ptr [rbp-8], rsi
    mov qword ptr [rbp-16], rdx
    mov rax, rdi
    imul rax, 128
    mov r11, rax
    mov rcx, rdi
    imul rcx, 8
    lea r8, [rip+stfcount]
    mov r10, qword ptr [r8+rcx]
    xor r9, r9
ff2_loop:
    cmp r9, r10
    jae ff2_no
    mov rax, r9
    imul rax, 8
    add rax, r11
    lea r8, [rip+stflens]
    mov rdx, qword ptr [r8+rax]
    cmp rdx, qword ptr [rbp-16]
    jne ff2_next
    lea r8, [rip+stfnames]
    mov rdi, qword ptr [r8+rax]
    xor rcx, rcx
ff2_bl:
    cmp rcx, qword ptr [rbp-16]
    jae ff2_yes
    mov al, byte ptr [rdi+rcx]
    mov rdx, qword ptr [rbp-8]
    cmp al, byte ptr [rdx+rcx]
    jne ff2_next
    inc rcx
    jmp ff2_bl
ff2_yes:
    mov rax, r9
    imul rax, rax, 8
    add rax, r11
    lea r8, [rip+stfoffs]
    mov rax, qword ptr [r8+rax]
    leave
    ret
ff2_next:
    inc r9
    jmp ff2_loop
ff2_no:
    mov rax, -1
    leave
    ret

add_global:                     # rdi=ptr rsi=len rdx=id
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    mov qword ptr [rbp-24], rdx
    lea rdx, [rip+gnames]
    lea rcx, [rip+glens]
    mov r8, qword ptr [rip+gn]
    call check_rep
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    mov rdx, qword ptr [rbp-24]
    mov rcx, qword ptr [rip+gn]
    mov r8, rcx
    imul r8, 8
    lea rax, [rip+gnames]
    mov qword ptr [rax+r8], rdi
    lea rax, [rip+glens]
    mov qword ptr [rax+r8], rsi
    lea rax, [rip+garr]
    mov qword ptr [rax+r8], rdx
    lea rax, [rip+gk]
    mov qword ptr [rax+r8], 1
    lea rax, [rip+gstride]
    mov qword ptr [rax+r8], 0
    inc qword ptr [rip+gn]
    leave
    ret

find_sym:                       # rdi=ptr rsi=len rdx=names rcx=lens r8=count -> eax
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    mov qword ptr [rbp-24], rdx
    mov qword ptr [rbp-32], rcx
    xor r9, r9
fs_loop:
    cmp r9, r8
    jae fs_no
    mov rax, qword ptr [rbp-32]
    mov r10, qword ptr [rax+r9*8]
    cmp r10, qword ptr [rbp-16]
    jne fs_next
    mov rax, qword ptr [rbp-24]
    mov r10, qword ptr [rax+r9*8]
    xor rcx, rcx
fs_bl:
    cmp rcx, qword ptr [rbp-16]
    jae fs_yes
    mov al, byte ptr [r10+rcx]
    mov rdx, qword ptr [rbp-8]
    cmp al, byte ptr [rdx+rcx]
    jne fs_next
    inc rcx
    jmp fs_bl
fs_yes:
    mov eax, 1
    leave
    ret
fs_next:
    inc r9
    jmp fs_loop
fs_no:
    xor eax, eax
    leave
    ret

is_fn:                          # rdi=ptr rsi=len -> eax
    lea rdx, [rip+fnnames]
    lea rcx, [rip+fnlens]
    mov r8, qword ptr [rip+fnn]
    jmp find_sym

is_ext:
    lea rdx, [rip+exnames]
    lea rcx, [rip+exlens]
    mov r8, qword ptr [rip+exn]
    jmp find_sym

is_modifier:                    # rdi=ptr rsi=len -> eax
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    lea rdx, [rip+w_elu]
    call cmp3
    test eax, eax
    jnz im_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_col]
    call cmp3
    test eax, eax
    jnz im_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_lah]
    call cmp3
    test eax, eax
    jnz im_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_ato]
    call cmp3
    test eax, eax
    jnz im_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_pac]
    call cmp3
    test eax, eax
    jnz im_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_qon]
    call cmp3
    test eax, eax
    jnz im_yes
    xor eax, eax
    leave
    ret
im_yes:
    mov eax, 1
    leave
    ret

# 浮点内建（SSE）：参数已经在 rdi/rsi，结果回 rax（位型仍走整数寄存器，和 stage0 的模型一致）
emit_sse:                       # rdi=ptr rsi=len -> eax=1 表示已内联发射
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    lea rdx, [rip+w_engeza]
    call cmp3
    test eax, eax
    jnz sse_add
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_susa]
    call cmp3
    test eax, eax
    jnz sse_sub
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_phinda]
    call cmp3
    test eax, eax
    jnz sse_mul
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_hlukanisa]
    call cmp3
    test eax, eax
    jnz sse_div
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_nega]
    call cmp3
    test eax, eax
    jnz sse_neg
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_fanisa]
    call cmp3
    test eax, eax
    jnz sse_cmp
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_guqula]
    call cmp3
    test eax, eax
    jnz sse_i2f
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_phendula]
    call cmp3
    test eax, eax
    jnz sse_f2i
    xor eax, eax
    leave
    ret
sse_add:
    lea rdi, [rip+sse_ff_add]
    jmp sse_emit
sse_sub:
    lea rdi, [rip+sse_ff_sub]
    jmp sse_emit
sse_mul:
    lea rdi, [rip+sse_ff_mul]
    jmp sse_emit
sse_div:
    lea rdi, [rip+sse_ff_div]
    jmp sse_emit
sse_neg:
    lea rdi, [rip+sse_f_neg]
    jmp sse_emit
sse_cmp:
    lea rdi, [rip+sse_f_cmp]
    jmp sse_emit
sse_i2f:
    lea rdi, [rip+sse_i2f_s]
    jmp sse_emit
sse_f2i:
    lea rdi, [rip+sse_f2i_s]
    jmp sse_emit
sse_emit:                       # rdi=代码串；浮点结果要记 exfp
    call out_cstr
    lea rdx, [rip+sse_f_cmp]
    cmp rdi, rdx
    je sse_nof
    lea rdx, [rip+sse_f2i_s]
    cmp rdi, rdx
    je sse_nof
    mov qword ptr [rip+exfp], 1
    mov eax, 1
    leave
    ret
sse_nof:
    mov qword ptr [rip+exfp], 0
    mov eax, 1
    leave
    ret

emit_call:                      # rdi=ptr rsi=len -> resolve and emit call
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    call is_builtin
    test eax, eax
    jnz ec_ok
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call is_fn
    test eax, eax
    jz ec_try_ext
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call find_fn_idx
    cmp rax, -1
    je ec_ok
    lea rdx, [rip+fnflags]
    cmp qword ptr [rdx+rax*8], 0
    je ec_ok
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call warn_dep
    jmp ec_ok
ec_try_ext:
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call is_ext
    test eax, eax
    jz ec_undef
    cmp qword ptr [rip+ngidepth], 0
    je ec_exterr
ec_ok:
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    call emit_sym
    leave
    ret
ec_undef:
    call dbg_li
    lea rdi, [rip+msg_undef]
    call err_exit
ec_exterr:
    call dbg_li
    lea rdi, [rip+msg_ext]
    call err_exit

find_fn_idx:                    # rdi=ptr rsi=len -> rax=idx or -1
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    xor r9, r9
ff_loop:
    cmp r9, qword ptr [rip+fnn]
    jae ff_no
    mov rdx, r9
    imul rdx, 8
    lea r8, [rip+fnlens]
    mov rax, qword ptr [r8+rdx]
    cmp rax, qword ptr [rbp-16]
    jne ff_next
    lea r8, [rip+fnnames]
    mov r10, qword ptr [r8+rdx]
    xor rcx, rcx
ff_bl:
    cmp rcx, qword ptr [rbp-16]
    jae ff_yes
    mov al, byte ptr [r10+rcx]
    mov rdx, qword ptr [rbp-8]
    cmp al, byte ptr [rdx+rcx]
    jne ff_next
    inc rcx
    jmp ff_bl
ff_yes:
    mov rax, r9
    leave
    ret
ff_next:
    inc r9
    jmp ff_loop
ff_no:
    mov rax, -1
    leave
    ret

warn_dep:                       # rdi=ptr rsi=len
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov r8, qword ptr [rip+li]
    inc r8
    mov rcx, rdi
    mov edx, esi
    lea rsi, [rip+fmt_dep]
    mov edi, 2
    xor eax, eax
    call _dprintf
    leave
    ret

is_builtin:                     # rdi=ptr rsi=len -> eax
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    lea rdx, [rip+w_bal]
    call cmp3
    test eax, eax
    jnz ib_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_bha]
    call cmp3
    test eax, eax
    jnz ib_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_cha]
    call cmp3
    test eax, eax
    jnz ib_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_nud]
    call cmp3
    test eax, eax
    jnz ib_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_bud]
    call cmp3
    test eax, eax
    jnz ib_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_aeq]
    call cmp3
    test eax, eax
    jnz ib_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_hla]
    call cmp3
    test eax, eax
    jnz ib_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_imi]
    call cmp3
    test eax, eax
    jnz ib_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_khi]
    call cmp3
    test eax, eax
    jnz ib_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_fak]
    call cmp3
    test eax, eax
    jnz ib_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_fra]
    call cmp3
    test eax, eax
    jnz ib_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_guq]
    call cmp3
    test eax, eax
    jnz ib_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_phe]
    call cmp3
    test eax, eax
    jnz ib_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_ina]
    call cmp3
    test eax, eax
    jnz ib_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_tho]
    call cmp3
    test eax, eax
    jnz ib_yes
    mov rdi, qword ptr [rbp-8]
    mov rsi, qword ptr [rbp-16]
    lea rdx, [rip+w_bek]
    call cmp3
    test eax, eax
    jnz ib_yes
    xor eax, eax
    leave
    ret
ib_yes:
    mov eax, 1
    leave
    ret

emit_sym:                       # rdi=ptr rsi=len -> "  call _name\n" with dots as underscores
    mov r8, rdi
    mov r11, rsi
    xor r10, r10
    lea rdi, [rip+s_call]
    call out_cstr
esym_loop:
    cmp r10, r11
    jae esym_done
    movzx eax, byte ptr [r8+r10]
    cmp al, 46
    jne esym_c
    mov al, 95
esym_c:
    mov edi, eax
    call out_char
    inc r10
    jmp esym_loop
esym_done:
    lea rdi, [rip+s_lnl]
    call out_cstr
    ret

scan_defs:                      # collect function names and extern declarations
    push rbp
    mov rbp, rsp
    sub rsp, 64
    mov qword ptr [rbp-8], 0
sd_loop:
    mov rax, qword ptr [rbp-8]
    cmp rax, qword ptr [rip+nlines]
    jae sd_done
    mov qword ptr [rip+li], rax
    call set_tp
    call skip_ws
    mov rax, qword ptr [rip+li]
    imul rax, 24
    lea rdx, [rip+lines]
    mov rax, qword ptr [rdx+rax+16]
    test rax, rax
    jnz sd_next
    mov rdi, qword ptr [rip+tp]
    cmp rdi, qword ptr [rip+tpend]
    jae sd_next
    movzx eax, byte ptr [rdi]
    cmp al, 35
    je sd_next
    call parse_ident
    mov qword ptr [rbp-16], rax
    mov qword ptr [rbp-24], rdx
    mov qword ptr [rbp-32], 0
sd_word:
    mov rdi, qword ptr [rbp-16]
    mov rsi, qword ptr [rbp-24]
    call is_modifier
    test eax, eax
    jz sd_word_done
    mov rdi, qword ptr [rbp-16]
    mov rsi, qword ptr [rbp-24]
    lea rdx, [rip+w_lah]
    call cmp3
    test eax, eax
    jz sd_not_dep
    mov qword ptr [rbp-32], 1
sd_not_dep:
    call parse_ident
    mov qword ptr [rbp-16], rax
    mov qword ptr [rbp-24], rdx
    jmp sd_word
sd_word_done:
    mov rdi, qword ptr [rbp-16]
    mov rsi, qword ptr [rbp-24]
    lea rdx, [rip+w_ino]
    call cmp3
    test eax, eax
    jnz sd_def_or_global
    mov rdi, qword ptr [rbp-16]
    mov rsi, qword ptr [rbp-24]
    lea rdx, [rip+w_lut]
    call cmp3
    test eax, eax
    jnz sd_def_or_global
    mov rdi, qword ptr [rbp-16]
    mov rsi, qword ptr [rbp-24]
    lea rdx, [rip+w_ude]
    call cmp3
    test eax, eax
    jnz sd_def_or_global
    mov rdi, qword ptr [rbp-16]
    mov rsi, qword ptr [rbp-24]
    lea rdx, [rip+w_fus]
    call cmp3
    test eax, eax
    jnz sd_def_or_global
    mov rdi, qword ptr [rbp-16]
    mov rsi, qword ptr [rbp-24]
    lea rdx, [rip+w_nga]
    call cmp3
    test eax, eax
    jnz sd_ext
    mov rdi, qword ptr [rbp-16]
    mov rsi, qword ptr [rbp-24]
    lea rdx, [rip+w_isa]
    call cmp3
    test eax, eax
    jnz sd_isa
    mov rdi, qword ptr [rbp-16]
    mov rsi, qword ptr [rbp-24]
    lea rdx, [rip+w_nhl]
    call cmp3
    test eax, eax
    jz sd_after_nhl
    mov qword ptr [rip+in_union], 1
    jmp sd_isa
sd_after_nhl:
    mov rdi, qword ptr [rbp-16]
    mov rsi, qword ptr [rbp-24]
    lea rdx, [rip+w_qam]
    call cmp3
    test eax, eax
    jz sd_try_qoq
    jmp sd_alias
sd_try_qoq:
    mov rdi, qword ptr [rbp-16]
    mov rsi, qword ptr [rbp-24]
    lea rdx, [rip+w_qoq]
    call cmp3
    test eax, eax
    jz sd_try_ngi
    jmp sd_enum
sd_try_ngi:
    mov rdi, qword ptr [rbp-16]
    mov rsi, qword ptr [rbp-24]
    lea rdx, [rip+w_ngi]
    call cmp3
    test eax, eax
    jz sd_after_qam
    call parse_ident
    call skip_ws
sd_ngi_stars:
    mov rdi, qword ptr [rip+tp]
    movzx eax, byte ptr [rdi]
    cmp al, 42
    jne sd_ngi_name
    inc qword ptr [rip+tp]
    jmp sd_ngi_stars
sd_ngi_name:
    call parse_ident
    mov rdi, rax
    mov rsi, rdx
    call add_fn
    mov rax, qword ptr [rip+fnn]
    dec rax
    lea rdx, [rip+fnflags]
    mov qword ptr [rdx+rax*8], 0
    jmp sd_next
sd_after_qam:
    jmp sd_next
sd_def_or_global:
    call skip_ws
    mov rdi, qword ptr [rip+tp]
    cmp rdi, qword ptr [rip+tpend]
    jae sd_qam
    movzx eax, byte ptr [rdi]
    cmp al, 91
    je sd_garr_br
    call parse_ident
    mov qword ptr [rbp-16], rax
    mov qword ptr [rbp-24], rdx
    call skip_ws
    mov rdi, qword ptr [rip+tp]
    cmp rdi, qword ptr [rip+tpend]
    jae sd_def_named
    movzx eax, byte ptr [rdi]
    cmp al, 91
    jne sd_def_named
    inc qword ptr [rip+tp]
    call parse_number
    mov qword ptr [rbp-32], rax
    mov edi, 93
    call expect_char
    mov rax, qword ptr [rip+narr]
    mov qword ptr [rbp-40], rax
    inc qword ptr [rip+narr]
    lea rdx, [rip+arrsizes]
    mov rcx, qword ptr [rbp-32]
    shl rcx, 3
    mov qword ptr [rdx+rax*8], rcx
    mov rdi, qword ptr [rbp-16]
    mov rsi, qword ptr [rbp-24]
    mov rdx, qword ptr [rbp-40]
    call add_global
    jmp sd_next
sd_def_named:
    mov rdi, qword ptr [rbp-16]
    mov rsi, qword ptr [rbp-24]
    call add_fn
    mov rax, qword ptr [rip+fnn]
    dec rax
    lea rdx, [rip+fnflags]
    mov rcx, qword ptr [rbp-32]
    mov qword ptr [rdx+rax*8], rcx
    mov qword ptr [rbp-32], 0
    jmp sd_next
sd_garr_br:
    inc qword ptr [rip+tp]
    call parse_number
    mov qword ptr [rbp-32], rax
    mov edi, 93
    call expect_char
    call parse_ident
    mov qword ptr [rbp-16], rax
    mov qword ptr [rbp-24], rdx
    mov rax, qword ptr [rip+narr]
    mov qword ptr [rbp-40], rax
    inc qword ptr [rip+narr]
    lea rdx, [rip+arrsizes]
    mov rcx, qword ptr [rbp-32]
    shl rcx, 3
    mov qword ptr [rdx+rax*8], rcx
    mov rdi, qword ptr [rbp-16]
    mov rsi, qword ptr [rbp-24]
    mov rdx, qword ptr [rbp-40]
    call add_global
    jmp sd_next
sd_qam:
    call parse_ident
sd_def_from_name:
    mov rdi, rax
    mov rsi, rdx
    call add_fn
    mov rax, qword ptr [rip+fnn]
    dec rax
    lea rdx, [rip+fnflags]
    mov rcx, qword ptr [rbp-32]
    mov qword ptr [rdx+rax*8], rcx
    mov qword ptr [rbp-32], 0
    jmp sd_next
sd_isa:
    call parse_ident
    mov qword ptr [rbp-16], rax
    mov qword ptr [rbp-24], rdx
    call skip_ws
    mov rdi, qword ptr [rip+tp]
    cmp byte ptr [rdi], 58
    je sd_isa_qam
    cmp byte ptr [rdi], 91
    je sd_isa_garr_br
    call parse_ident
    mov qword ptr [rbp-48], rax
    mov qword ptr [rbp-40], rdx
    call skip_ws
    mov rdi, qword ptr [rip+tp]
    cmp byte ptr [rdi], 91
    jne sd_next
    inc qword ptr [rip+tp]
    call parse_number
    mov qword ptr [rbp-32], rax
    mov edi, 93
    call expect_char
    jmp sd_isa_garr_body
sd_isa_garr_br:
    inc qword ptr [rip+tp]
    call parse_number
    mov qword ptr [rbp-32], rax
    mov edi, 93
    call expect_char
    call parse_ident
    mov qword ptr [rbp-48], rax
    mov qword ptr [rbp-40], rdx
sd_isa_garr_body:
    mov rdi, qword ptr [rbp-16]
    mov rsi, qword ptr [rbp-24]
    call find_struct
    cmp rax, -1
    je sd_next
    mov qword ptr [rbp-16], rax
    mov rax, qword ptr [rip+narr]
    mov qword ptr [rbp-24], rax
    inc qword ptr [rip+narr]
    mov rcx, qword ptr [rbp-16]
    lea r8, [rip+stsize]
    mov rdx, qword ptr [r8+rcx*8]
    mov rcx, qword ptr [rbp-32]
    imul rcx, rdx
    shl rcx, 3
    lea r8, [rip+arrsizes]
    mov rax, qword ptr [rbp-24]
    mov qword ptr [r8+rax*8], rcx
    mov rdi, qword ptr [rbp-48]
    mov rsi, qword ptr [rbp-40]
    mov rdx, qword ptr [rbp-24]
    call add_global
    mov rax, qword ptr [rbp-24]
    lea r8, [rip+gk]
    mov qword ptr [r8+rax*8], 6
    mov rcx, qword ptr [rbp-16]
    lea r8, [rip+gsidx]
    mov qword ptr [r8+rax*8], rcx
    lea r8, [rip+stsize]
    mov rdx, qword ptr [r8+rcx*8]
    lea r8, [rip+gstride]
    mov qword ptr [r8+rax*8], rdx
    jmp sd_next
sd_isa_qam:
    mov rdi, qword ptr [rbp-16]
    mov rsi, qword ptr [rbp-24]
    call add_struct
    mov qword ptr [rbp-40], rax
sd_isa_loop:
    mov rax, qword ptr [rbp-8]
    inc rax
    cmp rax, qword ptr [rip+nlines]
    jae sd_isa_done
    mov rcx, rax
    imul rcx, 24
    lea rdx, [rip+lines]
    mov rcx, qword ptr [rdx+rcx+16]
    test rcx, rcx
    jz sd_isa_done
    mov qword ptr [rbp-8], rax
    mov qword ptr [rip+li], rax
    call set_tp
    call parse_ident
    call skip_ws
sdl_stars:
    mov rdi, qword ptr [rip+tp]
    cmp rdi, qword ptr [rip+tpend]
    jae sdl_nostar
    movzx eax, byte ptr [rdi]
    cmp al, 42
    jne sdl_nostar
    inc qword ptr [rip+tp]
    jmp sdl_stars
sdl_nostar:
    call parse_ident
    mov rsi, rax
    mov rdi, qword ptr [rbp-40]
    call add_field
    jmp sd_isa_loop
sd_isa_done:
    mov rax, qword ptr [rbp-40]
    mov rcx, rax
    imul rcx, 8
    lea r8, [rip+stunion]
    mov rdx, qword ptr [r8+rcx]
    lea r8, [rip+stsize]
    test rdx, rdx
    jz sd_isa_size_norm
    mov qword ptr [r8+rcx], 1
    jmp sd_next
sd_isa_size_norm:
    lea r8, [rip+stfcount]
    mov rdx, qword ptr [r8+rcx]
    lea r8, [rip+stsize]
    mov qword ptr [r8+rcx], rdx
    jmp sd_next

sd_enum:
    call parse_ident
    mov qword ptr [rip+enum_next], 0
sd_enum_loop:
    mov rax, qword ptr [rbp-8]
    inc rax
    cmp rax, qword ptr [rip+nlines]
    jae sd_enum_done
    mov rcx, rax
    imul rcx, 24
    lea rdx, [rip+lines]
    mov rcx, qword ptr [rdx+rcx+16]
    test rcx, rcx
    jz sd_enum_done
    mov qword ptr [rbp-8], rax
    mov qword ptr [rip+li], rax
    call set_tp
    call parse_ident
    mov qword ptr [rbp-16], rax
    mov qword ptr [rbp-24], rdx
    call skip_ws
    mov rdi, qword ptr [rip+tp]
    movzx eax, byte ptr [rdi]
    cmp al, 61
    jne sd_enum_keep
    inc qword ptr [rip+tp]
    call parse_number
    mov qword ptr [rip+enum_next], rax
    mov r8, rax
    jmp sd_enum_store
sd_enum_keep:
    mov r8, qword ptr [rip+enum_next]
sd_enum_store:
    mov rax, qword ptr [rip+cn]
    cmp rax, 128
    jae sd_enum_inc
    mov rcx, rax
    imul rcx, 8
    lea r9, [rip+cnames]
    mov rdx, qword ptr [rbp-16]
    mov qword ptr [r9+rcx], rdx
    lea r9, [rip+clens]
    mov rdx, qword ptr [rbp-24]
    mov qword ptr [r9+rcx], rdx
    lea r9, [rip+cvals]
    mov qword ptr [r9+rcx], r8
    inc qword ptr [rip+cn]
sd_enum_inc:
    mov rax, r8
    inc rax
    mov qword ptr [rip+enum_next], rax
    jmp sd_enum_loop
sd_enum_done:
    jmp sd_next

sd_alias:
    call parse_ident
    mov qword ptr [rbp-16], rax
    mov qword ptr [rbp-24], rdx
    call parse_ident
    mov qword ptr [rbp-32], rax
    mov qword ptr [rbp-40], rdx
    xor r8, r8
    mov rdi, qword ptr [rbp-32]
    mov rsi, qword ptr [rbp-40]
    lea rdx, [rip+w_ino]
    call cmp3
    test eax, eax
    jz sd_al_fus
    mov r8, 1
    jmp sd_al_store
sd_al_fus:
    mov rdi, qword ptr [rbp-32]
    mov rsi, qword ptr [rbp-40]
    lea rdx, [rip+w_fus]
    call cmp3
    test eax, eax
    jz sd_al_nta
    mov r8, 2
    jmp sd_al_store
sd_al_nta:
    mov rdi, qword ptr [rbp-32]
    mov rsi, qword ptr [rbp-40]
    lea rdx, [rip+w_nta]
    call cmp3
    test eax, eax
    jz sd_al_store
    mov r8, 9
sd_al_store:
    mov rax, qword ptr [rip+aln]
    cmp rax, 128
    jae sd_next
    mov rcx, rax
    imul rcx, 8
    lea r9, [rip+alnames]
    mov rdx, qword ptr [rbp-16]
    mov qword ptr [r9+rcx], rdx
    lea r9, [rip+allens]
    mov rdx, qword ptr [rbp-24]
    mov qword ptr [r9+rcx], rdx
    lea r9, [rip+alw]
    mov qword ptr [r9+rcx], r8
    lea r9, [rip+alk]
    xor rdx, rdx
    cmp r8, 9
    jne sd_al_k
    mov rdx, 9
sd_al_k:
    mov qword ptr [r9+rcx], rdx
    inc qword ptr [rip+aln]
    jmp sd_next

sd_ext:
    call parse_ident                 # type word
    call parse_qident                # name (may be qualified)
    mov rdi, rax
    mov rsi, rdx
    call add_ext
sd_next:
    inc qword ptr [rbp-8]
    jmp sd_loop
sd_done:
    leave
    ret

# ---------------- string pool emission ----------------
emit_strings:
    push rbp
    mov rbp, rsp
    sub rsp, 32
    lea rdi, [rip+s_csection]
    call out_cstr
    xor r8, r8
es_loop:
    cmp r8, qword ptr [rip+zl_nstr]
    jae es_done
    lea rdi, [rip+s_Lstr]
    call out_cstr
    mov rdi, r8
    call out_num
    lea rdi, [rip+s_ascizq]
    call out_cstr
    lea rdx, [rip+zl_stroffs]
    mov rax, qword ptr [rdx+r8*8]
    mov qword ptr [rbp-8], rax
    lea rdx, [rip+zl_strlen]
    mov rax, qword ptr [rdx+r8*8]
    mov qword ptr [rbp-16], rax
    xor r9, r9
es_bloop:
    cmp r9, qword ptr [rbp-16]
    jae es_bdone
    lea rdx, [rip+zl_strdata]
    mov rax, qword ptr [rbp-8]
    add rax, r9
    movzx eax, byte ptr [rdx+rax]
    cmp al, 34
    je es_q
    cmp al, 92
    je es_bs
    cmp al, 10
    je es_nl
    cmp al, 9
    je es_tab
    cmp al, 32
    jb es_oct
    cmp al, 126
    ja es_oct
    mov edi, eax
    call out_char
    jmp es_bnext
es_q:
    mov edi, 92
    call out_char
    mov edi, 34
    call out_char
    jmp es_bnext
es_bs:
    mov edi, 92
    call out_char
    mov edi, 92
    call out_char
    jmp es_bnext
es_nl:
    mov edi, 92
    call out_char
    mov edi, 110
    call out_char
    jmp es_bnext
es_tab:
    mov edi, 92
    call out_char
    mov edi, 116
    call out_char
    jmp es_bnext
es_oct:
    mov r11d, eax
    mov edi, 92
    call out_char
    mov eax, r11d
    shr eax, 6
    and eax, 7
    add eax, 48
    mov edi, eax
    call out_char
    mov eax, r11d
    shr eax, 3
    and eax, 7
    add eax, 48
    mov edi, eax
    call out_char
    mov eax, r11d
    and eax, 7
    add eax, 48
    mov edi, eax
    call out_char
es_bnext:
    inc r9
    jmp es_bloop
es_bdone:
    lea rdi, [rip+s_quote_nl]
    call out_cstr
    inc r8
    jmp es_loop
es_done:
    leave
    ret

# ---------------- array storage emission ----------------
emit_arrays:
    cmp qword ptr [rip+narr], 0
    je ea_done
    lea rdi, [rip+s_bss]
    call out_cstr
    xor r11, r11
ea_loop:
    cmp r11, qword ptr [rip+narr]
    jae ea_done
    lea rdi, [rip+s_Larr2]
    call out_cstr
    mov rdi, r11
    call out_num
    lea rdi, [rip+s_colon_nl]
    call out_cstr
    lea rdi, [rip+s_zero]
    call out_cstr
    lea rdx, [rip+arrsizes]
    mov rdi, qword ptr [rdx+r11*8]
    call out_num
    lea rdi, [rip+s_lnl]
    call out_cstr
    inc r11
    jmp ea_loop
ea_done:
    ret

emit_floats:
    cmp qword ptr [rip+fltcnt], 0
    je ef_done
    lea rdi, [rip+s_fltsec]
    call out_cstr
    xor r11, r11
ef_loop:
    cmp r11, qword ptr [rip+fltcnt]
    jae ef_done
    lea rdi, [rip+s_Lf]
    call out_cstr
    mov rdi, r11
    call out_num
    lea rdi, [rip+s_fdouble]
    call out_cstr
    mov rax, r11
    imul rax, 40
    lea rdi, [rip+fltdata]
    add rdi, rax
    call out_cstr
    lea rdi, [rip+s_lnl]
    call out_cstr
    inc r11
    jmp ef_loop
ef_done:
    ret

# ---------------- data ----------------
.data
.p2align 3
s_header:       .asciz ".intel_syntax noprefix\n.text\n"
s_prologue:     .asciz "  push rbp\n  mov rbp, rsp\n  sub rsp, "
s_prologue_pad: .asciz "          \n"
s_leave_ret:    .asciz "  leave\n  ret\n"
s_cmp0:         .asciz "  cmp rax, 0\n"
s_je:           .asciz "  je "
s_jne:          .asciz "  jne "
s_jmp:          .asciz "  jmp "
s_lnl:          .asciz "\n"
s_colon_nl:     .asciz ":\n"
s_LLtrue:       .asciz ".Ltrue"
s_LLfalse:      .asciz ".Lfalse"
s_LLend:        .asciz ".Lend"
s_LLstart:      .asciz ".Lstart"
s_call:         .asciz "  call _"
s_pop:          .asciz "  pop "
w_engeza:       .asciz "engeza"
w_susa:         .asciz "susa"
w_phinda:       .asciz "phinda"
w_hlukanisa:    .asciz "hlukanisa"
w_nega:         .asciz "nega"
w_fanisa:       .asciz "fanisa"
w_guqula:       .asciz "guqula"
w_phendula:     .asciz "phendula"
sse_ff_add:     .asciz "  movq xmm0, rdi\n  movq xmm1, rsi\n  addsd xmm0, xmm1\n  movq rax, xmm0\n"
sse_ff_sub:     .asciz "  movq xmm0, rdi\n  movq xmm1, rsi\n  subsd xmm0, xmm1\n  movq rax, xmm0\n"
sse_ff_mul:     .asciz "  movq xmm0, rdi\n  movq xmm1, rsi\n  mulsd xmm0, xmm1\n  movq rax, xmm0\n"
sse_ff_div:     .asciz "  movq xmm0, rdi\n  movq xmm1, rsi\n  divsd xmm0, xmm1\n  movq rax, xmm0\n"
sse_f_neg:      .asciz "  xorpd xmm0, xmm0\n  movq xmm1, rdi\n  subsd xmm0, xmm1\n  movq rax, xmm0\n"
sse_f_cmp:      .asciz "  movq xmm0, rdi\n  movq xmm1, rsi\n  ucomisd xmm0, xmm1\n  setb al\n  seta cl\n  movzx eax, al\n  movzx ecx, cl\n  sub ecx, eax\n  movsxd rax, ecx\n"
sse_i2f_s:      .asciz "  cvtsi2sd xmm0, rdi\n  movq rax, xmm0\n"
sse_f2i_s:      .asciz "  movq xmm0, rdi\n  cvttsd2si rax, xmm0\n"
s_pop_rcx:      .asciz "  pop rcx\n"
s_push_rax:     .asciz "  push rax\n"
s_sub_rsp8:     .asciz "  sub rsp, 8\n"
s_add_rsp8:     .asciz "  add rsp, 8\n"
s_movrax:       .asciz "  mov rax, "
s_mov_rax1:     .asciz "  mov rax, 1\n"
s_xor_rax:      .asciz "  xor rax, rax\n"
s_load:         .asciz "  mov rax, qword ptr [rbp-"
s_store:        .asciz "  mov qword ptr [rbp-"
s_store_reg:    .asciz "  mov qword ptr [rbp-"
s_comma:        .asciz "], "
s_closebr:      .asciz "]\n"
s_loadraxfo:    .asciz "  mov rax, qword ptr [rax-"
s_ldrcx:        .asciz "  mov rax, qword ptr [rbp+rcx]\n"
s_ldbyte:       .asciz "  movzx rax, byte ptr [rbp+rcx]\n"
s_stbyte:       .asciz "  mov byte ptr [rbp+rcx], al\n"
s_stidx:        .asciz "  mov qword ptr [rbp+rcx], rax\n"
s_imulrax:      .asciz "  imul rax, "
s_addrax:       .asciz "  add rax, "
s_movrcx:       .asciz "  mov rcx, rax\n  neg rcx\n"
s_pushrcx:      .asciz "  push rcx\n"
s_movrcx2:      .asciz "  mov rcx, rax\n"
s_const8:       .asciz "8"
w_main4:        .asciz "main"
s_save_ina:    .asciz "  mov qword ptr [rip+_ael_ina], rdi\n"
s_save_tho:    .asciz "  mov qword ptr [rip+_ael_tho], rsi\n"
s_cmp_rax:      .asciz "  cmp rax, "
s_sub_rax_rcx2: .asciz "  sub rax, rcx\n"
s_sub_rcx_rax2: .asciz "  sub rcx, rax\n"
s_movrax_rcx:   .asciz "  mov rax, rcx\n"
s_loada_off:    .asciz "  lea rax, [rbp-"
s_sub_rax_rcx:  .asciz "  sub rax, rcx\n"
s_hamlab:       .asciz ".Lham_"
s_hamdef:       .asciz ":\n"
s_storebx:      .asciz "  mov qword ptr [rbp+rcx], rax\n"
s_subrcx:       .asciz "  sub rcx, "
s_subrax:       .asciz "  sub rax, "
s_learbp:       .asciz "  lea rax, [rbp+rcx]\n"
s_learbpax:     .asciz "  lea rax, [rbp+rax]\n"
s_movraxreg:    .asciz "  mov rax, "
s_movrdxsrc:    .asciz "  mov rdx, qword ptr [rax-"
s_movdst:       .asciz "  mov qword ptr [rbp-"
s_movload:      .asciz "  mov rax, qword ptr [rbp-"
s_fostore_dx:   .asciz "], rdx\n"
s_storefo:      .asciz "  mov qword ptr [rcx-"
s_fostore:      .asciz "], rax\n"
s_storeval:     .asciz "], rax\n"
s_load32:       .asciz "  movsxd rax, dword ptr [rbp-"
s_load16:       .asciz "  movsx rax, word ptr [rbp-"
s_store32:      .asciz "  mov dword ptr [rbp-"
s_store16:      .asciz "  mov word ptr [rbp-"
s_storeval32:   .asciz "], eax\n"
s_storeval16:   .asciz "], ax\n"
s_cmp_rcx_rax:  .asciz "  cmp rcx, rax\n"
s_add_rax_rcx:  .asciz "  add rax, rcx\n"
s_sub_rcx_rax:  .asciz "  sub rcx, rax\n  mov rax, rcx\n"
s_imul:         .asciz "  imul rax, rcx\n"
s_idiv:         .asciz "  mov r8, rax\n  mov rax, rcx\n  cqo\n  idiv r8\n"
s_imod:         .asciz "  mov r8, rax\n  mov rax, rcx\n  cqo\n  idiv r8\n  mov rax, rdx\n"
s_neg:          .asciz "  neg rax\n"
s_not:          .asciz "  cmp rax, 0\n  sete al\n  movzx rax, al\n"
s_globl:        .asciz ".globl _"
s_csection:     .asciz ".section __TEXT,__cstring\n"
s_incerr:       .asciz "aelirc: cannot include: "
s_incfmt:       .asciz "%s%s\n"
s_Lstr:         .asciz ".Lstr"
s_ascizq:       .asciz ": .asciz \""
s_quote_nl:     .asciz "\"\n"
s_leastr:       .asciz "  lea rax, [rip+.Lstr"
s_rbracket_nl:  .asciz "]\n"
s_loada:        .asciz "  lea rax, [rbp-"
s_Larr2:        .asciz ".Larr"
s_Larr:         .asciz "  lea rax, [rip+.Larr"
s_zero:         .asciz "  .zero "
s_lealarrck:    .asciz "  lea rcx, [rip+.Larr"
s_addrcx:       .asciz "  add rax, rcx\n"
s_ldraxfo:      .asciz "  mov rax, qword ptr [rax+"
s_straxfo:      .asciz "  mov qword ptr [rcx+"
s_plus:         .asciz "+"
s_subrcx_rax:   .asciz "  sub rcx, rax\n"
s_ldstroff:     .asciz "  mov rax, qword ptr [rcx-"
s_movflt:       .asciz "  mov rax, qword ptr [rip+.Lf"
s_movrsi_rax:   .asciz "  mov rsi, rax\n"
s_movrdi_rcx:   .asciz "  mov rdi, rcx\n"
s_call_fadd:    .asciz "  call _fadd\n"
s_call_fsub:    .asciz "  call _fsub\n"
s_call_fmul:    .asciz "  call _fmul\n"
s_call_fdiv:    .asciz "  call _fdiv\n"
s_call_flt:     .asciz "  call _flt\n"
s_call_fle:     .asciz "  call _fle\n"
s_call_fgt:     .asciz "  call _fgt\n"
s_call_fge:     .asciz "  call _fge\n"
s_call_feq:     .asciz "  call _feq\n"
s_call_fne:     .asciz "  call _fne\n"
s_call_fneg:    .asciz "  call _fneg\n"
s_movrdi_rax:   .asciz "  mov rdi, rax\n"
s_call_guq:    .asciz "  call _guq\n"
s_call_phe:    .asciz "  call _phe\n"
s_fdot:         .asciz ".Lf"
s_fdouble:      .asciz ": .double "
s_Lf:           .asciz ".Lf"
s_fltsec:       .asciz ".section __TEXT,__literal8\n"
s_store_n:      .asciz "  mov qword ptr [rcx-"
s_movrcx_rax:   .asciz "  mov rax, rcx\n"
s_ldraxfo_m:    .asciz "  mov rax, qword ptr [rax-"
s_straxfo_m:    .asciz "  mov qword ptr [rcx-"
s_lea8:         .asciz "  lea rax, [rcx + rax*8]\n"
s_movst:        .asciz "  mov qword ptr [rcx], rax\n"
s_movld:        .asciz "  mov rax, qword ptr [rax]\n"
s_bss:          .asciz ".section __DATA,__bss\n"
msg_deref:      .asciz "aelirc：解引用必须写在 ngi 里\n"
s_und:          .asciz "_"
w_ino:          .asciz "ino"
w_lut:          .asciz "lut"
w_buy:          .asciz "buy"
w_uma:          .asciz "uma"
w_kun:          .asciz "kun"
w_nge:          .asciz "nge"
w_ngi:          .asciz "ngi"
w_nga:          .asciz "nga"
w_isa:          .asciz "isa"
w_bal:       .asciz "bal"
w_bha:       .asciz "bha"
w_cha:       .asciz "cha"
w_nud:       .asciz "nud"
w_bud:         .asciz "bud"
w_hla:         .asciz "hla"
w_imi:         .asciz "imi"
w_khi:         .asciz "khi"
w_fak:        .asciz "fak"
w_fra:       .asciz "fra"
w_guq:         .asciz "guq"
w_phe:         .asciz "phe"
w_uhl:          .asciz "uhl"
w_fus:          .asciz "fus"
w_ude:           .asciz "ude"
w_nta:          .asciz "nta"
w_qam:          .asciz "qam"
w_qoq:          .asciz "qoq"
w_nhl:          .asciz "nhl"
w_phu:          .asciz "phu"
w_qhu:          .asciz "qhu"
w_enz:          .asciz "enz"
w_shi:          .asciz "shi"
w_ica:          .asciz "ica"
w_cet:          .asciz "cet"
w_ham:          .asciz "ham"
w_mag:          .asciz "mag"
w_ina:         .asciz "ina"
w_tho:         .asciz "tho"
w_bek:        .asciz "bek"
w_aeq:        .asciz "aeq"
w_elu:          .asciz "elu"
w_col:          .asciz "col"
w_lah:          .asciz "lah"
w_ato:          .asciz "ato"
w_pac:          .asciz "pac"
w_qon:          .asciz "qon"
w_kwa:           .asciz "kwa"
w_pro:          .asciz "pro"
w_nje:          .asciz "nje"
w_qui:          .asciz "qui"
fmt_dep:        .asciz "警告：'%.*s' 已弃用（第 %ld 行调用）\n"
msg_usage:      .asciz "用法：aelirc 输入.ael 输出.s\n"
msg_loop:       .asciz "：跳出/继续只能写在循环里\n"
msg_rep:        .asciz "：重复定义\n"
msg_err:        .asciz "aelirc：语法错误\n"
msg_undef:      .asciz "aelirc：未定义的名字\n"
msg_ext:        .asciz "aelirc：外部调用必须写在 ngi 里\n"
msg_6:          .asciz "aelirc：函数参数最多 6 个 —— 这是 stage0 的限制；参数更多的写法请用 ./s1/s1 或 stage2 编\n"
fmt_li:         .asciz "第 %ld 行\n"
setcc_lt:       .asciz "  setl al\n  movzx rax, al\n"
setcc_le:       .asciz "  setle al\n  movzx rax, al\n"
setcc_gt:       .asciz "  setg al\n  movzx rax, al\n"
setcc_ge:       .asciz "  setge al\n  movzx rax, al\n"
setcc_eq:       .asciz "  sete al\n  movzx rax, al\n"
setcc_ne:       .asciz "  setne al\n  movzx rax, al\n"
.p2align 3
setcc_tab:      .quad setcc_lt, setcc_le, setcc_gt, setcc_ge, setcc_eq, setcc_ne
fcmp_tab:       .quad s_call_flt, s_call_fle, s_call_fgt, s_call_fge, s_call_feq, s_call_fne
r_rdi:          .asciz "rdi"
r_rsi:          .asciz "rsi"
r_rdx:          .asciz "rdx"
r_rcx:          .asciz "rcx"
r_r8:           .asciz "r8"
r_r9:           .asciz "r9"
.p2align 3
regtab:         .quad r_rdi, r_rsi, r_rdx, r_rcx, r_r8, r_r9

.bss
srcbuf:         .zero 524288
incbuf:         .zero 262144
outbuf2:        .zero 1048576
incpath:        .zero 1024
incpath2:       .zero 1024
maindir:        .zero 512
di_found:       .zero 8
di_curpath:     .zero 8
nse:            .zero 8
sntab:          .zero 2048
srclen:         .zero 8
lines:          .zero 524288
nlines:         .zero 8
li:             .zero 8
tp:             .zero 8
tpend:          .zero 8
outbuf:         .zero 2097152
outpos:         .zero 8
depth:          .zero 8
labcnt:         .zero 8
nloc:           .zero 8
nsym:           .zero 8
locnames:       .zero 4096
loclens:        .zero 4096
locoffs:        .zero 4096
numbuf:         .zero 32
zl_strdata:        .zero 262144
zl_stroffs:        .zero 65536
zl_strlen:         .zero 65536
zl_nstr:           .zero 8
zl_strpos:         .zero 8
ngidepth:       .zero 8
exnames:        .zero 4096
exlens:         .zero 4096
exn:            .zero 8
fnnames:        .zero 4096
fnlens:         .zero 4096
fnn:            .zero 8
fnflags:        .zero 4096
stn:            .zero 8
stnames:        .zero 4096
stlens:         .zero 4096
stfcount:       .zero 4096
stfoffs:        .zero 8192
stfnames:       .zero 8192
stflens:        .zero 8192
locsidx:        .zero 4096
le_sidx:        .zero 8
le_stride:      .zero 8
le_width:       .zero 8
le_idx:         .zero 8
lstsize:        .zero 4096
stunion:        .zero 4096
stsize:         .zero 4096
aln:            .zero 8
alnames:        .zero 1024
allens:         .zero 1024
alw:            .zero 1024
alk:            .zero 1024
cn:             .zero 8
cnames:         .zero 1024
clens:          .zero 1024
cvals:          .zero 1024
in_union:       .zero 8
errcnt:         .zero 8
rec_li:         .zero 8
rec_jmp:        .zero 8
rec_rsp:        .zero 8
rec_rbp:        .zero 8
recover_on:     .zero 8
last_err_line:  .zero 8
lp_depth:       .zero 8
lp_start:       .zero 256
lp_end:         .zero 256
enum_next:      .zero 8
regw:           .zero 8
regkind:        .zero 8
exfp:           .zero 8
exfp2:          .zero 8
fltcnt:         .zero 8
fltdata:        .zero 1024
locw:           .zero 4096
gk:             .zero 4096
gstride:        .zero 4096
gsidx:          .zero 4096
ps_d:           .zero 8
ps_stk:         .zero 256
pp_tpos:        .zero 8
frame_pos:      .zero 8
gnames:         .zero 4096
glens:          .zero 4096
garr:           .zero 4096
gn:             .zero 8
lockind:        .zero 4096
locarr:         .zero 4096
arrsizes:       .zero 4096
narr:           .zero 8
