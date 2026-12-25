; MSC-DOS - BIOS: console 64x24, teclado, Centronics e RS-232
; Preparado por Marcelo Coelho Silva.
;
; Console oficial 64 colunas x 24 linhas sobre o MC6847 em RG6
; (256x192, celula 4x8, glifo 3x7), o mesmo formato do MCS-CPM.
; Sem sombra de texto: a rolagem copia o mapa de bits na VRAM e o
; cursor inverte os nibbles da celula atual. A janela de VRAM
; $8000-$9FFF abre so para escrever na tela e volta a RAM em
; seguida; programa nenhum percebe a janela no meio da area dele.
; Teclado da matriz do MC-1000 pelos registradores 14/15 do
; AY-3-8910 (linhas Y0-Y7 ativas em baixo, colunas bits 0-5,
; SHIFT bit 6, CTRL bit 7). Nao ha tecla de barra invertida:
; CTRL+/ produz '\' e o sistema aceita '/' como separador.
; Centronics e RS-232 sao os da PL48 (portas $0C/$0D e $0E/$0F,
; UART 16550 a 9600 8N1). Origem do esqueleto: BIOS do MCS-CPM
; (src/bios-mcs-cpm.asm daquele projeto), adaptada e completada.

        include "mapa.inc"

        org BIOS_BASE

; ---- Tabela de saltos padrao CP/M + extensoes ----------------------
        jp BOOT
        jp WBOOT
        jp CONST
        jp CONIN
        jp CONOUT
        jp LIST
        jp PUNCH
        jp READER
        jp HOME
        jp SELDSK
        jp SETTRK
        jp SETSEC
        jp SETDMA
        jp READ
        jp WRITE
        jp LISTST
        jp SECTRAN
        jp BIOS_INICIA
        jp CLS
        jp AUXST
        jp LER_TICKS

BOOT:
        ld sp, PILHA_SISTEMA
        call BIOS_INICIA
        jp NUC_FRIO
WBOOT:
        ld sp, PILHA_SISTEMA
        jp NUC_QUENTE

BIOS_INICIA:
        di
        ld a, $C3               ; JP no vetor da interrupcao do 555
        ld ($0038), a
        ld hl, TRATA_555
        ld ($0039), hl
        im 1
        ei
        call UART_INICIA
        ; cai em CLS
CLS:
        xor a
        ld (CON_COL), a
        ld (CON_LIN), a
        ld (ESC_ESTADO), a
        ld (CURSOR_VIS), a
        di
        ld a, VIDEO_RG6+1       ; abre janela VRAM
        out (PORTA_VIDEO), a
        ld hl, $8000
        ld bc, 6144
CLS1:   ld (hl), 0
        inc hl
        dec bc
        ld a, b
        or c
        jr nz, CLS1
        ld a, VIDEO_RG6         ; fecha janela: volta RAM
        out (PORTA_VIDEO), a
        ei
        ret

TRATA_555:                      ; interrupcao periodica: relogio+cursor
        push af
        push hl
        push bc
        push de
        ld hl, (TICKS)
        inc hl
        ld (TICKS), hl
        ld a, l
        and $0F
        jr nz, TRATA_FIM
        call INVERTE_CURSOR
TRATA_FIM:
        pop de
        pop bc
        pop hl
        pop af
        ei
        reti

LER_TICKS:
        ld hl, (TICKS)
        ret

INVERTE_CURSOR:                 ; inverte nibbles da celula atual
        ld a, (CURSOR_VIS)
        xor 1
        ld (CURSOR_VIS), a
        ld a, (CON_LIN)
        ld d, a
        ld a, (CON_COL)
        ld e, a
        call ENDERECO_CELULA    ; HL = VRAM, A = mascara do nibble
        ld c, a
        di
        ld a, VIDEO_RG6+1
        out (PORTA_VIDEO), a
        ld b, 8
INV_CUR1:
        ld a, (hl)
        xor c
        ld (hl), a
        push de
        ld de, 32
        add hl, de
        pop de
        djnz INV_CUR1
        ld a, VIDEO_RG6
        out (PORTA_VIDEO), a
        ei
        ret

