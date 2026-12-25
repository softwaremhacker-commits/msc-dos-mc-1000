; MSC-DOS - COMMAND.COM, interpretador de comandos residente
; Preparado por Marcelo Coelho Silva.
;
; Comandos internos: DIR, CD/CHDIR, MD/MKDIR, RD/RMDIR, TYPE, COPY,
; REN/RENAME, DEL/ERASE, CLS, VER, DATE, HELP, BASIC. FORMAT e
; programa externo (FORMAT.COM), como no MSX-DOS. Nome sem comando
; interno procura .COM e depois .BAT no diretorio corrente (com
; caminho, se dado). AUTOEXEC.BAT da raiz roda na partida fria.
; Prompt com diretorio corrente: A:\JOGOS>

        include "mapa.inc"

        org CMD_BASE
        jp INICIO
        db "MSC-CMD", 0

INICIO:
        ld sp, PILHA_SISTEMA
        ld (FRIO_FLAG), a
        or a
        jr nz, PROMPT
        ld de, NOME_AUTOEXEC
        call EXECUTA_BATCH      ; se nao existir, segue em silencio
PROMPT:
        ld sp, PILHA_SISTEMA
        ld de, CWD_BUF
        ld c, F_CWD
        call $0005
        ld c, 'A'
        call CONOUT_C
        ld c, ':'
        call CONOUT_C
        ld hl, CWD_BUF
        call IMPRIME
        ld c, '>'
        call CONOUT_C
        ld hl, LINHA_BUF
        ld (hl), 88
        ex de, hl
        ld c, 10
        call $0005              ; le linha com eco
        ld hl, LINHA_BUF+2
        ld a, (LINHA_BUF+1)
        ld e, a
        ld d, 0
        add hl, de
        ld (hl), 0
        ld hl, LINHA_BUF+2
        call EXECUTA_LINHA
        jr PROMPT

NOME_AUTOEXEC:  db "\AUTOEXEC.BAT", 0

CONOUT_C:
        push bc
        push de
        push hl
        ld e, c
        ld c, 2
        call $0005
        pop hl
        pop de
        pop bc
        ret
IMPRIME:                        ; HL texto zero
        ld a, (hl)
        or a
        ret z
        ld c, a
        push hl
        call CONOUT_C
        pop hl
        inc hl
        jr IMPRIME
CRLF:
        push bc
        ld c, 13
        call CONOUT_C
        ld c, 10
        call CONOUT_C
        pop bc
        ret
IMPRIME_ESPACO:
        push bc
        ld c, ' '
        call CONOUT_C
        pop bc
        ret

ERRO:                           ; A = codigo; imprime e CRLF
        push hl
        push de
        ld hl, TABELA_ERROS
        ld e, a
        ld d, 0
        add hl, de
        add hl, de
        ld a, (hl)
        inc hl
        ld h, (hl)
        ld l, a
        call IMPRIME
        call CRLF
        pop de
        pop hl
        ret
TABELA_ERROS:
        dw MSG_OK, MSG_NAO_ACHOU, MSG_JA_EXISTE, MSG_DIR
        dw MSG_DISCO, MSG_CAMINHO, MSG_SEM_PEN, MSG_FIM
        dw MSG_CHEIO, MSG_PROTEGIDO
MSG_OK:         db "OK", 0
MSG_NAO_ACHOU:  db "NAO ENCONTRADO", 0
MSG_JA_EXISTE:  db "JA EXISTE", 0
MSG_DIR:        db "DIRETORIO INVALIDO", 0
MSG_DISCO:      db "ERRO DE DISCO", 0
MSG_CAMINHO:    db "CAMINHO INVALIDO", 0
MSG_SEM_PEN:    db "SEM PENDRIVE", 0
MSG_FIM:        db "FIM", 0
MSG_CHEIO:      db "DISCO CHEIO", 0
MSG_PROTEGIDO:  db "PROTEGIDO", 0
MSG_COMANDO:    db "NAO ENCONTRADO", 13, 10, 0
MSG_SINTAXE:    db "SINTAXE: ", 0

; ---- Analise da linha --------------------------------------------------
; EXECUTA_LINHA: HL = linha zero. Destroi a linha (maiusculas).
EXECUTA_LINHA:
        push hl
        call MAIUSCULAS
        pop hl
        call PULA_ESPACOS
        ld a, (hl)
        or a
        ret z
        cp ';'
        ret z                   ; comentario (util em .BAT)
        ld (LINHA_ATUAL), hl
        ; copia palavra de comando para CMD_BUF
        ld de, CMD_BUF
        ld b, 12
EXEC_COPIA_CMD:
        ld a, (hl)
        or a
        jr z, EXEC_CMD_FIM
        cp ' '
        jr z, EXEC_CMD_FIM
        cp '\'
        jr z, EXEC_EH_PROGRAMA
        cp '/'
        jr z, EXEC_EH_PROGRAMA
        cp ':'
        jr z, EXEC_DRIVE
        ld (de), a
        inc hl
        inc de
        djnz EXEC_COPIA_CMD
