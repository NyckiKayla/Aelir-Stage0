# aelir stage0 runtime (x86-64, macOS / Mach-O)
.intel_syntax noprefix
.text

.globl _bal
_bal:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov qword ptr [rbp-8], rdi
    lea rdi, [rip+fmt_num]
    mov rsi, qword ptr [rbp-8]
    xor eax, eax
    call _printf
    leave
    ret

.globl _bha
_bha:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov qword ptr [rbp-8], rdi
    lea rdi, [rip+fmt_str]
    mov rsi, qword ptr [rbp-8]
    xor eax, eax
    call _printf
    leave
    ret

.section __TEXT,__cstring
fmt_num:
    .asciz "%ld\n"
fmt_str:
    .asciz "%s"
fmt_raw:
    .asciz "%ld"

.text
.globl _cha
_cha:                        # rdi = asciz, prints escaped for Swift string literal
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov qword ptr [rbp-8], rdi
pe_loop:
    mov rdi, qword ptr [rbp-8]
    movzx eax, byte ptr [rdi]
    test al, al
    jz pe_done
    inc qword ptr [rbp-8]
    cmp al, 34
    je pe_q
    cmp al, 92
    je pe_bs
    cmp al, 10
    je pe_nl
    mov edi, eax
    call _putchar
    jmp pe_loop
pe_q:
    mov edi, 92
    call _putchar
    mov edi, 34
    call _putchar
    jmp pe_loop
pe_bs:
    mov edi, 92
    call _putchar
    mov edi, 92
    call _putchar
    jmp pe_loop
pe_nl:
    mov edi, 92
    call _putchar
    mov edi, 110
    call _putchar
    jmp pe_loop
pe_done:
    leave
    ret

.globl _nud
_nud:                        # rdi = value, prints without newline
    push rbp
    mov rbp, rsp
    sub rsp, 16
    mov qword ptr [rbp-8], rdi
    lea rdi, [rip+fmt_raw]
    mov rsi, qword ptr [rbp-8]
    xor eax, eax
    call _printf
    leave
    ret

.text
.globl _bud
_bud:                          # rdi=str -> rax=len
    xor eax, eax
bud_loop:
    cmp byte ptr [rdi+rax], 0
    je bud_done
    inc rax
    jmp bud_loop
bud_done:
    ret

.globl _aeq
_aeq:                         # rdi, rsi -> rax 1/0
    xor eax, eax
aeq_loop:
    mov cl, byte ptr [rdi+rax]
    cmp cl, byte ptr [rsi+rax]
    jne aeq_no
    test cl, cl
    je aeq_yes
    inc rax
    jmp aeq_loop
aeq_yes:
    mov eax, 1
    ret
aeq_no:
    xor eax, eax
    ret

.globl _imi
_imi:                          # rdi=dst rsi=src -> rax=dst len
    xor eax, eax
imi_loop:
    mov dl, byte ptr [rsi+rax]
    mov byte ptr [rdi+rax], dl
    test dl, dl
    jz imi_done
    inc rax
    jmp imi_loop
imi_done:
    ret

.globl _hla
_hla:                          # rdi=dst rsi=src -> rax=len after append
    xor eax, eax
hla_find:
    cmp byte ptr [rdi+rax], 0
    je hla_copy
    inc rax
    jmp hla_find
hla_copy:
    mov r8, rax
    xor ecx, ecx
hla_loop:
    mov dl, byte ptr [rsi+rcx]
    mov byte ptr [rdi+r8], dl
    test dl, dl
    jz hla_done
    inc r8
    inc rcx
    jmp hla_loop
hla_done:
    mov rax, r8
    ret

.globl _khi
_khi:                          # rdi=str rsi=i -> rax=byte
    movzx rax, byte ptr [rdi+rsi]
    ret

.globl _fak
_fak:                         # rdi=dst rsi=value -> rax=new len (append decimal)
    push rbp
    mov rbp, rsp
    sub rsp, 96
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    xor eax, eax
fak_f1:
    cmp byte ptr [rdi+rax], 0
    je fak_f2
    inc rax
    jmp fak_f1