ENDERECO_CELULA:                ; D=linha E=coluna -> HL, A=mascara
        ld a, d
        add a, $80
        ld h, a
        ld a, e
        srl a
        ld l, a
        ld a, e
        and 1
        jr nz, END_IMPAR
        ld a, $F0
        ret
END_IMPAR:
        ld a, $0F
        ret

; ---- Console: saida -------------------------------------------------
; CONOUT: C = caractere. CR, LF, BS, TAB e sequencias VT52:
; ESC Y linha+32 coluna+32, ESC H casa, ESC E limpa, ESC K limpa
; ate o fim da linha, ESC J limpa ate o fim da tela, ESC p/q inverso.
CONOUT:
        push af
        push bc
        push de
        push hl
        ld a, (CURSOR_VIS)
        or a
        call nz, INVERTE_CURSOR ; apaga cursor antes de escrever
        ld a, (ESC_ESTADO)
        or a
        jp nz, CONOUT_ESC
        ld a, c
        cp $1B
        jr z, CONOUT_ESC_INI
        cp 13
        jr z, CONOUT_CR
        cp 10
        jr z, CONOUT_LF
        cp 8
        jr z, CONOUT_BS
        cp 9
        jr z, CONOUT_TAB
        cp ' '
        jr c, CONOUT_FIM
        cp 'a'
        jr c, CONOUT_GRAVA
        cp 'z'+1
        jr nc, CONOUT_GRAVA
        sub 32                  ; minuscula vira maiuscula no console
        ld c, a
CONOUT_GRAVA:
        ld a, (CON_LIN)
        ld d, a
        ld a, (CON_COL)
        ld e, a
        ld a, c
        call DESENHA_CELULA     ; A=caractere D=linha E=coluna
        ld a, (CON_COL)
        inc a
        cp 64
        jr c, CONOUT_COL
        xor a                   ; quebra automatica na coluna 64
        ld (CON_COL), a
        jr CONOUT_LF
CONOUT_COL:
        ld (CON_COL), a
        jr CONOUT_FIM
CONOUT_CR:
        xor a
        ld (CON_COL), a
        jr CONOUT_FIM
CONOUT_BS:
        ld a, (CON_COL)
        or a
        jr z, CONOUT_FIM
        dec a
        ld (CON_COL), a
        jr CONOUT_FIM
CONOUT_TAB:
        ld a, (CON_COL)
        and $F8
        add a, 8
        cp 64
        jr c, CONOUT_COL
        xor a
        ld (CON_COL), a
        jr CONOUT_LF
CONOUT_LF:
        ld a, (CON_LIN)
        inc a
        cp 24
        jr c, CONOUT_LIN
        call ROLA_TELA
        ld a, 23
CONOUT_LIN:
        ld (CON_LIN), a
CONOUT_FIM:
        pop hl
        pop de
        pop bc
        pop af
        ret
CONOUT_ESC_INI:
        ld a, 1
        ld (ESC_ESTADO), a
        jr CONOUT_FIM
CONOUT_ESC:
        cp 2
        jr z, CONOUT_ESC_LIN
        cp 3
        jr z, CONOUT_ESC_COL
        xor a
        ld (ESC_ESTADO), a
        ld a, c
        cp 'Y'
        jr z, CONOUT_ESC_Y
        cp 'H'
        jr z, CONOUT_CASA
        cp 'E'
        jr z, CONOUT_LIMPA
        cp 'K'
        jr z, CONOUT_LIMPA_EOL
        cp 'J'
        jr z, CONOUT_LIMPA_EOS
        cp 'p'
        jr z, CONOUT_INV_ON
        cp 'q'
        jr z, CONOUT_INV_OFF
        jr CONOUT_FIM
CONOUT_ESC_Y:
        ld a, 2
        ld (ESC_ESTADO), a
        jr CONOUT_FIM
CONOUT_ESC_LIN:
        ld a, c
        sub 32
        cp 24
        jr c, CONOUT_EL1
        ld a, 23
CONOUT_EL1:
        ld (CON_LIN), a
        ld a, 3
        ld (ESC_ESTADO), a
        jr CONOUT_FIM