EXEC_CMD_FIM:
        xor a
        ld (de), a
        call PULA_ESPACOS
        ld (ARGS), hl
        ; procura na tabela
        ld hl, TABELA_COMANDOS
EXEC_PROCura:
        ld a, (hl)
        or a
        jr z, EXEC_EH_PROGRAMA
        push hl
        ld de, CMD_BUF
EXEC_COMPARA:
        ld a, (de)
        cp (hl)
        jr nz, EXEC_PROXIMO
        or a
        jr z, EXEC_ACHOU
        inc hl
        inc de
        jr EXEC_COMPARA
EXEC_PROXIMO:
        pop hl
EXEC_PULA_NOME:
        ld a, (hl)
        inc hl
        or a
        jr nz, EXEC_PULA_NOME
        inc hl
        inc hl
        jr EXEC_PROCura
EXEC_ACHOU:
        pop hl
EXEC_PULA_NOME2:
        ld a, (hl)
        inc hl
        or a
        jr nz, EXEC_PULA_NOME2
        ld a, (hl)
        inc hl
        ld h, (hl)
        ld l, a
        jp (hl)
EXEC_DRIVE:
        ; "A:" sozinho: aceita (unico drive); "A:PROG": programa;
        ; outro drive: erro. HL aponta o ':'; DE o fim em CMD_BUF.
        xor a
        ld (de), a              ; termina a palavra em CMD_BUF
        ld a, (CMD_BUF)
        cp 'A'
        jr nz, EXEC_DRIVE_ERRO
        ld a, (CMD_BUF+1)
        or a
        jr nz, EXEC_DRIVE_ERRO
        inc hl                  ; depois do ':'
        ld a, (hl)
        or a
        ret z
        jr EXEC_EH_PROGRAMA
EXEC_DRIVE_ERRO:
        ld a, ERR_CAMINHO
        jp ERRO
EXEC_EH_PROGRAMA:
        ld hl, (LINHA_ATUAL)
        jp EXECUTA_PROGRAMA

MAIUSCULAS:
        ld a, (hl)
        or a
        ret z
        cp 'a'
        jr c, MAI_PROX
        cp 'z'+1
        jr nc, MAI_PROX
        sub 32
        ld (hl), a
MAI_PROX:
        inc hl
        jr MAIUSCULAS
PULA_ESPACOS:
        ld a, (hl)
        cp ' '
        ret nz
        inc hl
        jr PULA_ESPACOS

; LE_ARG: copia proximo token de (ARGS) para DE; atualiza ARGS.
; Z se nao havia token.
LE_ARG:
        push de
        ld hl, (ARGS)
        call PULA_ESPACOS
        ld a, (hl)
        or a
        jr z, LE_ARG_VAZIO
        pop de
        push de
LE_ARG_COPIA:
        ld a, (hl)
        or a
        jr z, LE_ARG_FIM
        cp ' '
        jr z, LE_ARG_FIM
        ld (de), a
        inc hl
        inc de
        jr LE_ARG_COPIA
LE_ARG_FIM:
        xor a
        ld (de), a
        ld (ARGS), hl
        pop de
        ld a, 1
        or a
        ret
LE_ARG_VAZIO:
        pop de
        xor a
        ld (de), a
        ret

TABELA_COMANDOS:
        db "DIR", 0
        dw CMD_DIR
        db "CD", 0
        dw CMD_CD
        db "CHDIR", 0
        dw CMD_CD
        db "CD..", 0
        dw CMD_CD_DOTDOT
        db "MD", 0
        dw CMD_MD
        db "MKDIR", 0
        dw CMD_MD
        db "RD", 0
        dw CMD_RD
        db "RMDIR", 0
        dw CMD_RD
        db "TYPE", 0
        dw CMD_TYPE
        db "COPY", 0
        dw CMD_COPY
        db "REN", 0
        dw CMD_REN
        db "RENAME", 0
        dw CMD_REN
        db "DEL", 0
        dw CMD_DEL
        db "ERASE", 0
        dw CMD_DEL
        db "CLS", 0
        dw CMD_CLS
        db "VER", 0
        dw CMD_VER
        db "DATE", 0
        dw CMD_DATE
        db "HELP", 0
        dw CMD_HELP
        db "BASIC", 0
        dw CMD_BASIC
        db "EXIT", 0
        dw CMD_BASIC
        db 0

SINTAXE:                        ; HL = uso
        push hl
        ld hl, MSG_SINTAXE
        call IMPRIME
        pop hl
        call IMPRIME
        jp CRLF
CMD_CLS:
        ld c, $1B
        call CONOUT_C
        ld c, 'E'
        jp CONOUT_C
CMD_BASIC:
        ld c, F_BASIC
        jp $0005