fak_f2:
    mov qword ptr [rbp-32], rax
    mov r10, qword ptr [rbp-16]
    test r10, r10
    jns sn_pos
    mov rdi, qword ptr [rbp-8]
    mov rax, qword ptr [rbp-32]
    mov byte ptr [rdi+rax], 45
    inc qword ptr [rbp-32]
    neg r10
sn_pos:
    lea r9, [rbp-34]
    mov rax, r10
    mov rcx, 10
sn_d0:
    xor edx, edx
    div rcx
    add dl, 48
    mov byte ptr [r9], dl
    dec r9
    test rax, rax
    jnz sn_d0
    inc r9
sn_copy:
    lea rax, [rbp-34]
    cmp r9, rax
    ja sn_done
    mov rdi, qword ptr [rbp-8]
    mov rcx, qword ptr [rbp-32]
    mov dl, byte ptr [r9]
    mov byte ptr [rdi+rcx], dl
    inc qword ptr [rbp-32]
    inc r9
    jmp sn_copy
sn_done:
    mov rdi, qword ptr [rbp-8]
    mov rcx, qword ptr [rbp-32]
    mov byte ptr [rdi+rcx], 0
    mov rax, rcx
    leave
    ret

.globl _fadd
_fadd:
    movq xmm0, rdi
    movq xmm1, rsi
    addsd xmm0, xmm1
    movq rax, xmm0
    ret
.globl _fsub
_fsub:
    movq xmm0, rdi
    movq xmm1, rsi
    subsd xmm0, xmm1
    movq rax, xmm0
    ret
.globl _fmul
_fmul:
    movq xmm0, rdi
    movq xmm1, rsi
    mulsd xmm0, xmm1
    movq rax, xmm0
    ret
.globl _fdiv
_fdiv:
    movq xmm0, rdi
    movq xmm1, rsi
    divsd xmm0, xmm1
    movq rax, xmm0
    ret
.globl _fneg
_fneg:
    mov rax, rdi
    btc rax, 63
    ret
.globl _flt
_flt:
    movq xmm0, rdi
    movq xmm1, rsi
    ucomisd xmm0, xmm1
    setb al
    movzx rax, al
    ret
.globl _fle
_fle:
    movq xmm0, rdi
    movq xmm1, rsi
    ucomisd xmm0, xmm1
    setbe al
    movzx rax, al
    ret
.globl _fgt
_fgt:
    movq xmm0, rdi
    movq xmm1, rsi
    ucomisd xmm0, xmm1
    seta al
    movzx rax, al
    ret
.globl _fge
_fge:
    movq xmm0, rdi
    movq xmm1, rsi
    ucomisd xmm0, xmm1
    setae al
    movzx rax, al
    ret
.globl _feq
_feq:
    movq xmm0, rdi
    movq xmm1, rsi
    ucomisd xmm0, xmm1
    sete al
    movzx rax, al
    ret
.globl _fne
_fne:
    movq xmm0, rdi
    movq xmm1, rsi
    ucomisd xmm0, xmm1
    setne al
    movzx rax, al
    ret
.globl _fra
_fra:
    push rbp
    mov rbp, rsp
    sub rsp, 16
    movq xmm0, rdi
    lea rdi, [rip+fmt_flt]
    mov eax, 1
    call _printf
    leave
    ret

.section __TEXT,__cstring
fmt_flt:
    .asciz "%f\n"

.text
.globl _guq
_guq:                          # rdi=整数 -> rax=double 位型
    cvtsi2sd xmm0, rdi
    movq rax, xmm0
    ret
.globl _phe
_phe:                          # rdi=double 位型 -> rax=整数（截断）
    movq xmm0, rdi
    cvttsd2si rax, xmm0
    ret

.text
.globl _ina
_ina:
    mov rax, qword ptr [rip+_ael_ina]
    ret
.globl _tho
_tho:
    mov rax, qword ptr [rip+_ael_tho]
    mov rax, qword ptr [rax+rdi*8]
    ret
.text
.globl _ael_gci
_ael_gci:                   # rdi=ina rsi=tho -> 保存（stage1 生成的 main 会调用）
    mov qword ptr [rip+_ael_ina], rdi
    mov qword ptr [rip+_ael_tho], rsi
    ret

.data
.globl _ael_ina
_ael_ina: .quad 0
.globl _ael_tho
_ael_tho: .quad 0