CONOUT_ESC_COL:
        xor a
        ld (ESC_ESTADO), a
        ld a, c
        sub 32
        cp 64
        jr c, CONOUT_EC1
        ld a, 63
CONOUT_EC1:
        ld (CON_COL), a
        jr CONOUT_FIM
CONOUT_CASA:
        xor a
        ld (CON_COL), a
        ld (CON_LIN), a
        jr CONOUT_FIM
CONOUT_LIMPA:
        call CLS
        jr CONOUT_FIM
CONOUT_INV_ON:
        ld a, 1
        ld (CON_ATRIB), a
        jr CONOUT_FIM
CONOUT_INV_OFF:
        xor a
        ld (CON_ATRIB), a
        jr CONOUT_FIM
CONOUT_LIMPA_EOL:
        ld a, (CON_LIN)
        ld d, a
        ld a, (CON_COL)
        ld e, a
CONOUT_EOL1:
        ld a, ' '
        push de
        call DESENHA_CELULA
        pop de
        inc e
        ld a, e
        cp 64
        jr c, CONOUT_EOL1
        jp CONOUT_FIM
CONOUT_LIMPA_EOS:
        ; limpa da linha atual (da coluna) ate o fim da tela
        ld a, (CON_LIN)
        ld d, a
        ld a, (CON_COL)
        ld e, a
CONOUT_EOS1:
        ld a, ' '
        push de
        call DESENHA_CELULA
        pop de
        inc e
        ld a, e
        cp 64
        jr c, CONOUT_EOS1
        ld e, 0
        inc d
        ld a, d
        cp 24
        jr c, CONOUT_EOS1
        jp CONOUT_FIM

ROLA_TELA:
        di
        ld a, VIDEO_RG6+1
        out (PORTA_VIDEO), a
        ld hl, $8100            ; linha 1
        ld de, $8000            ; linha 0
        ld bc, 6144-256
        ldir
        ld hl, $9700            ; ultima linha de texto
        ld bc, 256
ROLA1:  ld (hl), 0
        inc hl
        dec bc
        ld a, b
        or c
        jr nz, ROLA1
        ld a, VIDEO_RG6
        out (PORTA_VIDEO), a
        ei
        ret

DESENHA_CELULA:
        push bc
        push de
        cp ' '
        jr nc, DC1
        ld a, ' '
DC1:    cp $60
        jr c, DC2
        ld a, '?'
DC2:    sub ' '
        ld l, a
        ld h, 0
        ld b, h
        ld c, l
        add hl, hl
        add hl, bc              ; (c-32)*3
        ld bc, FONTE
        add hl, bc
        ld de, DC_BITS
        ld bc, 3
        ldir                    ; glifo empacotado
        pop de                  ; D=linha E=coluna originais
        push de
        call ENDERECO_CELULA    ; HL = VRAM, A = mascara
        ld c, a
        di
        ld a, VIDEO_RG6+1
        out (PORTA_VIDEO), a
        ld d, 8
DC_LOOP:
        ld a, d
        cp 1
        jr z, DC_BRANCO
        ld a, (DC_BITS)
        srl a
        srl a
        srl a
        srl a
        srl a                   ; 3 bits da linha
        push bc
        push de
        push hl
        ld b, 3                 ; avanca o registro de bits
DC_DESLOCA_BITS:
        ld hl, DC_BITS+2
        sla (hl)
        dec hl
        rl (hl)
        dec hl
        rl (hl)
        djnz DC_DESLOCA_BITS
        pop hl
        pop de
        pop bc
        jr DC_PIXEL
DC_BRANCO:
        xor a
DC_PIXEL:
        add a, a                ; glifo nos bits 3-1 do nibble
        ld e, a
        ld a, (CON_ATRIB)
        or a
        jr z, DC_SEM_INV
        ld a, e
        xor $0E
        or 1
        ld e, a
DC_SEM_INV:
        ld a, c
        cp $F0
        jr nz, DC_JUNTA
        ld a, e
        add a, a
        add a, a
        add a, a
        add a, a
        ld e, a