CMD_VER:
        ld hl, MSG_VER
        call IMPRIME
        ld de, DISCO_BUF
        ld c, F_DISCO
        call $0005
        ld a, (DISCO_BUF+8)
        or a
        ret z
        ld hl, MSG_FAT
        call IMPRIME
        ld a, (DISCO_BUF+8)     ; 1=FAT12 2=FAT16 3=FAT32
        ld hl, MSG_FAT12
        cp 1
        jr z, VER_FAT
        ld hl, MSG_FAT16
        cp 2
        jr z, VER_FAT
        ld hl, MSG_FAT32
VER_FAT:
        call IMPRIME
        jp CRLF
MSG_VER:        db "MSC-DOS 1.0", 13, 10, 0
MSG_FAT:        db "PENDRIVE FAT", 0
MSG_FAT12:      db "12", 0
MSG_FAT16:      db "16", 0
MSG_FAT32:      db "32", 0
CMD_HELP:
        ld hl, MSG_HELP
        jp IMPRIME
MSG_HELP:
        db "DIR CD MD RD TYPE COPY REN DEL CLS VER DATE HELP BASIC", 13, 10, 0

CMD_CD_DOTDOT:
        ld hl, ARG1
        ld (hl), '.'
        inc hl
        ld (hl), '.'
        inc hl
        ld (hl), 0
        jp CD_VAI
CMD_CD:
        ld de, ARG1
        call LE_ARG
        jr nz, CD_VAI
        ld de, CWD_BUF
        ld c, F_CWD
        call $0005
        ld hl, CWD_BUF
        call IMPRIME
        jp CRLF
CD_VAI:
        ld de, ARG1
        ld c, F_CHDIR
        call $0005
        or a
        ret z
        jp ERRO
CMD_MD:
        ld de, ARG1
        call LE_ARG
        jr z, SINTAXE_MD
        ld de, ARG1
        ld c, F_MKDIR
        call $0005
        or a
        ret z
        jp ERRO
SINTAXE_MD:
        ld hl, MSG_MD
        jp SINTAXE
MSG_MD:         db "MD DIRETORIO", 0
CMD_RD:
        ld de, ARG1
        call LE_ARG
        jr z, SINTAXE_RD
        ld de, ARG1
        ld c, F_RMDIR
        call $0005
        or a
        ret z
        jp ERRO
SINTAXE_RD:
        ld hl, MSG_RD
        jp SINTAXE
MSG_RD:         db "RD DIRETORIO", 0

; ---- DIR ----------------------------------------------------------------
CMD_DIR:
        ld de, ARG1
        call LE_ARG
        jr nz, DIR_TEM_ARG
        ld hl, PADRAO_TUDO
        ld de, ARG1
        call COPIA_TEXTO_CMD
        jr DIR_ENUMERA
DIR_TEM_ARG:
        ; se for diretorio, lista dentro dele
        ld de, ARG1
        ld c, F_STAT
        call $0005
        or a
        jr nz, DIR_ENUMERA      ; pode ser padrao com curingas
        ld a, b
        and $10
        jr z, DIR_ENUMERA
        ld hl, ARG1
DIR_ATE_FIM:
        ld a, (hl)
        or a
        jr z, DIR_ANEXA
        inc hl
        jr DIR_ATE_FIM
DIR_ANEXA:
        dec hl
        ld a, (hl)
        inc hl
        cp '\'
        jr z, DIR_ANEXA2
        cp '/'
        jr z, DIR_ANEXA2
        ld (hl), '\'
        inc hl
DIR_ANEXA2:
        ld (hl), '*'
        inc hl
        ld (hl), '.'
        inc hl
        ld (hl), '*'
        inc hl
        ld (hl), 0
DIR_ENUMERA:
        xor a
        ld (DIR_CONTA), a
        ld (DIR_CONTA+1), a
        ld (DIR_TOTAL), a
        ld (DIR_TOTAL+1), a
        ld (DIR_TOTAL+2), a
        ld (DIR_TOTAL+3), a
        ld hl, ARG1
        ld (BLOCO), hl
        ld hl, ENTRADA
        ld (BLOCO+2), hl
        ld de, BLOCO
        ld c, F_ENUM_1
        call $0005
DIR_LOOP:
        or a
        jr nz, DIR_FIM
        call DIR_IMPRIME_ENTRADA
        ld c, F_ENUM_N
        call $0005
        jr DIR_LOOP
DIR_FIM:
        cp ERR_FIM
        jr nz, DIR_ERRO
        ld hl, (DIR_CONTA)
        call IMPRIME_DEC16
        ld hl, MSG_ARQUIVOS
        call IMPRIME
        ld hl, DIR_TOTAL
        call IMPRIME_DEC32
        ld hl, MSG_BYTES
        call IMPRIME
        call CRLF
        ld de, DISCO_BUF
        ld c, F_DISCO
        call $0005
        ld hl, DISCO_BUF+4      ; setores livres
        call IMPRIME_DEC32
        ld hl, MSG_SETORES_LIVRES
        call IMPRIME
        jp CRLF
DIR_ERRO:
        jp ERRO
PADRAO_TUDO:    db "*.*", 0
MSG_ARQUIVOS:   db " ARQUIVO(S) ", 0
MSG_BYTES:      db " BYTES", 0
MSG_SETORES_LIVRES: db " SETORES LIVRES", 0