.text
.globl _bek
_bek:                         # rdi=ptr rsi=index rdx=value -> 写一个字节
    mov byte ptr [rdi+rsi], dl
    ret

# ---------------------------------------------------------------
# .s / .o 简化运行时里的堆：只有分配（libc malloc + 清零），没有 GC。
# 纯可执行模式用的是 runtime.ael 里的 akha（竞技场 + 标记清除）。
# ---------------------------------------------------------------
.text
# 块头 16 字节（和 runtime.ael 那边一个思路，只是这里不跑 GC）：
#   +0：载荷字节数（16 的倍数）
#   +8：MAGIC（认得出来是自家的块）
# 载荷从 +16 开始，仍然 16 对齐（malloc 就是 16 对齐的）
.globl _akha
_akha:                        # rdi=字节数 -> rax=清零过的载荷（16 对齐），失败给 0
    push rbp
    mov rbp, rsp
    sub rsp, 32
    mov qword ptr [rbp-8], rdi
    cmp rdi, 0
    jle akha_zero
    add rdi, 15
    and rdi, -16
    mov qword ptr [rbp-16], rdi
    add rdi, 16
    call _malloc
    test rax, rax
    jz akha_zero
    mov qword ptr [rbp-24], rax
    mov rcx, qword ptr [rbp-16]
    mov qword ptr [rax], rcx
    mov rcx, 5424028268495648067     # "KHUMAGIC" 那类能认出来的常数
    mov qword ptr [rax+8], rcx
    add rax, 16
    mov rdi, qword ptr [rbp-16]
    shr rdi, 3
    xor ecx, ecx
akha_clr:
    cmp rcx, rdi
    jge akha_done
    mov qword ptr [rax+rcx*8], 0
    inc rcx
    jmp akha_clr
akha_done:
    leave
    ret
akha_zero:
    xor eax, eax
    leave
    ret

.text
# khu(p, n)：改长度。够大原样返回（不缩块），要长就走 libc realloc，
# 新长出来的部分清零；失败给 0（这时 p 那块还在）。
.globl _khu
_khu:                         # rdi=旧载荷 rsi=新字节数 -> rax=新载荷（失败 0）
    push rbp
    mov rbp, rsp
    sub rsp, 48
    mov qword ptr [rbp-8], rdi
    mov qword ptr [rbp-16], rsi
    cmp rdi, 0
    jne khu_pos
    mov rdi, rsi
    call _akha
    leave
    ret
khu_pos:
    xor eax, eax
    cmp rsi, 0
    jle khu_ret
    lea rdi, [rsi+15]
    and rdi, -16
    mov qword ptr [rbp-24], rdi      # nb
    mov rax, qword ptr [rbp-8]
    sub rax, 16                      # 块起点
    mov rcx, qword ptr [rax]         # old
    mov qword ptr [rbp-32], rcx
    cmp rdi, rcx
    jg khu_grow
    mov rax, qword ptr [rbp-8]
    leave
    ret
khu_grow:
    mov rdi, rax
    mov rsi, qword ptr [rbp-24]
    add rsi, 16
    call _realloc
    test rax, rax
    jz khu_fail
    mov rcx, qword ptr [rbp-24]
    mov qword ptr [rax], rcx
    mov rdi, qword ptr [rbp-32]      # old
    mov rdx, qword ptr [rbp-24]      # nb
    add rax, 16
    mov qword ptr [rbp-8], rax
khu_clr:
    cmp rdi, rdx
    jge khu_done
    mov qword ptr [rax+rdi], 0
    add rdi, 8
    jmp khu_clr
khu_done:
    mov rax, qword ptr [rbp-8]
khu_ret:
    leave
    ret
khu_fail:
    xor eax, eax
    leave
    ret

.text
# cis(p)：还回去（.s 链没有 GC，直接交还 libc）。载荷前面有 16 字节块头。
.globl _cis
_cis:                         # rdi=载荷 -> 什么都不返回
    test rdi, rdi
    jz cis_ret
    sub rdi, 16
    jmp _free
cis_ret:
    ret

.text
.globl _ael_gcr
_ael_gcr:                     # rdi=全局地址 rsi=字节数（简化运行时没有 GC，不用登记）
    ret