DC_JUNTA:
        ld a, c
        cpl
        and (hl)
        or e
        ld (hl), a
        push de
        ld de, 32
        add hl, de
        pop de
        dec d
        jr nz, DC_LOOP
        ld a, VIDEO_RG6
        out (PORTA_VIDEO), a
        ei
        pop de
        pop bc
        ret

; ---- Teclado ---------------------------------------------------------
; VARRE_TECLADO: A = caractere (0 = nenhuma tecla nova), Z se nenhuma.
VARRE_TECLADO:
        push bc
        push de
        push hl
        ld a, 7                 ; AY: porta A saida, B entrada
        out (AY_REG), a
        ld a, $7F
        out (AY_ESCREVE), a
        ld d, 0                 ; linha Y0..Y7
VARRE_LINHA:
        ld a, 14
        out (AY_REG), a
        ld a, 1
        ld b, d
        inc b
VARRE_MASC:
        dec b
        jr z, VARRE_MASC_FIM
        add a, a
        jr VARRE_MASC
VARRE_MASC_FIM:
        cpl                     ; linha ativa em baixo
        out (AY_ESCREVE), a
        ld a, 15
        out (AY_REG), a
        in a, (AY_LE)
        ld e, a
        and $3F
        cp $3F
        jr nz, VARRE_ACHOU
        inc d
        ld a, d
        cp 8
        jr c, VARRE_LINHA
        xor a
        ld (TECLA_ATUAL), a
        ld (TECLA_CONTA), a
        jr VARRE_FIM
VARRE_ACHOU:
        ld b, 0                 ; coluna 0..5
VARRE_COL:
        bit 0, a
        jr z, VARRE_TECLA
        srl a
        inc b
        jr VARRE_COL
VARRE_TECLA:
        ld a, d
        add a, a
        ld c, a
        add a, a
        add a, c                ; linha*6
        add a, b
        ld c, a
        bit 6, e                ; SHIFT ativo em baixo
        jr z, VARRE_SHIFT
        ld hl, TECLAS
        jr VARRE_LE
VARRE_SHIFT:
        ld hl, TECLAS_SHIFT
VARRE_LE:
        ld b, 0
        add hl, bc
        ld a, (hl)
        or a
        jr z, VARRE_NENHUMA     ; tecla RESET: ignora
        bit 7, e                ; CTRL ativo em baixo
        jr nz, VARRE_CODIGO
        cp '/'
        jr z, VARRE_BARRA
        cp '@'
        jr c, VARRE_CODIGO
        cp '_'+1
        jr nc, VARRE_CODIGO
        sub 64
        jr VARRE_CODIGO
VARRE_BARRA:
        ld a, $5C               ; CTRL+/ = barra invertida
VARRE_CODIGO:
        ld b, a
        ld a, (TECLA_ATUAL)
        cp b
        jr nz, VARRE_NOVA
        ld a, (TECLA_CONTA)
        inc a
        ld (TECLA_CONTA), a
        cp 60
        jr c, VARRE_NENHUMA
        ld a, 40
        ld (TECLA_CONTA), a
        ld a, b
        jr VARRE_FIM
VARRE_NOVA:
        ld a, b
        ld (TECLA_ATUAL), a
        xor a
        ld (TECLA_CONTA), a
        ld a, b
        jr VARRE_FIM
VARRE_NENHUMA:
        xor a
VARRE_FIM:
        pop hl
        pop de
        pop bc
        or a
        ret

CONST:
        call VARRE_TECLADO
        jr z, CONST_NAO
        ld (TECLA_BUFFER), a
        ld a, $FF
        ret
CONST_NAO:
        ld a, (TECLA_BUFFER)
        or a
        jr z, CONST_ZERO
        ld a, $FF
        ret
CONST_ZERO:
        xor a
        ret

CONIN:
        ld a, (TECLA_BUFFER)
        or a
        jr nz, CONIN_TEM
        call VARRE_TECLADO
        jr z, CONIN
        ret
CONIN_TEM:
        push bc
        ld b, a
        xor a
        ld (TECLA_BUFFER), a
        ld a, b
        pop bc
        ret