DIR_IMPRIME_ENTRADA:
        ld hl, ENTRADA
        ld b, 8
        call IMPRIME_CAMPO
        call IMPRIME_ESPACO
        ld hl, ENTRADA+8
        ld b, 3
        call IMPRIME_CAMPO
        call IMPRIME_ESPACO
        ld a, (ENTRADA+11)
        and $10
        jr nz, DIR_EH_DIR
        ld hl, ENTRADA+28       ; tamanho
        call IMPRIME_DEC32_DIR
        ; soma ao total
        ld hl, DIR_TOTAL
        ld de, ENTRADA+28
        ld b, 4
        or a
DIR_SOMA:
        ld a, (de)
        adc a, (hl)
        ld (hl), a
        inc hl
        inc de
        djnz DIR_SOMA
        jr DIR_DATA
DIR_EH_DIR:
        ld hl, MSG_EH_DIR
        call IMPRIME
DIR_DATA:
        call IMPRIME_ESPACO
        ld hl, (ENTRADA+24)     ; data FAT
        call IMPRIME_DATA
        call CRLF
        ld hl, (DIR_CONTA)
        inc hl
        ld (DIR_CONTA), hl
        ret
MSG_EH_DIR:     db "   <DIR>   ", 0
IMPRIME_CAMPO:                  ; HL campo B largura, espacos a direita
        ld a, (hl)
        ld c, a
        push bc
        push hl
        call CONOUT_C
        pop hl
        pop bc
        inc hl
        djnz IMPRIME_CAMPO
        ret
IMPRIME_DATA:                   ; HL = data FAT
        push hl
        ld a, l
        and $1F
        call IMPRIME_2DIG
        ld c, '/'
        call CONOUT_C
        pop hl
        push hl
        ld a, l
        srl a
        srl a
        srl a
        srl a
        srl a                   ; mes, bits baixos (5-7)
        ld b, a
        ld a, h
        and 1                   ; mes, bit alto (8)
        add a, a
        add a, a
        add a, a
        or b
        call IMPRIME_2DIG
        ld c, '/'
        call CONOUT_C
        pop hl
        ld a, h
        srl a
        add a, 80               ; ano-1980 + 80 = ano-1900
        ; imprime 19xx/20xx simples: 1900+valor
        push af
        ld c, '1'
        cp 100
        jr c, DATA_19
        ld c, '2'
DATA_19:
        call CONOUT_C
        ld c, '9'
        pop af
        push af
        cp 100
        jr c, DATA_9
        ld c, '0'
DATA_9:
        call CONOUT_C
        pop af
        cp 100
        jr c, IMPRIME_2DIG
        sub 100
        jr IMPRIME_2DIG
IMPRIME_2DIG:                   ; A = 0..99
        push bc
        ld b, 0
IMPRIME_2D1:
        cp 10
        jr c, IMPRIME_2D2
        sub 10
        inc b
        jr IMPRIME_2D1
IMPRIME_2D2:
        push af
        ld a, b
        add a, '0'
        ld c, a
        call CONOUT_C
        pop af
        add a, '0'
        ld c, a
        call CONOUT_C
        pop bc
        ret

IMPRIME_DEC16:                  ; HL
        ld (DEC32), hl
        xor a
        ld (DEC32+2), a
        ld (DEC32+3), a
        jr IMPRIME_DEC32_BUF
IMPRIME_DEC32_DIR:              ; HL aponta 32 bits
IMPRIME_DEC32:                  ; HL aponta 32 bits
        push hl
        ld de, DEC32
        ld bc, 4
        ldir
        pop hl
IMPRIME_DEC32_BUF:
        ld hl, DEC_TEXTO+10
        ld (hl), 0
        ld b, 10
DEC_LOOP:
        push bc
        push hl
        call DIVIDE10           ; DEC32 /= 10, A = resto
        pop hl
        dec hl
        add a, '0'
        ld (hl), a
        pop bc
        djnz DEC_LOOP
        ; pula zeros a esquerda (mantem um)
        ld b, 9
DEC_PULA:
        ld a, (hl)
        cp '0'
        jr nz, DEC_IMPRIME
        inc hl
        djnz DEC_PULA
DEC_IMPRIME:
        jp IMPRIME
DIVIDE10:                       ; DEC32 (LE) /= 10; A = resto
        push bc
        push hl
        ld b, 32
        xor a                   ; resto
DIV10_LOOP:
        ld hl, DEC32
        sla (hl)
        inc hl
        rl (hl)
        inc hl
        rl (hl)
        inc hl
        rl (hl)
        rla                     ; resto = resto*2 + bit que saiu
        cp 10
        jr c, DIV10_PROX
        sub 10
        push af
        ld hl, DEC32
        set 0, (hl)             ; bit do quociente
        pop af
DIV10_PROX:
        djnz DIV10_LOOP
        pop hl
        pop bc
        ret

