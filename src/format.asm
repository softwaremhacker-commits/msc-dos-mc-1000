; MSC-DOS - FORMAT.COM, formatador FAT16 do pendrive
; Preparado por Marcelo Coelho Silva.
;
; Programa externo, como no MSX-DOS. Formata o pendrive como volume
; FAT16 unico (sem particao), escrevendo setor de boot, duas FATs e
; raiz vazia pelos comandos de setor do CH376S atraves da funcao
; F_SETOR do nucleo. Volumes acima de 2 GiB sao recusados: formate
; no PC em FAT32 (o MSC-DOS le FAT12/16/32 igualmente).
; A semantica exata dos comandos de setor do chip e ponto de
; integracao a conferir no datasheet/hardware antes do uso real.
; APAGA TUDO: pede confirmacao digitada.

        include "mapa.inc"

        org TPA_BASE
        jp INICIO
        db "MSC-FMT", 0

INICIO:
        ld hl, MSG_AVISO
        call IMPRIME
        ld hl, LINHA
        ld (hl), 10
        ex de, hl
        ld c, 10
        call $0005
        ld hl, LINHA+2
        ld a, (hl)
        cp 'S'
        jp nz, CANCELA
        inc hl
        ld a, (hl)
        cp 'I'
        jp nz, CANCELA
        inc hl
        ld a, (hl)
        cp 'M'
        jp nz, CANCELA
        ; total de setores do volume
        ld de, DISCO_BUF
        ld c, F_DISCO
        call $0005
        or a
        jp nz, ERRO_DISCO
        ld hl, DISCO_BUF
        ld de, TOTAL
        ld bc, 4
        ldir
        ld a, (TOTAL+3)
        or a
        jp nz, GRANDE
        ld a, (TOTAL+2)
        cp $41
        jp nc, GRANDE
        ld a, (TOTAL+1)
        cp $20
        jp c, PEQUENO
        ; setores por cluster
        ld a, 1
        ld (SPC), a
        ld a, (TOTAL+2)
        or a
        jr nz, SPC_GRANDE
        ld a, (TOTAL+1)
        cp $80
        jr c, GEOMETRIA
        ld a, 2
        ld (SPC), a
        jr GEOMETRIA
SPC_GRANDE:
        cp 1
        jr z, SPC4
        cp 4
        jr c, SPC8
        cp 16
        jr c, SPC32
        ld a, 64
        jr SPC_GRAVA
SPC4:   ld a, 4
        jr SPC_GRAVA
SPC8:   ld a, 8
        jr SPC_GRAVA
SPC32:  ld a, 32
SPC_GRAVA:
        ld (SPC), a
GEOMETRIA:
        ld hl, (TOTAL)
        ld a, (TOTAL+2)
        ld e, a
        ld d, 0
        ld a, (SPC)
DIVIDE: cp 1
        jr z, DIVIDIDO
        srl a
        srl d
        rr e
        rr h
        rr l
        jr DIVIDE
DIVIDIDO:
        ld a, h
        add a, 2
        ld (FAT_SETORES), a
        ld a, e
        or a
        jr z, MONTA_BOOT
        ld a, (FAT_SETORES)
        add a, 64
        ld (FAT_SETORES), a
MONTA_BOOT:
        call LIMPA_SETOR
        ld hl, SETOR_BUF
        ld (hl), $EB
        inc hl
        ld (hl), $3C
        inc hl
        ld (hl), $90
        inc hl
        ld de, OEM
        ld b, 8
        call COPIA_B
        ld hl, SETOR_BUF+11
        ld (hl), 0
        inc hl
        ld (hl), 2              ; 512 bytes/setor
        inc hl
        ld a, (SPC)
        ld (hl), a
        inc hl
        ld (hl), 1              ; reservados
        inc hl
        ld (hl), 0
        inc hl
        ld (hl), 2              ; FATs
        inc hl
        ld (hl), 0
        inc hl
        ld (hl), 2              ; 512 entradas na raiz
        inc hl
        ld a, (TOTAL+2)
        or a
        jr nz, TOTAL32
        ld a, (TOTAL)
        ld (hl), a
        inc hl
        ld a, (TOTAL+1)
        ld (hl), a
        inc hl
        jr MIDIA
TOTAL32:
        ld (hl), 0
        inc hl
        ld (hl), 0
        inc hl
MIDIA:  ld (hl), $F8
        inc hl
        ld a, (FAT_SETORES)
        ld (hl), a
        inc hl
        ld (hl), 0
        inc hl
        ld (hl), 63
        inc hl
        ld (hl), 0
        inc hl
        ld (hl), 255
        inc hl
        ld (hl), 0
        inc hl
        ld b, 4