; Matriz Y0-Y7 x colunas 0-5 (fato de hardware do MC-1000)
TECLAS:
        db '@','H','P','X','0','8'
        db 'A','I','Q','Y','1','9'
        db 'B','J','R','Z','2',':'
        db 'C','K','S',13,'3',';'
        db 'D','L','T',' ','4',','
        db 'E','M','U',8,'5','-'
        db 'F','N','V','^','6','.'
        db 'G','O','W',0,'7','/'
TECLAS_SHIFT:
        db '@','H','P','X','0','('
        db 'A','I','Q','Y','1',')'
        db 'B','J','R','Z','2','*'
        db 'C','K','S',13,'3','+'
        db 'D','L','T',' ','4','<'
        db 'E','M','U',8,'5','='
        db 'F','N','V','^','6','>'
        db 'G','O','W',0,39,'?'

; ---- Centronics da PL48 ----------------------------------------------
LIST:                           ; C = byte
        push bc
        push de
        ld de, 0
LIST_ESPERA:
        in a, (CENT_DADOS)
        bit 7, a                ; BUSY
        jr z, LIST_LIVRE
        dec de
        ld a, d
        or e
        jr nz, LIST_ESPERA
LIST_LIVRE:
        pop de
        pop bc
        ld a, c
        out (CENT_DADOS), a
        ld a, 1                 ; /STROBE ativo
        out (CENT_CTRL), a
        xor a
        out (CENT_CTRL), a
        ret
LISTST:
        in a, (CENT_DADOS)
        bit 7, a
        jr nz, LISTST_OCUPADA
        ld a, $FF
        ret
LISTST_OCUPADA:
        xor a
        ret

; ---- RS-232 da PL48 (16550, 9600 8N1) --------------------------------
UART_INICIA:
        ld hl, UART_TABELA
        ld b, 6
UART_INI1:
        ld a, (hl)
        out (UART_INDICE), a
        inc hl
        ld a, (hl)
        out (UART_DADO), a
        inc hl
        djnz UART_INI1
        ret
UART_TABELA:    db 3,$83, 0,12, 1,0, 3,$03, 2,$C7, 4,$03
PUNCH:                          ; C = byte para a serial
        push bc
        push de
        ld de, 0
PUNCH_ESPERA:
        ld a, 5                 ; LSR
        out (UART_INDICE), a
        in a, (UART_DADO)
        bit 5, a                ; THRE
        jr nz, PUNCH_LIVRE
        dec de
        ld a, d
        or e
        jr nz, PUNCH_ESPERA
PUNCH_LIVRE:
        pop de
        pop bc
        xor a                   ; THR
        out (UART_INDICE), a
        ld a, c
        out (UART_DADO), a
        ret
READER:                         ; A = byte da serial (espera)
READER_ESPERA:
        ld a, 5
        out (UART_INDICE), a
        in a, (UART_DADO)
        bit 0, a                ; DR
        jr z, READER_ESPERA
        xor a                   ; RBR
        out (UART_INDICE), a
        in a, (UART_DADO)
        ret
AUXST:
        ld a, 5
        out (UART_INDICE), a
        in a, (UART_DADO)
        bit 0, a
        jr z, AUXST_NAO
        ld a, $FF
        ret
AUXST_NAO:
        xor a
        ret

; ---- Disco no estilo CP/M: nao se aplica ao FAT direto ---------------
HOME:
SETTRK:
SETSEC:
SETDMA:
        ret
READ:
WRITE:
        ld a, 1
        ret
SELDSK:
        ld a, c
        or a
        jr nz, SELDSK_NAO
        ld hl, DPH_FALSO
        ret
SELDSK_NAO:
        ld hl, 0
        ret
SECTRAN:
        ld h, b
        ld l, c
        ret
DPH_FALSO:
        dw 0,0,0,0,0,0,0,0

        include "fonte.inc"

CON_COL:        db 0
CON_LIN:        db 0
CON_ATRIB:      db 0
ESC_ESTADO:     db 0
CURSOR_VIS:     db 0
TECLA_ATUAL:    db 0
TECLA_CONTA:    db 0
TECLA_BUFFER:   db 0
TICKS:          dw 0
DC_BITS:        ds 3

        end