; ---- TYPE ----------------------------------------------------------------
CMD_TYPE:
        ld de, ARG1
        call LE_ARG
        jr z, SINTAXE_TYPE
        ld de, ARG1
        ld c, F_ABRE_LE
        call $0005
        or a
        jp nz, ERRO
TYPE_LOOP:
        ld hl, $0100
        ld (BLOCO), hl
        ld hl, 512
        ld (BLOCO+2), hl
        ld de, BLOCO
        ld c, F_LE
        call $0005
        or a
        jr nz, TYPE_ERRO
        ld a, h
        or l
        jr z, TYPE_FIM
        ld b, h
        ld c, l
        ld hl, $0100
TYPE_IMPRIME:
        ld a, (hl)
        cp 26                   ; ^Z fim de texto
        jr z, TYPE_FIM
        push bc
        push hl
        ld c, a
        call CONOUT_C
        pop hl
        pop bc
        inc hl
        dec bc
        ld a, b
        or c
        jr nz, TYPE_IMPRIME
        ; CTRL-C interrompe
        ld c, 11
        call $0005
        or a
        jr z, TYPE_LOOP
        ld c, 6
        ld e, $FF
        call $0005
        cp 3
        jr nz, TYPE_LOOP
TYPE_FIM:
        ld c, F_FECHA
        call $0005
        jp CRLF
TYPE_ERRO:
        push af
        ld c, F_FECHA
        call $0005
        pop af
        jp ERRO
SINTAXE_TYPE:
        ld hl, MSG_TYPE
        jp SINTAXE
MSG_TYPE:       db "TYPE ARQUIVO", 0

; ---- DEL ------------------------------------------------------------------
CMD_DEL:
        ld de, ARG1
        call LE_ARG
        jr z, SINTAXE_DEL
        xor a
        ld (DIR_CONTA), a
        ld (DIR_CONTA+1), a
DEL_LOOP:
        ld hl, ARG1
        ld (BLOCO), hl
        ld hl, ENTRADA
        ld (BLOCO+2), hl
        ld de, BLOCO
        ld c, F_ENUM_1
        call $0005
        or a
        jr nz, DEL_FIM
        ld a, (ENTRADA+11)
        and $10
        jr nz, DEL_FIM          ; nao apaga diretorio
        call MONTA_CAMINHO_ENTRADA  ; ARG2 = pai + nome achado
        ld de, ARG2
        ld c, F_APAGA
        call $0005
        or a
        jr nz, DEL_ERRO
        ld hl, (DIR_CONTA)
        inc hl
        ld (DIR_CONTA), hl
        jr DEL_LOOP
DEL_FIM:
        ld hl, (DIR_CONTA)
        ld a, h
        or l
        jr z, DEL_NENHUM
        call IMPRIME_DEC16
        ld hl, MSG_APAGADOS
        call IMPRIME
        jp CRLF
DEL_NENHUM:
        ld a, ERR_NAO_ACHOU
        jp ERRO
DEL_ERRO:
        jp ERRO
SINTAXE_DEL:
        ld hl, MSG_DEL
        jp SINTAXE
MSG_DEL:        db "DEL ARQUIVO", 0
MSG_APAGADOS:   db " APAGADO(S)", 0

; MONTA_CAMINHO_ENTRADA: ARG1 = padrao; ENTRADA = achado.
; ARG2 = diretorio do padrao + nome da entrada.
MONTA_CAMINHO_ENTRADA:
        ld hl, ARG1
        ld de, ARG2
        ld bc, 0                ; posicao depois da ultima barra
MCE_COPIA:
        ld a, (hl)
        ld (de), a
        or a
        jr z, MCE_NOME
        cp '\'
        jr z, MCE_BARRA
        cp '/'
        jr nz, MCE_PROX
MCE_BARRA:
        push de
        pop bc
        inc bc
MCE_PROX:
        inc hl
        inc de
        jr MCE_COPIA
MCE_NOME:
        ld a, b
        or c
        jr nz, MCE_TEM_PAI
        ld de, ARG2
        jr MCE_ANEXA
MCE_TEM_PAI:
        ld d, b
        ld e, c
MCE_ANEXA:
        ld hl, ENTRADA
        ld b, 8
        call ANEXA_CAMPO
        ld a, (ENTRADA+8)
        cp ' '
        jr z, MCE_FIM
        ld a, '.'
        ld (de), a
        inc de
        ld hl, ENTRADA+8
        ld b, 3
        call ANEXA_CAMPO
MCE_FIM:
        xor a
        ld (de), a
        ret
ANEXA_CAMPO:
        ld a, (hl)
        cp ' '
        jr z, ANEXA_PULA
        ld (de), a
        inc de
ANEXA_PULA:
        inc hl
        djnz ANEXA_CAMPO
        ret

; ---- REN -------------------------------------------------------------------
CMD_REN:
        ld de, ARG1
        call LE_ARG
        jr z, SINTAXE_REN
        ld de, ARG2
        call LE_ARG
        jr z, SINTAXE_REN
        ld hl, ARG1
        ld (BLOCO), hl
        ld hl, ARG2
        ld (BLOCO+2), hl
        ld de, BLOCO
        ld c, F_RENOMEIA
        call $0005
        or a
        ret z
        jp ERRO