OCULTOS:
        ld (hl), 0
        inc hl
        djnz OCULTOS
        ld de, TOTAL
        ld b, 4
        call COPIA_B
        ld (hl), $80
        inc hl
        ld (hl), 0
        inc hl
        ld (hl), $29
        inc hl
        ld de, SERIAL
        ld b, 4
        call COPIA_B
        ld de, ROTULO
        ld b, 11
        call COPIA_B
        ld de, TIPO
        ld b, 8
        call COPIA_B
        ld hl, SETOR_BUF+510
        ld (hl), $55
        inc hl
        ld (hl), $AA
        ld hl, 0
        ld (LBA), hl
        ld (LBA+2), hl
        call GRAVA
        jr nz, ERRO_DISCO
        ; FATs
        call LIMPA_SETOR
        ld hl, SETOR_BUF
        ld (hl), $F8
        inc hl
        ld (hl), $FF
        inc hl
        ld (hl), $FF
        inc hl
        ld (hl), $FF
        ld hl, 1
        ld (LBA), hl
        call GRAVA_FAT
        jr nz, ERRO_DISCO
        ld a, (FAT_SETORES)
        inc a
        ld l, a
        ld h, 0
        ld (LBA), hl
        call GRAVA_FAT
        jr nz, ERRO_DISCO
        ; raiz zerada: 32 setores
        call LIMPA_SETOR
        ld a, (FAT_SETORES)
        add a, a
        inc a
        ld l, a
        ld h, 0
        ld (LBA), hl
        ld b, 32
RAIZ:   push bc
        call GRAVA
        pop bc
        jr nz, ERRO_DISCO
        call PROXIMO_LBA
        djnz RAIZ
        ld hl, MSG_PRONTO
        call IMPRIME
        ret
CANCELA:
        ld hl, MSG_CANCELADO
        call IMPRIME
        ret
GRANDE:
        ld hl, MSG_GRANDE
        call IMPRIME
        ret
PEQUENO:
        ld hl, MSG_PEQUENO
        call IMPRIME
        ret
ERRO_DISCO:
        ld hl, MSG_ERRO
        call IMPRIME
        ret

GRAVA_FAT:
        call GRAVA
        ret nz
        call PROXIMO_LBA
        ld hl, SETOR_BUF
        ld b, 4
GRAVA_FAT_ZERA:
        ld (hl), 0
        inc hl
        djnz GRAVA_FAT_ZERA
        ld a, (FAT_SETORES)
        dec a
        ret z
        ld b, a
GRAVA_FAT1:
        push bc
        call GRAVA
        pop bc
        ret nz
        call PROXIMO_LBA
        djnz GRAVA_FAT1
        xor a
        ret
PROXIMO_LBA:
        ld hl, (LBA)
        inc hl
        ld (LBA), hl
        ret
GRAVA:                          ; A = erro
        ld hl, SETOR_BUF
        ld (BLOCO), hl
        ld hl, (LBA)
        ld (BLOCO+2), hl
        ld hl, (LBA+2)
        ld (BLOCO+4), hl
        ld de, BLOCO
        ld c, F_SETOR
        call $0005
        or a
        ret
LIMPA_SETOR:
        ld hl, SETOR_BUF
        ld bc, 512
LIMPA1: ld (hl), 0
        inc hl
        dec bc
        ld a, b
        or c
        jr nz, LIMPA1
        ret
COPIA_B:                        ; DE -> HL, B bytes
        ld a, (de)
        ld (hl), a
        inc hl
        inc de
        djnz COPIA_B
        ret
IMPRIME:
        ld a, (hl)
        or a
        ret z
        push hl
        ld e, a
        ld c, 2
        call $0005
        pop hl
        inc hl
        jr IMPRIME

MSG_AVISO:      db "FORMATAR APAGA TUDO DO PENDRIVE.", 13, 10
                db "DIGITE SIM PARA CONTINUAR: ", 0
MSG_CANCELADO:  db "CANCELADO.", 13, 10, 0
MSG_PRONTO:     db "FORMATADO EM FAT16. COPIE MSCDOS.SYS E COMMAND.COM", 13, 10, 0
MSG_GRANDE:     db "ACIMA DE 2 GIB: FORMATE NO PC EM FAT32.", 13, 10, 0
MSG_PEQUENO:    db "PENDRIVE PEQUENO DEMAIS.", 13, 10, 0
MSG_ERRO:       db "ERRO DE DISCO.", 13, 10, 0
OEM:            db "MSCDOS  "
SERIAL:         db "MSCD"
ROTULO:         db "MSC-DOS    "
TIPO:           db "FAT16   "

TOTAL:          ds 4
LBA:            ds 4
SPC:            db 0
FAT_SETORES:    db 0
BLOCO:          ds 6
DISCO_BUF:      ds 9
LINHA:          ds 12
SETOR_BUF       equ $2000

        end