SINTAXE_REN:
        ld hl, MSG_REN
        jp SINTAXE
MSG_REN:        db "REN ANTIGO NOVO", 0

; ---- DATE --------------------------------------------------------------------
CMD_DATE:
        ld de, ARG1
        call LE_ARG
        jr nz, DATE_GRAVA
        xor a
        ld (BLOCO), a
        ld (BLOCO+1), a
        ld (BLOCO+2), a
        ld (BLOCO+3), a
        ld de, BLOCO
        ld c, F_DATA
        call $0005
        ld hl, (BLOCO+2)
        call IMPRIME_DATA
        jp CRLF
DATE_GRAVA:
        ; acerto de data: programa externo via F_DATA (sem RTC)
        ld hl, MSG_DATE
        jp SINTAXE
MSG_DATE:       db "DATE", 0

; ---- COPY ----------------------------------------------------------------------
CMD_COPY:
        ld de, ARG1
        call LE_ARG
        jr z, SINTAXE_COPY
        ld de, ARG2
        call LE_ARG
        jr z, SINTAXE_COPY
        xor a
        ld (DIR_CONTA), a
        ld (DIR_CONTA+1), a
COPY_UM:
        call COPIA_UM_ARQUIVO   ; ARG1 origem, ARG2 destino
        or a
        jp nz, ERRO
        ld hl, MSG_UM_COPIADO
        call IMPRIME
        jp CRLF
SINTAXE_COPY:
        ld hl, MSG_COPY
        jp SINTAXE
MSG_COPY:       db "COPY ORIGEM DESTINO", 0
MSG_UM_COPIADO: db "1 ARQUIVO COPIADO", 0

; COPIA_UM_ARQUIVO: ARG1 -> ARG2 (destino pode ser diretorio).
; A = erro. Copia em blocos de 4 KiB relendo/regravando por posicao,
; porque o CH376S tem um unico arquivo aberto por vez.
COPIA_UM_ARQUIVO:
        ; origem precisa existir e ser arquivo antes de criar destino
        ld de, ARG1
        ld c, F_STAT
        call $0005
        or a
        ret nz
        ld a, b
        and $10
        ld a, ERR_DIR
        ret nz
        ; destino e diretorio? anexa nome da origem
        ld de, ARG2
        ld c, F_STAT
        call $0005
        or a
        jr nz, COPIA_DESTINO_OK
        ld a, b
        and $10
        jr z, COPIA_DESTINO_OK
        ld hl, ARG2
COPIA_ATE_FIM:
        ld a, (hl)
        or a
        jr z, COPIA_BARRA
        inc hl
        jr COPIA_ATE_FIM
COPIA_BARRA:
        dec hl
        ld a, (hl)
        inc hl
        cp '\'
        jr z, COPIA_ANEXA
        cp '/'
        jr z, COPIA_ANEXA
        ld (hl), '\'
        inc hl
COPIA_ANEXA:
        ex de, hl
        call NOME_BASE_ARG1     ; anexa basename de ARG1 em DE
COPIA_DESTINO_OK:
        ; cria/trunca destino
        ld de, ARG2
        ld c, F_ABRE_ESCREVE
        call $0005
        or a
        ret nz
        ld c, F_FECHA
        call $0005
        xor a
        ld (OFFSET32), a
        ld (OFFSET32+1), a
        ld (OFFSET32+2), a
        ld (OFFSET32+3), a
COPIA_LOOP:
        ld hl, ARG1
        ld (BLOCO), hl
        ld hl, $0100
        ld (BLOCO+2), hl
        ld hl, 4096
        ld (BLOCO+4), hl
        ld hl, (OFFSET32)
        ld (BLOCO+6), hl
        ld hl, (OFFSET32+2)
        ld (BLOCO+8), hl
        ld de, BLOCO
        ld c, F_LE_AT
        call $0005
        or a
        ret nz
        ld a, h
        or l
        ret z                   ; fim
        push hl
        ld hl, ARG2
        ld (BLOCO), hl
        ld hl, $0100
        ld (BLOCO+2), hl
        pop hl
        ld (BLOCO+4), hl
        push hl
        ld hl, (OFFSET32)
        ld (BLOCO+6), hl
        ld hl, (OFFSET32+2)
        ld (BLOCO+8), hl
        ld de, BLOCO
        ld c, F_ESCREVE_AT
        call $0005
        pop hl
        or a
        ret nz
        ; OFFSET32 += HL
        ld de, (OFFSET32)
        add hl, de
        ld (OFFSET32), hl
        jr nc, COPIA_LOOP
        ld hl, (OFFSET32+2)
        inc hl
        ld (OFFSET32+2), hl
        jr COPIA_LOOP

NOME_BASE_ARG1:                 ; DE = destino; anexa basename ARG1
        ld hl, ARG1
        ld bc, ARG1
NOME_BASE1:
        ld a, (hl)
        or a
        jr z, NOME_BASE2
        cp '\'
        jr z, NOME_BASE_BARRA
        cp '/'
        jr nz, NOME_BASE_PROX
NOME_BASE_BARRA:
        push hl
        pop bc
        inc bc
NOME_BASE_PROX:
        inc hl
        jr NOME_BASE1
NOME_BASE2:
        ld h, b
        ld l, c
NOME_BASE3:
        ld a, (hl)
        ld (de), a
        or a
        ret z
        inc hl
        inc de
        jr NOME_BASE3

COPIA_TEXTO_CMD:                ; HL -> DE ate zero
        ld a, (hl)
        ld (de), a
        or a
        ret z
        inc hl
        inc de
        jr COPIA_TEXTO_CMD

; ---- Programas .COM e .BAT ------------------------------------------------------
EXECUTA_PROGRAMA:               ; HL = linha (nome + argumentos)
        ld (LINHA_ATUAL), hl
        ld de, ARG1
        ld (ARGS), hl
        call LE_ARG             ; ARG1 = nome do programa
        ; tem extensao?
        ld hl, ARG1
        ld b, 0
PROG_EXT:
        ld a, (hl)
        or a
        jr z, PROG_SEM_EXT
        cp '.'
        jr z, PROG_COM_EXT
        cp '\'
        jr z, PROG_BARRA
        cp '/'
        jr nz, PROG_PROX
PROG_BARRA:
        ld b, 0
        jr PROG_PROX2
PROG_PROX:
        inc b
PROG_PROX2:
        inc hl
        jr PROG_EXT
PROG_COM_EXT:
        inc hl
        ld a, (hl)
        cp 'B'
        jr z, PROG_BAT
        jr PROG_COM
PROG_BAT:
        ld de, ARG1
        jp EXECUTA_BATCH
PROG_SEM_EXT:
        ; tenta .COM
        push hl
        ld (hl), '.'
        inc hl
        ld (hl), 'C'
        inc hl
        ld (hl), 'O'
        inc hl
        ld (hl), 'M'
        inc hl
        ld (hl), 0
        pop hl
        push hl
        call PROG_CARREGA
        pop hl
        or a
        ret z
        cp ERR_NAO_ACHOU
        jr nz, PROG_ERRO
        ; tenta .BAT
        inc hl
        ld (hl), 'B'
        inc hl
        ld (hl), 'A'
        inc hl
        ld (hl), 'T'
        inc hl
        ld (hl), 0
        ld de, ARG1
        call EXECUTA_BATCH
        or a
        ret z
        cp ERR_NAO_ACHOU
        jr nz, PROG_ERRO
        ld hl, MSG_COMANDO
        jp IMPRIME
PROG_COM:
        call PROG_CARREGA
        or a
        ret z
        cp ERR_NAO_ACHOU
        jr nz, PROG_ERRO
        ld hl, MSG_COMANDO
        jp IMPRIME
PROG_ERRO:
        jp ERRO

PROG_CARREGA:                   ; ARG1 = caminho .COM; A = erro
        ld de, ARG1
        ld c, F_ABRE_LE
        call $0005
        or a
        ret nz
        ld hl, TPA_BASE
        ld (BLOCO), hl
        ld hl, CMD_BASE-TPA_BASE
        ld (BLOCO+2), hl
        ld de, BLOCO
        ld c, F_LE
        call $0005
        push af
        push hl
        ld c, F_FECHA
        call $0005
        pop hl
        pop af
        or a
        ret nz
        ld a, h
        or l
        jr z, PROG_VAZIO
        ; cauda de comando em $0080 e FCBs padrao
        call MONTA_CAUDA_FCB
        ld (SP_SALVO), sp
        ld sp, CMD_BASE
        call TPA_BASE
        ld sp, (SP_SALVO)
        xor a
        ret
PROG_VAZIO:
        ld a, ERR_CAMINHO
        ret

MONTA_CAUDA_FCB:
        ; FCB1 e FCB2 primeiro: limpar o FCB2 ($006C, 36 bytes)
        ; alcanca $0080, onde a cauda vai depois.
        ld hl, (ARGS)
        ld (ARGS_SALVO), hl
        ld de, ARG2
        call LE_ARG
        ld de, ARG2
        ld hl, FCB_PADRAO
        call MONTA_FCB
        ld de, ARG2
        call LE_ARG
        ld de, ARG2
        ld hl, FCB_PADRAO+16
        call MONTA_FCB
        ld hl, (ARGS_SALVO)
        ld (ARGS), hl
        call PULA_ESPACOS
        ld de, $0081
        ld b, 0
CAUDA_COPIA:
        ld a, (hl)
        or a
        jr z, CAUDA_FIM
        ld (de), a
        inc hl
        inc de
        inc b
        ld a, b
        cp 126
        jr c, CAUDA_COPIA
CAUDA_FIM:
        ld a, b
        ld ($0080), a
        xor a
        ld (de), a
        ret
MONTA_FCB:                      ; DE=nome HL=FCB (36 bytes)
        push hl                 ; base do FCB
        ld (hl), 0              ; drive padrao
        inc hl
        ld b, 11
        ld a, ' '
MONTA_FCB_LIMPA:
        ld (hl), a
        inc hl
        djnz MONTA_FCB_LIMPA
        ld b, 24
        xor a
MONTA_FCB_ZERA:
        ld (hl), a
        inc hl
        djnz MONTA_FCB_ZERA
        ; drive opcional "A:"
        inc de
        ld a, (de)
        dec de
        cp ':'
        jr nz, MONTA_FCB_BARRA_INI
        ld a, (de)
        sub 'A'-1
        pop hl
        push hl
        ld (hl), a
        inc de
        inc de
MONTA_FCB_BARRA_INI:
        ; pula diretorio do nome: BC = inicio do componente final
        push de
        pop bc
MONTA_FCB_BARRA:
        ld a, (de)
        or a
        jr z, MONTA_FCB_NOME
        cp '\'
        jr z, MONTA_FCB_ACHOU_BARRA
        cp '/'
        jr nz, MONTA_FCB_PROX
MONTA_FCB_ACHOU_BARRA:
        push de
        pop bc
        inc bc
MONTA_FCB_PROX:
        inc de
        jr MONTA_FCB_BARRA
MONTA_FCB_NOME:
        ld d, b
        ld e, c
        pop hl
        push hl
        inc hl                  ; FCB+1: campo do nome
        ld b, 8
        call MONTA_FCB_CAMPO
        ; DE esta no '.' ou no zero; HL pode estar no meio do nome
        ld a, (de)
        or a
        jr z, MONTA_FCB_FIM
        inc de                  ; pula o '.'
        pop hl
        push hl
        ld bc, 9
        add hl, bc              ; FCB+9: campo da extensao
        ld b, 3
        call MONTA_FCB_CAMPO
MONTA_FCB_FIM:
        pop hl
        ret
MONTA_FCB_CAMPO:                ; DE fonte, HL destino, B largura;
                                ; para em zero/'.'; '*' enche com '?'
        ld a, (de)
        or a
        ret z
        cp '.'
        ret z
        cp '*'
        jr z, MONTA_FCB_ESTRELA
        ld (hl), a
        inc hl
        inc de
        djnz MONTA_FCB_CAMPO
        ; campo cheio: avanca a fonte ate '.' ou zero
MONTA_FCB_PULA:
        ld a, (de)
        or a
        ret z
        cp '.'
        ret z
        inc de
        jr MONTA_FCB_PULA
MONTA_FCB_ESTRELA:
        ld a, '?'
MONTA_FCB_ESTRELA1:
        ld (hl), a
        inc hl
        djnz MONTA_FCB_ESTRELA1
        jr MONTA_FCB_PULA

; EXECUTA_BATCH: DE = caminho .BAT; A = erro (0 ok)
EXECUTA_BATCH:
        ld c, F_ABRE_LE
        call $0005
        or a
        ret nz
        ld hl, BATCH_BUF
        ld (BLOCO), hl
        ld hl, 8192
        ld (BLOCO+2), hl
        ld de, BLOCO
        ld c, F_LE
        call $0005
        push af
        push hl
        ld c, F_FECHA
        call $0005
        pop hl
        pop af
        or a
        ret nz
        ld de, BATCH_BUF
        add hl, de
        ld (hl), 0
        ld hl, BATCH_BUF
BATCH_LINHA:
        ld a, (hl)
        or a
        jr z, BATCH_FIM
        push hl
        ; isola a linha (CR/LF viram zero)
BATCH_ISOLA:
        ld a, (hl)
        or a
        jr z, BATCH_EXEC
        cp 13
        jr z, BATCH_CORTA
        cp 10
        jr z, BATCH_CORTA
        inc hl
        jr BATCH_ISOLA
BATCH_CORTA:
        ld (hl), 0
        inc hl
        ld a, (hl)
        cp 10
        jr nz, BATCH_EXEC
        inc hl
BATCH_EXEC:
        ld (BATCH_PROX), hl
        pop hl
        push hl
        call EXECUTA_LINHA
        pop hl
        ld hl, (BATCH_PROX)
        jr BATCH_LINHA
BATCH_FIM:
        xor a
        ret

BATCH_BUF       equ $9000

; ---- Variaveis ------------------------------------------------------------------
FRIO_FLAG:      db 0
ARGS:           dw 0
ARGS_SALVO:     dw 0
SP_SALVO:       dw 0
LINHA_ATUAL:    dw 0
BATCH_PROX:     dw 0
DIR_CONTA:      dw 0
DIR_TOTAL:      ds 4
DEC32           equ BLOCO
DEC_TEXTO       equ LINHA_BUF
OFFSET32:       ds 4
BLOCO:          ds 10
CMD_BUF:        ds 10
CWD_BUF:        ds 65
ENTRADA         equ CWD_BUF
DISCO_BUF       equ CWD_BUF+32
ARG1:           ds 65
ARG2:           ds 65
LINHA_BUF:      ds 90

        end
