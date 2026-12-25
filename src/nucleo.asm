; MSC-DOS - nucleo do sistema (MSCDOS.SYS, parte residente)
; Preparado por Marcelo Coelho Silva.
;
; Nucleo estilo MSX-DOS 1 / CP/M, sem mapper, com subdiretorios de
; primeira classe sobre o firmware FAT12/16/32 do CH376S. O chip tem
; um unico arquivo aberto por vez e abre caminho nivel a nivel a
; partir da raiz: o nucleo guarda o diretorio corrente (ate 64
; caracteres), resolve caminhos relativos por software e navega da
; raiz em cada operacao. Nomes 8.3 em maiusculas na interface.
;
; Chamadas de sistema em $0005, C = funcao, DE = parametro:
; funcoes 0-40 no estilo BDOS do CP/M/MSX-DOS 1 (console, FCB) e
; funcoes $40-$54 estendidas do MSC-DOS (caminhos, subdiretorios),
; declaradas em src/mapa.inc. Erro das estendidas volta em A.

        include "mapa.inc"

        org NUCLEO_BASE

        jp FRIO
        jp QUENTE
        jp BDOS

; ---- Partida ---------------------------------------------------------
FRIO:
        ld sp, PILHA_SISTEMA
        call PAGINA_ZERO
        ld a, '\'
        ld (CWD), a
        xor a
        ld (CWD+1), a
        ld (FLUXO), a
        ld (MONTADO), a
        call MONTA_PENDRIVE
        jr c, FRIO_SEM_PEN
        ld hl, MSG_BANNER
        call IMPRIME
FRIO_CMD:
        xor a                   ; A=0: partida fria p/ o COMMAND
        jr CARREGA_COMMAND
FRIO_SEM_PEN:
        ld hl, MSG_SEM_PEN
        call IMPRIME
        jr ESPERA_BASIC

QUENTE:
        ld sp, PILHA_SISTEMA
        call PAGINA_ZERO
        ld a, (MONTADO)
        or a
        call z, MONTA_PENDRIVE
        ld a, 1                 ; A=1: boot quente
        jr CARREGA_COMMAND

PAGINA_ZERO:
        ld a, $C3
        ld ($0000), a
        ld hl, BIOS_WBOOT
        ld ($0001), hl
        ld a, $C3
        ld ($0005), a
        ld hl, NUC_BDOS
        ld ($0006), hl
        ld hl, DMA_PADRAO
        ld (DMA_ATUAL), hl
        ld a, 1
        ld (PERMITE_CURINGA), a
        ret

CARREGA_COMMAND:
        push af
        ld de, NOME_COMMAND
        call ABRE_LE_INT
        jr nz, COMMAND_FALHA
        ld de, CMD_BASE
        ld bc, CMD_TAM_MAX
        call LE_INT
        push hl
        call FECHA_INT
        pop hl
        ld a, h
        or l
        jr z, COMMAND_FALHA
        ; assinatura "MSC-CMD" no deslocamento 3
        ld hl, CMD_BASE+3
        ld de, ASSINATURA_CMD
        ld b, 7
CARREGA_CONFERE:
        ld a, (de)
        cp (hl)
        jr nz, COMMAND_FALHA
        inc hl
        inc de
        djnz CARREGA_CONFERE
        pop af
        ld sp, PILHA_SISTEMA
        jp CMD_BASE
COMMAND_FALHA:
        pop af
        ld hl, MSG_SEM_COMMAND
        call IMPRIME
ESPERA_BASIC:
        ld hl, MSG_TECLA_BASIC
        call IMPRIME
        call BIOS_CONIN
        jr VAI_BASIC

VAI_BASIC:
        xor a
        out (PORTA_BANCO), a    ; topo volta a ser a flash da ROM B
        ld a, VIDEO_TEXTO
        out (PORTA_VIDEO), a
        jp $C000                ; reinicia como ao ligar (integracao ROM B)

MSG_BANNER:     db "MSC-DOS 1.0", 13, 10, 0
MSG_SEM_PEN:    db "SEM PENDRIVE/FAT.", 13, 10, 0
MSG_SEM_COMMAND: db "SEM COMMAND.COM NA RAIZ.", 13, 10, 0
MSG_TECLA_BASIC: db "TECLA", 13, 10, 0
MSG_TROCA_PEN:  db "PENDRIVE TROCADO.", 13, 10, 0
NOME_COMMAND:   db "\COMMAND.COM", 0
ASSINATURA_CMD: db "MSC-CMD"

; ---- Saida de texto do nucleo ---------------------------------------
IMPRIME:                        ; HL = texto terminado em 0
        push bc
IMPRIME1:
        ld a, (hl)
        or a
        jr z, IMPRIME_FIM
        ld c, a
        push hl
        call BIOS_CONOUT
        pop hl
        inc hl
        jr IMPRIME1
IMPRIME_FIM:
        pop bc
        ret
; ---- CH376S: primitivas ----------------------------------------------
; Convencao interna: carry = erro, A = codigo MSC-DOS.
CH_ESPERA_BUSY:
        push bc
        ld bc, 0
CH_EB1: in a, (CH376_CMD)
        and $10
        jr z, CH_EB_FIM
        dec bc
        ld a, b
        or c
        jr nz, CH_EB1
CH_EB_FIM:
        pop bc
        ret
CH_ESPERA_INT:                  ; A = status da operacao; carry=timeout
        push bc
        push de
        ld d, 200               ; tentativas externas
CH_EI1: ld bc, 0
CH_EI2: in a, (CH376_CMD)
        bit 7, a
        jr z, CH_EI_OK
        dec bc
        ld a, b
        or c
        jr nz, CH_EI2
        dec d
        jr nz, CH_EI1
        pop de
        pop bc
        ld a, ERR_DISCO
        scf
        ret
CH_EI_OK:
        ld a, CH_GET_STATUS
        out (CH376_CMD), a
        call CH_ESPERA_BUSY
        in a, (CH376_DADOS)
        pop de
        pop bc
        or a                    ; limpa carry
        ret
CH_ENVIA_NOME:                  ; HL = nome ASCIIZ (<=14 com o zero)
        ld a, CH_SET_FILE_NAME
        out (CH376_CMD), a
CH_EN1: ld a, (hl)
        out (CH376_DADOS), a
        inc hl
        or a
        jr nz, CH_EN1
        ret
CH_LE_BLOCO:                    ; DE = destino; B = bytes lidos
        ld a, CH_RD_DATA
        out (CH376_CMD), a
        call CH_ESPERA_BUSY
        in a, (CH376_DADOS)
        ld b, a
        or a
        ret z
        push bc
CH_LB1: in a, (CH376_DADOS)
        ld (de), a
        inc de
        djnz CH_LB1
        pop bc
        ret
CH_DESCARTA_BLOCO:
        ld a, CH_RD_DATA
        out (CH376_CMD), a
        call CH_ESPERA_BUSY
        in a, (CH376_DADOS)
        or a
        ret z
        ld b, a
CH_DB1: in a, (CH376_DADOS)
        djnz CH_DB1
        ret
CH_STATUS_ERRO:                 ; A=status do chip -> A=erro MSC, carry
        cp CH_ST_MISS
        jr z, CH_SE_MISS
        cp CH_ST_EXIST
        jr z, CH_SE_EXISTE
        cp $82                  ; ERR_DISK_DISCON
        jr z, CH_SE_DESCON
        cp $B1                  ; disco cheio
        jr z, CH_SE_CHEIO
        cp $B2                  ; diretorio cheio
        jr z, CH_SE_CHEIO
        ld a, ERR_DISCO
        scf
        ret
CH_SE_MISS:
        ld a, ERR_NAO_ACHOU
        scf
        ret
CH_SE_EXISTE:
        ld a, ERR_JA_EXISTE
        scf
        ret
CH_SE_CHEIO:
        ld a, ERR_CHEIO
        scf
        ret
CH_SE_DESCON:
        ; troca de pendrive: remonta, volta a raiz e avisa
        xor a
        ld (MONTADO), a
        ld a, '\'
        ld (CWD), a
        xor a
        ld (CWD+1), a
        ld (FLUXO), a
        push hl
        ld hl, MSG_TROCA_PEN
        call IMPRIME
        pop hl
        call MONTA_PENDRIVE
        ld a, ERR_SEM_PEN
        scf
        ret

ESPERA_CURTA:                   ; ~alguns ms a 3,58 MHz
        push bc
        ld bc, 0
ESPERA_C1:
        dec bc
        ld a, b
        or c
        jr nz, ESPERA_C1
        pop bc
        ret

MONTA_PENDRIVE:                 ; carry = falha
        ld a, CH_CHECK_EXIST
        out (CH376_CMD), a
        ld a, $57
        out (CH376_DADOS), a
        call CH_ESPERA_BUSY
        in a, (CH376_DADOS)
        cp $A8
        jr nz, MONTA_FALHA
        ld a, CH_SET_USB_MODE
        out (CH376_CMD), a
        ld a, 6                 ; host USB com SOF automatico
        out (CH376_DADOS), a
        call CH_ESPERA_BUSY
        in a, (CH376_DADOS)
        cp $51
        jr nz, MONTA_FALHA
        ld b, 20                ; pendrive acordando: repete
MONTA_CONECTA:
        push bc
        ld a, CH_DISK_CONNECT
        out (CH376_CMD), a
        call CH_ESPERA_INT
        pop bc
        jr c, MONTA_FALHA
        cp CH_ST_OK
        jr z, MONTA_VOLUME
        call ESPERA_CURTA
        djnz MONTA_CONECTA
        jr MONTA_FALHA
MONTA_VOLUME:
        ld b, 5
MONTA_M1:
        push bc
        ld a, CH_DISK_MOUNT
        out (CH376_CMD), a
        call CH_ESPERA_INT
        pop bc
        jr c, MONTA_FALHA
        cp CH_ST_OK
        jr z, MONTA_OK
        call ESPERA_CURTA
        djnz MONTA_M1
        jr MONTA_FALHA
MONTA_OK:
        call CH_DESCARTA_BLOCO  ; 36 bytes de identificacao
        ld a, 1
        ld (MONTADO), a
        ld de, DISCO_INFO
        call CONSULTA_DISCO     ; preenche FAT_TIPO (sem falhar o boot)
        or a
        ret
MONTA_FALHA:
        xor a
        ld (MONTADO), a
        ld a, ERR_SEM_PEN
        scf
        ret

CONSULTA_DISCO:                 ; DE = buffer de 9 bytes
        push de
        ld a, CH_DISK_QUERY
        out (CH376_CMD), a
        call CH_ESPERA_INT
        jr c, CONSULTA_FIM
        cp CH_ST_OK
        jr nz, CONSULTA_FIM
        pop de
        push de
        call CH_LE_BLOCO
        pop de
        push de
        ld hl, 8
        add hl, de
        ld a, (hl)              ; tipo FAT 1/2/3 (pode vir 0)
        ld (FAT_TIPO), a
CONSULTA_FIM:
        pop de
        ret

; ---- Caminhos ---------------------------------------------------------
; CANONIZA: DE = caminho de entrada; saida CANON absoluto canonico.
; Carry + A=ERR_CAMINHO se invalido ou passar de 64 caracteres.
CANONIZA:
        push bc
        push hl
        ld hl, CANON
        ld a, (de)
        ; drive opcional "A:"
        cp 'a'
        jr c, CAN_DRIVE
        cp 'z'+1
        jr nc, CAN_DRIVE
        sub 32
CAN_DRIVE:
        ld b, a
        inc de
        ld a, (de)
        cp ':'
        jr nz, CAN_SEM_DRIVE
        inc de                  ; consome ':'
        ld a, b
        cp 'A'
        jp nz, CAN_ERRO
        jr CAN_INICIO
CAN_SEM_DRIVE:
        dec de
CAN_INICIO:
        ld a, (de)
        cp '\'
        jr z, CAN_ABSOLUTO
        cp '/'
        jr z, CAN_ABSOLUTO
        ; relativo: comeca do diretorio corrente
        push de
        ld de, CWD
        call COPIA_TEXTO        ; HL avanca ate o zero
        pop de
        jr CAN_COMPONENTES
CAN_ABSOLUTO:
        ld (hl), '\'
        inc hl
        ld (hl), 0
CAN_COMPONENTES:
        ; pula separadores
        ld a, (de)
        cp '\'
        jr z, CAN_PULA
        cp '/'
        jr nz, CAN_COMP
CAN_PULA:
        inc de
        jr CAN_COMPONENTES
CAN_COMP:
        ld a, (de)
        or a
        jr z, CAN_FIM
        ; le componente para COMP, validando
        push hl
        ld hl, COMP
        ld b, 0                 ; comprimento
CAN_LE:
        ld a, (de)
        or a
        jr z, CAN_LE_FIM
        cp '\'
        jr z, CAN_LE_FIM
        cp '/'
        jr z, CAN_LE_FIM
        cp 'a'
        jr c, CAN_LE_MAI
        cp 'z'+1
        jr nc, CAN_LE_MAI
        sub 32
CAN_LE_MAI:
        ld (hl), a
        inc hl
        inc de
        inc b
        ld a, b
        cp 13                   ; maximo 8+1+3
        jr nc, CAN_ERRO_POP
        jr CAN_LE
CAN_LE_FIM:
        ld (hl), 0
        pop hl
        ; "." nao muda nada
        ld a, (COMP)
        cp '.'
        jr nz, CAN_NAO_PONTO
        ld a, (COMP+1)
        or a
        jr z, CAN_COMPONENTES
        cp '.'
        jr nz, CAN_NAO_PONTO
        ld a, (COMP+2)
        or a
        jr nz, CAN_NAO_PONTO
        ; ".." sobe um nivel (na raiz, fica na raiz)
        call SOBE_NIVEL
        jr CAN_COMPONENTES
CAN_NAO_PONTO:
        call VALIDA_COMPONENTE
        jr c, CAN_ERRO
        ; anexa \COMP se CANON nao for so "\"
        push de
        ld a, (CANON+1)
        or a
        jr z, CAN_ANEXA
        ld (hl), '\'
        inc hl
CAN_ANEXA:
        ld de, COMP
        call COPIA_TEXTO
        pop de
        ; limite de 64 caracteres: HL aponta o zero final
        push de
        push hl
        ld de, CANON
        or a
        sbc hl, de
        ld a, l
        pop hl
        pop de
        cp 65
        jr nc, CAN_ERRO
        jr CAN_COMPONENTES
CAN_FIM:
        pop hl
        pop bc
        or a
        ret
CAN_ERRO_POP:
        pop hl
CAN_ERRO:
        pop hl
        pop bc
        ld a, ERR_CAMINHO
        scf
        ret

COPIA_TEXTO:                    ; DE -> HL ate o zero (HL no zero)
        ld a, (de)
        ld (hl), a
        or a
        ret z
        inc hl
        inc de
        jr COPIA_TEXTO

SOBE_NIVEL:                     ; HL = fim de CANON; corta ultimo comp.
        push de
        ld de, CANON+1
        ; procura a ultima barra
        ld b, 0                 ; posicao da ultima barra (desloc.)
        push hl
        ld hl, CANON
        ld c, 0
SOBE1:  ld a, (hl)
        or a
        jr z, SOBE2
        cp '\'
        jr nz, SOBE3
        ld b, c
SOBE3:  inc hl
        inc c
        jr SOBE1
SOBE2:  pop hl
        ld a, b
        or a
        jr z, SOBE_RAIZ
        ld hl, CANON
        ld e, b
        ld d, 0
        add hl, de
        ld (hl), 0
        pop de
        ret
SOBE_RAIZ:
        ld hl, CANON+1
        ld (hl), 0
        pop de
        ret

VALIDA_COMPONENTE:              ; COMP 8.3; carry se invalido
        push bc
        push hl
        ld hl, COMP
        ld b, 0                 ; caracteres do nome
VALIDA_NOME:
        ld a, (hl)
        or a
        jr z, VALIDA_FIM_NOME
        cp '.'
        jr z, VALIDA_EXT
        call VALIDA_CARACTERE
        jr c, VALIDA_ERRO
        inc hl
        inc b
        ld a, b
        cp 9
        jr nc, VALIDA_ERRO
        jr VALIDA_NOME
VALIDA_FIM_NOME:
        ld a, b
        or a
        jr z, VALIDA_ERRO
        jr VALIDA_OK
VALIDA_EXT:
        ld a, b
        or a
        jr z, VALIDA_ERRO
        inc hl
        ld b, 0
VALIDA_EXT1:
        ld a, (hl)
        or a
        jr z, VALIDA_FIM_EXT
        call VALIDA_CARACTERE
        jr c, VALIDA_ERRO
        inc hl
        inc b
        ld a, b
        cp 4
        jr nc, VALIDA_ERRO
        jr VALIDA_EXT1
VALIDA_FIM_EXT:
        ld a, b
        or a
        jr z, VALIDA_ERRO
VALIDA_OK:
        pop hl
        pop bc
        or a
        ret
VALIDA_ERRO:
        pop hl
        pop bc
        scf
        ret
VALIDA_CARACTERE:               ; A = caractere (maiusculo)
        cp ' '
        jr c, VC_ERRO
        cp $7F
        jr nc, VC_ERRO
        cp '*'
        jr z, VC_CURINGA
        cp '?'
        jr z, VC_CURINGA
        push bc
        push hl
        ld hl, VC_PROIBIDOS
        ld b, 12
VC_LOOP:
        cp (hl)
        jr z, VC_ERRO_POP
        inc hl
        djnz VC_LOOP
        pop hl
        pop bc
        or a
        ret
VC_ERRO_POP:
        pop hl
        pop bc
VC_ERRO:
        scf
        ret
VC_CURINGA:
        ld a, (PERMITE_CURINGA)
        or a
        jr z, VC_ERRO
        or a
        ret
VC_PROIBIDOS:   db 34,'+',',','/',':',';','<','=','>','[',']','|'

; Separa CANON em diretorio pai (navegavel) e ultimo componente.
; Saida: ULTIMO_COMP = componente final (vazio se raiz),
; PAI_RAIZ = 1 se o pai e a raiz. Carry se CANON for a raiz e
; a operacao exigir componente (quem chama decide).
SEPARA_ULTIMO:
        push bc
        push hl
        push de
        ld hl, CANON
        ld bc, 0                ; posicao da ultima barra
        ld de, 0
SEPARA1:
        ld a, (hl)
        or a
        jr z, SEPARA2
        cp '\'
        jr nz, SEPARA3
        ld b, d
        ld c, e
SEPARA3:
        inc hl
        inc de
        jr SEPARA1
SEPARA2:
        ; copia componente final
        ld hl, CANON
        add hl, bc
        inc hl                  ; depois da barra
        ld de, ULTIMO_COMP
        ex de, hl
        call COPIA_TEXTO
        ; pai e raiz?
        ld a, b
        or c
        jr nz, SEPARA_PAI
        ld a, 1
        ld (PAI_RAIZ), a
        jr SEPARA_FIM
SEPARA_PAI:
        xor a
        ld (PAI_RAIZ), a
SEPARA_FIM:
        pop de
        pop hl
        pop bc
        ret

; NAVEGA_PAI: abre, nivel a nivel, os diretorios pai de CANON.
; Ao sair, o chip esta no diretorio pai (ou na raiz, sem abrir nada
; alem do necessario) e ULTIMO_COMP guarda o componente final.
NAVEGA_PAI:
        call SEPARA_ULTIMO
        ld a, (PAI_RAIZ)
        or a
        ret nz                  ; pai e a raiz: nada a abrir
        ; navega componentes de CANON exceto o ultimo
        ld hl, CANON+1
        ld a, 1
        ld (NAV_PRIMEIRO), a
NAVEGA_LOOP:
        ; copia componente ate barra ou fim para COMP
        push hl
        ld de, COMP
NAVEGA_COPIA:
        ld a, (hl)
        or a
        jr z, NAVEGA_ULTIMO
        cp '\'
        jr z, NAVEGA_ABRE
        ld (de), a
        inc hl
        inc de
        jr NAVEGA_COPIA
NAVEGA_ULTIMO:
        pop hl
        or a                    ; era o ultimo: pai ja aberto
        ret
NAVEGA_ABRE:
        xor a
        ld (de), a
        inc hl                  ; pula a barra
        push hl
        call ABRE_COMPONENTE_DIR
        pop hl
        pop de                  ; descarta endereco salvo
        ret c
        jr NAVEGA_LOOP

; ABRE_COMPONENTE_DIR: abre COMP como diretorio (primeiro com '/').
ABRE_COMPONENTE_DIR:
        call MONTA_NOME_CHIP
        ld hl, NOME_CHIP
        call CH_ENVIA_NOME
        ld a, CH_FILE_OPEN
        out (CH376_CMD), a
        call CH_ESPERA_INT
        ret c
        cp CH_ST_DIR
        jr z, ABRE_DIR_OK
        cp CH_ST_OK
        jr z, ABRE_DIR_NAOE
        jp CH_STATUS_ERRO
ABRE_DIR_NAOE:
        ld a, ERR_DIR
        scf
        ret
ABRE_DIR_OK:
        xor a
        ld (NAV_PRIMEIRO), a
        or a
        ret

MONTA_NOME_CHIP:                ; COMP -> NOME_CHIP (com '/' se 1o)
        push de
        push hl
        ld hl, NOME_CHIP
        ld a, (NAV_PRIMEIRO)
        or a
        jr z, MONTA_SEM_BARRA
        ld (hl), '/'
        inc hl
MONTA_SEM_BARRA:
        ld de, COMP
        call COPIA_TEXTO
        pop hl
        pop de
        ret

; Prepara nome do componente final no chip (apos NAVEGA_PAI).
NOME_FINAL_CHIP:                ; ULTIMO_COMP -> NOME_CHIP
        push de
        push hl
        ld hl, COMP
        ld de, ULTIMO_COMP
        call COPIA_TEXTO
        ld a, (PAI_RAIZ)
        ld (NAV_PRIMEIRO), a
        call MONTA_NOME_CHIP
        pop hl
        pop de
        ret

; ---- Operacoes de arquivo (internas, caminho em DE) -------------------
; Convencao: A = erro (0 = ok), Z se ok.
; ABRE_ULTIMO: navega ao pai de CANON e abre o componente final.
; A = status do chip; carry = erro ja traduzido em A.
ABRE_ULTIMO:
        call NAVEGA_PAI
        ret c
        call NOME_FINAL_CHIP
        ld hl, NOME_CHIP
        call CH_ENVIA_NOME
        ld a, CH_FILE_OPEN
        out (CH376_CMD), a
        jp CH_ESPERA_INT

ABRE_LE_INT:
        xor a
        ld (PERMITE_CURINGA), a
        call CANONIZA
        ld a, 1
        ld (PERMITE_CURINGA), a
        jr c, ABRE_LE_ERRO
        call ABRE_ULTIMO
        jr c, ABRE_LE_ERRO
        cp CH_ST_OK
        jr z, ABRE_LE_OK
        cp CH_ST_DIR
        jr z, ABRE_LE_DIR
        call CH_STATUS_ERRO
        jr ABRE_LE_ERRO
ABRE_LE_DIR:
        ld a, ERR_DIR
        jr ABRE_LE_ERRO
ABRE_LE_OK:
        ld a, 1
        ld (FLUXO), a
        xor a
        ret
ABRE_LE_ERRO:
        or a
        ret nz
        ld a, ERR_DISCO
        ret

LE_INT:                         ; DE=buffer BC=maximo; HL=lidos, A=erro
        push de
        push bc
        ld hl, 0
        ld (LE_TOTAL), hl
        ld a, b
        or c
        jr z, LE_FIM
        ld a, CH_BYTE_READ
        out (CH376_CMD), a
        ld a, c
        out (CH376_DADOS), a
        ld a, b
        out (CH376_DADOS), a
LE_LOOP:
        call CH_ESPERA_INT
        jr c, LE_ERRO
        cp CH_ST_READ
        jr z, LE_BLOCO
        cp CH_ST_OK
        jr z, LE_FIM
        call CH_STATUS_ERRO
        jr LE_ERRO
LE_BLOCO:
        pop bc
        pop de
        push de
        push bc
        call CH_LE_BLOCO        ; B = bytes, DE avanca
        ld a, b
        ld hl, (LE_TOTAL)
        ld c, a
        ld b, 0
        add hl, bc
        ld (LE_TOTAL), hl
        ; atualiza buffer salvo na pilha
        pop bc
        pop hl                  ; HL = buffer antigo
        push de                 ; novo buffer
        push bc
        ld a, CH_BYTE_RD_GO
        out (CH376_CMD), a
        jr LE_LOOP
LE_FIM:
        pop bc
        pop de
        ld hl, (LE_TOTAL)
        xor a
        ret
LE_ERRO:
        pop bc
        pop de
        ld hl, (LE_TOTAL)
        or a
        ret nz
        ld a, ERR_DISCO
        ret

ABRE_ESCREVE_INT:               ; DE=caminho; cria/trunca
        xor a
        ld (PERMITE_CURINGA), a
        call CANONIZA
        ld a, 1
        ld (PERMITE_CURINGA), a
        jr c, ABRE_LE_ERRO
        call NAVEGA_PAI
        jr c, ABRE_LE_ERRO
        call NOME_FINAL_CHIP
        ld hl, NOME_CHIP
        call CH_ENVIA_NOME
        ld a, CH_FILE_CREATE
        out (CH376_CMD), a
        call CH_ESPERA_INT
        jr c, ABRE_LE_ERRO
        cp CH_ST_OK
        jr z, ABRE_ESC_OK
        call CH_STATUS_ERRO
        jp ABRE_LE_ERRO
ABRE_ESC_OK:
        ld a, 2
        ld (FLUXO), a
        xor a
        ret

ESCREVE_INT:                    ; DE=buffer BC=bytes; A=erro
        ld a, b
        or c
        ret z
        push de
        push bc
        ld a, CH_BYTE_WRITE
        out (CH376_CMD), a
        ld a, c
        out (CH376_DADOS), a
        ld a, b
        out (CH376_DADOS), a
ESC_LOOP:
        call CH_ESPERA_INT
        jr c, ESC_ERRO
        cp CH_ST_WRITE
        jr z, ESC_BLOCO
        cp CH_ST_OK
        jr z, ESC_FIM
        call CH_STATUS_ERRO
        jr ESC_ERRO
ESC_BLOCO:
        ld a, CH_WR_REQ_DATA
        out (CH376_CMD), a
        call CH_ESPERA_BUSY
        in a, (CH376_DADOS)     ; quantos o chip quer agora
        or a
        jr z, ESC_GO
        ld b, a
        pop de                  ; BC salvo (descarta)
        pop hl                  ; buffer atual
        push hl
        push de
ESC_COPIA:
        ld a, (hl)
        out (CH376_DADOS), a
        inc hl
        djnz ESC_COPIA
        pop de
        pop bc                  ; descarta buffer antigo
        push hl                 ; novo buffer
        push de
ESC_GO:
        ld a, CH_BYTE_WR_GO
        out (CH376_CMD), a
        jr ESC_LOOP
ESC_FIM:
        pop bc
        pop de
        xor a
        ret
ESC_ERRO:
        pop bc
        pop de
        or a
        ret nz
        ld a, ERR_DISCO
        ret

APLICA_DATA:                    ; grava data/hora da sessao no aberto
        ld a, CH_DIR_INFO_READ
        out (CH376_CMD), a
        ld a, $FF
        out (CH376_DADOS), a
        call CH_ESPERA_INT
        ret c
        cp CH_ST_OK
        ret nz
        ld de, DIRENT
        call CH_LE_BLOCO
        ld a, CH_WR_OFS_DATA
        out (CH376_CMD), a
        ld a, $16               ; DIR_WrtTime
        out (CH376_DADOS), a
        ld a, 4
        out (CH376_DADOS), a
        ld hl, DATA_SESSAO
        ld b, 4
APLICA_DATA1:
        ld a, (hl)
        out (CH376_DADOS), a
        inc hl
        djnz APLICA_DATA1
        ld a, CH_DIR_INFO_SAVE
        out (CH376_CMD), a
        call CH_ESPERA_INT
        ret

FECHA_INT:
        ld a, (FLUXO)
        or a
        ret z
        cp 2
        jr nz, FECHA_LE
        call APLICA_DATA
        ld a, CH_FILE_CLOSE
        out (CH376_CMD), a
        ld a, 1                 ; atualiza tamanho
        out (CH376_DADOS), a
        jr FECHA_ESPERA
FECHA_LE:
        ld a, CH_FILE_CLOSE
        out (CH376_CMD), a
        xor a
        out (CH376_DADOS), a
FECHA_ESPERA:
        call CH_ESPERA_INT
        xor a
        ld (FLUXO), a
        ret

; LOCALIZA: DE = ponteiro p/ offset de 32 bits (LE)
LOCALIZA:
        ld a, CH_BYTE_LOCATE
        out (CH376_CMD), a
        ld b, 4
LOCALIZA1:
        ld a, (de)
        out (CH376_DADOS), a
        inc de
        djnz LOCALIZA1
        call CH_ESPERA_INT
        ret c
        cp CH_ST_OK
        jr z, LOCALIZA_OK
        jp CH_STATUS_ERRO
LOCALIZA_OK:
        call CH_DESCARTA_BLOCO  ; LBA atual
        or a
        ret

TAMANHO_ABERTO:                 ; HL = tamanho baixo, DE = alto
        ld a, CH_GET_FILE_SIZE
        out (CH376_CMD), a
        ld a, $68
        out (CH376_DADOS), a
        call CH_ESPERA_BUSY
        in a, (CH376_DADOS)
        ld l, a
        in a, (CH376_DADOS)
        ld h, a
        in a, (CH376_DADOS)
        ld e, a
        in a, (CH376_DADOS)
        ld d, a
        ret

; ---- Enumeracao com curingas -----------------------------------------
; PADRAO_FCB: ULTIMO_COMP (com * ?) -> PADRAO11 (11 bytes, ? = qualquer)
PADRAO_FCB:
        push bc
        push de
        push hl
        ld hl, PADRAO11
        ld b, 11
        ld a, ' '
PADRAO_LIMPA:
        ld (hl), a
        inc hl
        djnz PADRAO_LIMPA
        ld de, ULTIMO_COMP
        ld hl, PADRAO11
        ld b, 8
        call PADRAO_PARTE
        ld a, (de)
        cp '.'
        jr nz, PADRAO_FIM
        inc de
        ld hl, PADRAO11+8
        ld b, 3
        call PADRAO_PARTE
PADRAO_FIM:
        pop hl
        pop de
        pop bc
        ret
PADRAO_PARTE:                   ; DE=texto HL=destino B=largura
        ld a, (de)
        or a
        ret z
        cp '.'
        ret z
        cp '*'
        jr z, PADRAO_ESTRELA
        ld (hl), a
        inc hl
        inc de
        dec b
        jr nz, PADRAO_PARTE
        ; pula o resto da parte
PADRAO_PULA:
        ld a, (de)
        or a
        ret z
        cp '.'
        ret z
        inc de
        jr PADRAO_PULA
PADRAO_ESTRELA:
        ld a, '?'
PADRAO_EST1:
        ld (hl), a
        inc hl
        dec b
        jr nz, PADRAO_EST1
        inc de
        jr PADRAO_PULA

CASA_PADRAO:                    ; DIRENT nome x PADRAO11; Z = casa
        push bc
        push de
        push hl
        ld hl, DIRENT
        ld de, PADRAO11
        ld b, 11
CASA1:  ld a, (de)
        cp '?'
        jr z, CASA2
        cp (hl)
        jr nz, CASA_NAO
CASA2:  inc hl
        inc de
        djnz CASA1
        pop hl
        pop de
        pop bc
        xor a
        ret
CASA_NAO:
        pop hl
        pop de
        pop bc
        ld a, 1
        or a
        ret

; ENUM_INICIA: DE = padrao (caminho com curingas no ultimo comp.),
; HL = buffer de 32 bytes p/ a entrada. A=0 achou, ERR_FIM acabou.
ENUM_INICIA:
        ld (ENUM_BUF), hl
        call CANONIZA
        jr c, ENUM_ERRO
        call PADRAO_FCB_SEPARA
        call NAVEGA_PAI
        jr c, ENUM_ERRO
        ; nome p/ o chip: padrao simples (prefixo ate o '*')
        call MONTA_PADRAO_CHIP
        ld hl, NOME_CHIP
        call CH_ENVIA_NOME
        ld a, CH_FILE_OPEN
        out (CH376_CMD), a
        jr ENUM_ESPERA
ENUM_PROXIMO:
        ld a, CH_FILE_ENUM_GO
        out (CH376_CMD), a
ENUM_ESPERA:
        call CH_ESPERA_INT
        jr c, ENUM_ERRO
        cp CH_ST_READ
        jr z, ENUM_ITEM
        cp CH_ST_MISS
        jr z, ENUM_FIM
        call CH_STATUS_ERRO
        jr ENUM_ERRO
ENUM_ITEM:
        ld de, DIRENT
        call CH_LE_BLOCO
        ld a, (DIRENT+11)       ; atributo
        cp $0F                  ; entrada de nome longo: pula
        jr z, ENUM_PROXIMO
        and $08                 ; rotulo de volume: pula
        jr nz, ENUM_PROXIMO
        ld a, (DIRENT)
        cp '.'
        jr z, ENUM_PROXIMO      ; "." e ".." nao listam
        or a
        jr z, ENUM_PROXIMO
        cp $E5
        jr z, ENUM_PROXIMO
        call CASA_PADRAO
        jr nz, ENUM_PROXIMO
        ld hl, DIRENT
        ld de, (ENUM_BUF)
        ld bc, 32
        ldir
        xor a
        ret
ENUM_FIM:
        ld a, ERR_FIM
        ret
ENUM_ERRO:
        or a
        ret nz
        ld a, ERR_DISCO
        ret

PADRAO_FCB_SEPARA:
        call SEPARA_ULTIMO
        jp PADRAO_FCB

MONTA_PADRAO_CHIP:
        push de
        push hl
        ld hl, NOME_CHIP
        ld a, (PAI_RAIZ)
        or a
        jr z, MPC_SEM
        ld (hl), '/'
        inc hl
MPC_SEM:
        ld de, ULTIMO_COMP
MPC1:   ld a, (de)
        or a
        jr z, MPC_ESTRELA
        cp '*'
        jr z, MPC_ESTRELA
        cp '?'
        jr z, MPC_ESTRELA
        cp '.'
        jr z, MPC_ESTRELA
        ld (hl), a
        inc hl
        inc de
        jr MPC1
MPC_ESTRELA:
        ld (hl), '*'
        inc hl
        ld (hl), 0
        pop hl
        pop de
        ret

; ---- Diretorios --------------------------------------------------------
CHDIR_INT:                      ; DE = caminho
        xor a
        ld (PERMITE_CURINGA), a
        call CANONIZA
        ld a, 1
        ld (PERMITE_CURINGA), a
        jp c, ABRE_LE_ERRO
        ld a, (CANON+1)
        or a
        jr z, CHDIR_RAIZ
        call ABRE_ULTIMO
        jp c, ABRE_LE_ERRO
        cp CH_ST_DIR
        jr z, CHDIR_OK
        cp CH_ST_OK
        jr z, CHDIR_NAOE
        call CH_STATUS_ERRO
        jp ABRE_LE_ERRO
CHDIR_NAOE:
        ld a, ERR_DIR
        ret
CHDIR_RAIZ:
CHDIR_OK:
        ld hl, CWD
        ld de, CANON
        call COPIA_TEXTO
        xor a
        ret

MKDIR_INT:                      ; DE = caminho
        xor a
        ld (PERMITE_CURINGA), a
        call CANONIZA
        ld a, 1
        ld (PERMITE_CURINGA), a
        jp c, ABRE_LE_ERRO
        ld a, (CANON+1)
        or a
        jr z, MKDIR_EXISTE      ; raiz ja existe
        call NAVEGA_PAI
        jp c, ABRE_LE_ERRO
        call NOME_FINAL_CHIP
        ld hl, NOME_CHIP
        call CH_ENVIA_NOME
        ld a, CH_FILE_OPEN       ; ja existe?
        out (CH376_CMD), a
        call CH_ESPERA_INT
        jp c, ABRE_LE_ERRO
        cp CH_ST_MISS
        jr nz, MKDIR_EXISTE
        ld hl, NOME_CHIP
        call CH_ENVIA_NOME
        ld a, CH_DIR_CREATE
        out (CH376_CMD), a
        call CH_ESPERA_INT
        jp c, ABRE_LE_ERRO
        cp CH_ST_OK
        jr z, MKDIR_OK
        cp CH_ST_DIR
        jr z, MKDIR_OK
        call CH_STATUS_ERRO
        jp ABRE_LE_ERRO
MKDIR_OK:
        call APLICA_DATA
        ld a, CH_FILE_CLOSE
        out (CH376_CMD), a
        xor a
        out (CH376_DADOS), a
        call CH_ESPERA_INT
        xor a
        ret
MKDIR_EXISTE:
        ld a, ERR_JA_EXISTE
        ret

RMDIR_INT:                      ; DE = caminho (vazio, nao corrente)
        xor a
        ld (PERMITE_CURINGA), a
        call CANONIZA
        ld a, 1
        ld (PERMITE_CURINGA), a
        jp c, ABRE_LE_ERRO
        ld a, (CANON+1)
        or a
        jr z, RMDIR_DIR         ; raiz nao apaga
        ; nao apaga o corrente nem ancestral dele
        call CANON_PREFIXO_CWD
        jr z, RMDIR_DIR
        ; confere vazio enumerando dentro dele
        push de
        ld hl, CANON
        ld de, TMP_CAMINHO
        ex de, hl
        call COPIA_TEXTO
        ld hl, TMP_CAMINHO
RMDIR_BARRA:
        ld a, (hl)
        or a
        jr z, RMDIR_ESTRELA
        inc hl
        jr RMDIR_BARRA
RMDIR_ESTRELA:
        ld (hl), '\'
        inc hl
        ld (hl), '*'
        inc hl
        ld (hl), '.'
        inc hl
        ld (hl), '*'
        inc hl
        ld (hl), 0
        ld de, TMP_CAMINHO
        ld hl, DIRENT
        call ENUM_INICIA
        pop de
        or a
        jr z, RMDIR_DIR         ; achou algo: nao vazio
        cp ERR_FIM
        jr nz, RMDIR_RET
        ; recanoniza (ENUM mexeu em CANON) a partir de TMP sem '\*.*'
        ld hl, TMP_CAMINHO
RMDIR_CORTA:
        ld a, (hl)
        or a
        jr z, RMDIR_APAGA
        inc hl
        jr RMDIR_CORTA
RMDIR_APAGA:
        dec hl
        dec hl
        dec hl
        dec hl
        ld (hl), 0
        ld de, TMP_CAMINHO
        call CANONIZA
        jp c, ABRE_LE_ERRO
        call ABRE_ULTIMO
        jp c, ABRE_LE_ERRO
        cp CH_ST_DIR
        jr nz, RMDIR_NAOE
        ld a, CH_FILE_ERASE     ; apaga o diretorio aberto
        out (CH376_CMD), a
        call CH_ESPERA_INT
        jp c, ABRE_LE_ERRO
        cp CH_ST_OK
        jr z, RMDIR_OK
        call CH_STATUS_ERRO
        jp ABRE_LE_ERRO
RMDIR_OK:
        xor a
        ret
RMDIR_NAOE:
        cp CH_ST_MISS
        jr z, RMDIR_MISS
        ld a, ERR_DIR
        ret
RMDIR_MISS:
        ld a, ERR_NAO_ACHOU
        ret
RMDIR_DIR:
        ld a, ERR_DIR
        ret
RMDIR_RET:
        ret

CANON_PREFIXO_CWD:              ; Z se CANON == CWD ou ancestral
        push bc
        push de
        push hl
        ld hl, CANON
        ld de, CWD
CANON_P1:
        ld a, (hl)
        or a
        jr z, CANON_P_FIM
        ld b, a
        ld a, (de)
        cp b
        jr nz, CANON_P_NAO
        inc hl
        inc de
        jr CANON_P1
CANON_P_FIM:
        ld a, (de)
        or a
        jr z, CANON_P_SIM
        cp '\'
        jr z, CANON_P_SIM
CANON_P_NAO:
        pop hl
        pop de
        pop bc
        ld a, 1
        or a
        ret
CANON_P_SIM:
        pop hl
        pop de
        pop bc
        xor a
        ret

APAGA_INT:                      ; DE = caminho (arquivo, sem curingas)
        xor a
        ld (PERMITE_CURINGA), a
        call CANONIZA
        ld a, 1
        ld (PERMITE_CURINGA), a
        jp c, ABRE_LE_ERRO
        call NAVEGA_PAI
        jp c, ABRE_LE_ERRO
        call NOME_FINAL_CHIP
        ld hl, NOME_CHIP
        call CH_ENVIA_NOME
        ld a, CH_FILE_ERASE
        out (CH376_CMD), a
        call CH_ESPERA_INT
        jp c, ABRE_LE_ERRO
        cp CH_ST_OK
        jr z, APAGA_OK
        call CH_STATUS_ERRO
        jp ABRE_LE_ERRO
APAGA_OK:
        xor a
        ret

STAT_INT:                       ; DE=caminho; B=atributo HL/DE=tamanho
        xor a
        ld (PERMITE_CURINGA), a
        call CANONIZA
        ld a, 1
        ld (PERMITE_CURINGA), a
        jr c, STAT_ERRO
        ld a, (CANON+1)
        or a
        jr z, STAT_RAIZ
        call ABRE_ULTIMO
        jr c, STAT_ERRO
        cp CH_ST_DIR
        jr z, STAT_DIR
        cp CH_ST_OK
        jr nz, STAT_CHIP
        call TAMANHO_ABERTO     ; HL/DE
        push hl
        push de
        call ATRIBUTO_ABERTO
        ld b, a
        pop de
        pop hl
        push bc
        push hl
        push de
        ld a, CH_FILE_CLOSE
        out (CH376_CMD), a
        xor a
        out (CH376_DADOS), a
        call CH_ESPERA_INT
        pop de
        pop hl
        pop bc
        xor a
        ret
STAT_DIR:
        ld b, $10
        ld hl, 0
        ld de, 0
        xor a
        ret
STAT_RAIZ:
        ld b, $10
        ld hl, 0
        ld de, 0
        xor a
        ret
STAT_CHIP:
        call CH_STATUS_ERRO
STAT_ERRO:
        or a
        ret nz
        ld a, ERR_DISCO
        ret

ATRIBUTO_ABERTO:                ; A = atributo do arquivo aberto
        ld a, CH_DIR_INFO_READ
        out (CH376_CMD), a
        ld a, $FF
        out (CH376_DADOS), a
        call CH_ESPERA_INT
        jr c, ATRIBUTO_FIM
        cp CH_ST_OK
        jr nz, ATRIBUTO_FIM
        ld de, DIRENT
        call CH_LE_BLOCO
        ld a, (DIRENT+11)
        ret
ATRIBUTO_FIM:
        ld a, $20
        ret

RENOMEIA_INT:                   ; DE=bloco: dw antigo, dw novo (nome)
        push de
        ld a, (de)
        ld l, a
        inc de
        ld a, (de)
        ld h, a
        ex de, hl               ; DE = caminho antigo
        xor a
        ld (PERMITE_CURINGA), a
        call CANONIZA
        ld a, 1
        ld (PERMITE_CURINGA), a
        pop de
        jp c, ABRE_LE_ERRO
        push de
        call NAVEGA_PAI
        pop de
        jp c, ABRE_LE_ERRO
        ; novo nome -> COMP validado -> FCB11 em NOVO11
        push de
        inc de
        inc de
        ld a, (de)
        ld l, a
        inc de
        ld a, (de)
        ld h, a                 ; HL = novo nome
        ld de, COMP
REN_COPIA:
        ld a, (hl)
        cp 'a'
        jr c, REN_MAI
        cp 'z'+1
        jr nc, REN_MAI
        sub 32
REN_MAI:
        ld (de), a
        or a
        jr z, REN_COPIADO
        cp '\'
        jp z, REN_ERRO_POP
        cp '/'
        jp z, REN_ERRO_POP
        inc hl
        inc de
        jr REN_COPIA
REN_COPIADO:
        xor a
        ld (PERMITE_CURINGA), a
        call VALIDA_COMPONENTE
        ld a, 1
        ld (PERMITE_CURINGA), a
        jp c, REN_ERRO_POP
        ; COMP -> NOVO11 (COPIA_TEXTO: DE fonte -> HL destino)
        ld de, COMP
        ld hl, ULTIMO_COMP
        call COPIA_TEXTO
        call PADRAO_FCB
        ld hl, PADRAO11
        ld de, NOVO11
        ld bc, 11
        ldir
        pop de
        ; novo ja existe no mesmo pai?
        ld de, COMP
        ld hl, ULTIMO_COMP
        call COPIA_TEXTO
        call NOME_FINAL_CHIP
        ld hl, NOME_CHIP
        call CH_ENVIA_NOME
        ld a, CH_FILE_OPEN
        out (CH376_CMD), a
        call CH_ESPERA_INT
        jp c, ABRE_LE_ERRO
        cp CH_ST_MISS
        jr nz, REN_EXISTE
        ; reabre o antigo e edita a entrada
        call ABRE_ULTIMO
        jp c, ABRE_LE_ERRO
        cp CH_ST_OK
        jr z, REN_ABERTO
        cp CH_ST_DIR
        jr nz, REN_ERRO_CALL
; Entrada fechada com a ROM B: $F200, A=1 (MSC-DOS), PEEK(241)=0,
; DI e SP=$BFE0. O build confere o endereco deste salto; ele fica
; fora do fluxo normal porque o desvio acima salta o erro para
; REN_ERRO_CALL e o acerto cai aqui somente vindo da ROM B.
ENTRADA_ROMB:
        jp BIOS_BOOT
REN_ABERTO:
        ld a, CH_DIR_INFO_READ
        out (CH376_CMD), a
        ld a, $FF
        out (CH376_DADOS), a
        call CH_ESPERA_INT
        jp c, ABRE_LE_ERRO
        ld de, DIRENT
        call CH_LE_BLOCO
        ld a, CH_WR_OFS_DATA
        out (CH376_CMD), a
        xor a                   ; deslocamento 0: nome
        out (CH376_DADOS), a
        ld a, 11
        out (CH376_DADOS), a
        ld hl, NOVO11
        ld b, 11
REN_ENVIA:
        ld a, (hl)
        out (CH376_DADOS), a
        inc hl
        djnz REN_ENVIA
        ld a, CH_DIR_INFO_SAVE
        out (CH376_CMD), a
        call CH_ESPERA_INT
        jp c, ABRE_LE_ERRO
        ld a, CH_FILE_CLOSE
        out (CH376_CMD), a
        xor a
        out (CH376_DADOS), a
        call CH_ESPERA_INT
        xor a
        ret
REN_EXISTE:
        ld a, ERR_JA_EXISTE
        ret
REN_ERRO_POP:
        pop de
        ld a, ERR_CAMINHO
        ret
REN_ERRO_CALL:
        call CH_STATUS_ERRO
        jp ABRE_LE_ERRO

; ---- Leitura/escrita em posicao (para COPY e FCB) ----------------------
; Bloco: dw caminho, dw buffer, dw comprimento, dd deslocamento.
LE_AT_INT:                      ; DE = bloco; HL = lidos, A = erro
        push de
        call BLOCO_CAMINHO
        call ABRE_LE_INT
        pop de
        or a
        ret nz
        push de
        ld hl, 6
        add hl, de
        ex de, hl               ; DE = &deslocamento
        call LOCALIZA
        pop de
        jr c, LE_AT_ERRO
        push de
        inc de
        inc de
        ld a, (de)
        ld l, a
        inc de
        ld a, (de)
        ld h, a
        inc de
        ld a, (de)
        ld c, a
        inc de
        ld a, (de)
        ld b, a
        ex de, hl               ; DE = buffer, BC = comprimento
        call LE_INT
        pop de
        push hl
        push af
        call FECHA_INT
        pop af
        pop hl
        ret
LE_AT_ERRO:
        call FECHA_INT
        ld hl, 0
        ld a, ERR_DISCO
        ret

ESCREVE_AT_INT:                 ; DE = bloco; cria se nao existe
        push de
        call BLOCO_CAMINHO
        call ABRE_LE_INT
        pop de
        or a
        jr z, ESC_AT_ABERTO
        cp ERR_NAO_ACHOU
        jr nz, ESC_AT_RET
        push de
        call BLOCO_CAMINHO
        call ABRE_ESCREVE_INT   ; cria vazio
        pop de
        or a
        ret nz
ESC_AT_ABERTO:
        push de
        ld hl, 6
        add hl, de
        ex de, hl
        call LOCALIZA
        pop de
        jr c, LE_AT_ERRO
        push de
        inc de
        inc de
        ld a, (de)
        ld l, a
        inc de
        ld a, (de)
        ld h, a
        inc de
        ld a, (de)
        ld c, a
        inc de
        ld a, (de)
        ld b, a
        ex de, hl
        call ESCREVE_INT
        pop de
        push af
        ld a, 2
        ld (FLUXO), a           ; fecha gravando tamanho/data
        call FECHA_INT
        pop af
        ret
ESC_AT_RET:
        ret

BLOCO_CAMINHO:                  ; DE=bloco -> DE=caminho (preserva pilha)
        ld a, (de)
        ld l, a
        inc de
        ld a, (de)
        ld h, a
        ex de, hl
        ret

; ---- Gravacao de setor (base do FORMAT.COM) --------------------------
; SETOR_INT: DE = bloco dw buffer, dd LBA. Grava 512 bytes por
; CMD_SEC_LOCATE/CMD_SEC_WRITE do CH376S. A semantica exata desses
; comandos e ponto de integracao a conferir no datasheet/hardware.
SETOR_INT:
        push de
        inc de
        inc de
        ld hl, FMT_LBA
        ld b, 4
SETOR_COPIA_LBA:
        ld a, (de)
        ld (hl), a
        inc de
        inc hl
        djnz SETOR_COPIA_LBA
        pop de
        ld a, (de)
        ld l, a
        inc de
        ld a, (de)
        ld h, a
        ld (SETOR_BUF), hl
        call GRAVA_SETOR
        jr c, SETOR_ERRO
        xor a
        ret
SETOR_ERRO:
        ld a, ERR_DISCO
        ret

GRAVA_SETOR:                    ; grava (SETOR_BUF) 512 bytes no FMT_LBA
        ld a, CH_SEC_LOCATE
        out (CH376_CMD), a
        ld hl, FMT_LBA
        ld b, 4
GRAVA_S1:
        ld a, (hl)
        out (CH376_DADOS), a
        inc hl
        djnz GRAVA_S1
        call CH_ESPERA_INT
        ret c
        cp CH_ST_OK
        jr nz, GRAVA_S_ERRO
        ld a, CH_SEC_WRITE
        out (CH376_CMD), a
        ld a, 1
        out (CH376_DADOS), a
        ld hl, (SETOR_BUF)
GRAVA_S_LOOP:
        call CH_ESPERA_INT
        ret c
        cp CH_ST_WRITE
        jr z, GRAVA_S_BLOCO
        cp CH_ST_OK
        jr z, GRAVA_S_OK
        jr GRAVA_S_ERRO
GRAVA_S_BLOCO:
        ld a, CH_WR_REQ_DATA
        out (CH376_CMD), a
        call CH_ESPERA_BUSY
        in a, (CH376_DADOS)
        or a
        jr z, GRAVA_S_GO
        ld b, a
GRAVA_S_COPIA:
        ld a, (hl)
        out (CH376_DADOS), a
        inc hl
        djnz GRAVA_S_COPIA
GRAVA_S_GO:
        ld a, CH_BYTE_WR_GO
        out (CH376_CMD), a
        jr GRAVA_S_LOOP
GRAVA_S_OK:
        or a
        ret
GRAVA_S_ERRO:
        scf
        ret

; ---- Chamadas de sistema ----------------------------------------------
BDOS:
        ld a, c
        cp $40
        jp nc, BDOS_ESTENDIDA
        push bc
        push de
        push hl
        ld hl, TABELA_BDOS
        ld b, 0
        add hl, bc
        add hl, bc
        ld a, (hl)
        inc hl
        ld h, (hl)
        ld l, a
        pop bc                  ; BC original (era HL) - descartado
        pop de
        pop bc
        jp (hl)
TABELA_BDOS:
        dw F00_RESET, F01_CONIN_ECO, F02_CONOUT, F03_READER
        dw F04_PUNCH, F05_LIST, F06_DIRETO, F07_IOBYTE_LE
        dw F08_IOBYTE_GRAVA, F09_IMPRIME, F10_LE_LINHA, F11_CONST
        dw F12_VERSAO, F13_RESET_DISCO, F14_SELECIONA, F15_ABRE_FCB
        dw F16_FECHA_FCB, F17_BUSCA_1, F18_BUSCA_N, F19_APAGA_FCB
        dw F20_LE_SEQ, F21_ESCREVE_SEQ, F22_CRIA_FCB, F23_RENOMEIA_FCB
        dw F24_LOGIN, F25_DRIVE, F26_DMA, F27_ALLOC
        dw F28_PROTEGE, F29_RO, F30_ATRIBUTOS, F31_DPB
        dw F32_USUARIO, F33_LE_RAND, F34_ESCREVE_RAND, F35_TAMANHO_FCB
        dw F36_RAND_SEQ, F37_RESET_DRIVE, F38_NADA, F39_NADA
        dw F34_ESCREVE_RAND

F00_RESET:
        jp QUENTE
F01_CONIN_ECO:
        call BIOS_CONIN
        push af
        ld c, a
        cp 13
        jr z, F01_CRLF
        call BIOS_CONOUT
        pop af
        ret
F01_CRLF:
        call BIOS_CONOUT
        ld c, 10
        call BIOS_CONOUT
        pop af
        ret
F02_CONOUT:
        ld c, e
        jp BIOS_CONOUT
F03_READER:
        jp BIOS_READER
F04_PUNCH:
        ld c, e
        jp BIOS_PUNCH
F05_LIST:
        ld c, e
        jp BIOS_LIST
F06_DIRETO:
        ld a, e
        cp $FF
        jr z, F06_LE
        cp $FE
        jr z, F06_ESTADO
        ld c, e
        jp BIOS_CONOUT
F06_LE:
        call BIOS_CONST
        or a
        ret z
        jp BIOS_CONIN
F06_ESTADO:
        jp BIOS_CONST
F07_IOBYTE_LE:
        xor a
        ret
F08_IOBYTE_GRAVA:
F28_PROTEGE:
F30_ATRIBUTOS:
F38_NADA:
F39_NADA:
        xor a
        ret
F09_IMPRIME:
        ex de, hl
F09_1:  ld a, (hl)
        cp '$'
        ret z
        ld c, a
        push hl
        call BIOS_CONOUT
        pop hl
        inc hl
        jr F09_1
F10_LE_LINHA:                   ; DE = buffer (max, conta, texto)
        push de
        ld a, (de)
        ld b, a                 ; maximo
        inc de
        inc de
        ld c, 0                 ; digitados
F10_LOOP:
        push bc
        push de
        call BIOS_CONIN
        pop de
        pop bc
        cp 13
        jr z, F10_FIM
        cp 3                   ; CTRL-C: boot quente
        jr z, F10_CTRLC
        cp 8
        jr z, F10_BS
        cp ' '
        jr c, F10_LOOP
        ld h, a
        ld a, c
        cp b
        jr nc, F10_LOOP
        ld a, h
        ld (de), a
        inc de
        inc c
        push bc
        push de
        ld c, a
        call BIOS_CONOUT
        pop de
        pop bc
        jr F10_LOOP
F10_BS:
        ld a, c
        or a
        jr z, F10_LOOP
        dec de
        dec c
        push bc
        push de
        ld c, 8
        call BIOS_CONOUT
        ld c, ' '
        call BIOS_CONOUT
        ld c, 8
        call BIOS_CONOUT
        pop de
        pop bc
        jr F10_LOOP
F10_FIM:
        push bc
        ld c, 13
        call BIOS_CONOUT
        ld c, 10
        call BIOS_CONOUT
        pop bc
        pop de
        inc de
        ld a, c
        ld (de), a
        ret
F10_CTRLC:
        pop de
        jp QUENTE
F11_CONST:
        jp BIOS_CONST
F12_VERSAO:
        ld hl, $0022            ; compativel CP/M 2.2
        ld a, l
        ret
F13_RESET_DISCO:
        call MONTA_PENDRIVE
        ld hl, DMA_PADRAO
        ld (DMA_ATUAL), hl
        ld a, '\'
        ld (CWD), a
        xor a
        ld (CWD+1), a
        ret
F14_SELECIONA:
        ld a, e
        or a
        jr nz, F14_NAO
        xor a
        ret
F14_NAO:
        ld a, $FF
        ret
F24_LOGIN:
        ld hl, 1
        ld a, l
        ret
F25_DRIVE:
        xor a
        ret
F26_DMA:
        ex de, hl
        ld (DMA_ATUAL), hl
        ret
F27_ALLOC:
        ld de, DISCO_INFO
        call CONSULTA_DISCO
        ld hl, DISCO_INFO
        ret
F29_RO:
        ld hl, 0
        xor a
        ret
F31_DPB:
        ld hl, DPB_FALSO
        ret
F32_USUARIO:
        ld a, e
        cp $FF
        jr z, F32_LE
        xor a
        ret
F32_LE:
        xor a
        ret
F37_RESET_DRIVE:
        xor a
        ret
DPB_FALSO:
        dw 64
        db 5, 31, 1
        dw 1019, 511
        db $FF, $00
        dw 128, 2

BDOS_ESTENDIDA:
        ld a, c
        cp F_CWD
        jr z, X_CWD
        cp F_CHDIR
        jp z, CHDIR_INT
        cp F_MKDIR
        jp z, MKDIR_INT
        cp F_RMDIR
        jp z, RMDIR_INT
        cp F_ABRE_LE
        jp z, ABRE_LE_INT
        cp F_LE
        jr z, X_LE
        cp F_FECHA
        jr z, X_FECHA
        cp F_ABRE_ESCREVE
        jp z, ABRE_ESCREVE_INT
        cp F_ESCREVE
        jr z, X_ESCREVE
        cp F_APAGA
        jp z, APAGA_INT
        cp F_RENOMEIA
        jp z, RENOMEIA_INT
        cp F_ENUM_1
        jr z, X_ENUM_1
        cp F_ENUM_N
        jp z, ENUM_PROXIMO
        cp F_DISCO
        jr z, X_DISCO
        cp F_STAT
        jp z, STAT_INT
        cp F_LE_AT
        jp z, LE_AT_INT
        cp F_ESCREVE_AT
        jp z, ESCREVE_AT_INT
        cp F_DATA
        jr z, X_DATA
        cp F_SETOR
        jp z, SETOR_INT
        cp F_VERSAO
        jr z, X_VERSAO
        cp F_BASIC
        jp z, VAI_BASIC
        ld a, ERR_CAMINHO
        ret
X_CWD:
        ld hl, CWD
        ex de, hl
        call COPIA_TEXTO
        xor a
        ret
X_LE:                           ; DE=bloco: dw buffer, dw maximo
        call BLOCO_BUF_LEN
        jp LE_INT
X_ESCREVE:                      ; DE=bloco: dw buffer, dw bytes
        call BLOCO_BUF_LEN
        jp ESCREVE_INT
BLOCO_BUF_LEN:                  ; DE=bloco -> DE=buffer BC=comprimento
        ld a, (de)
        ld l, a
        inc de
        ld a, (de)
        ld h, a
        inc de
        ld a, (de)
        ld c, a
        inc de
        ld a, (de)
        ld b, a
        ex de, hl
        ret
X_FECHA:
        call FECHA_INT
        xor a
        ret
X_ENUM_1:                       ; DE=bloco: dw padrao, dw buffer
        push de
        call BLOCO_CAMINHO      ; DE = padrao
        pop hl
        inc hl
        inc hl
        ld a, (hl)
        inc hl
        ld h, (hl)
        ld l, a                 ; HL = buffer
        jp ENUM_INICIA
X_DISCO:
        push de
        call CONSULTA_DISCO
        pop de
        xor a
        ret
X_DATA:                         ; DE=bloco 4: zero le, senao grava
        ld a, (de)
        ld l, a
        inc de
        ld a, (de)
        or l
        inc de
        ld a, (de)
        or l
        inc de
        ld a, (de)
        or l
        dec de
        dec de
        dec de
        jr nz, X_DATA_GRAVA
        ld hl, DATA_SESSAO
        ld bc, 4
        ldir
        xor a
        ret
X_DATA_GRAVA:
        ex de, hl
        ld de, DATA_SESSAO
        ld bc, 4
        ldir
        xor a
        ret
X_VERSAO:
        ld hl, VERSAO_MAIOR*256+VERSAO_MENOR
        xor a
        ret

; ---- FCB (estilo CP/M / MSX-DOS 1) -------------------------------------
; FCB: +0 drive, +1 nome 11, +12 extent, +13 s1, +14 s2, +15 rc,
; +32 cr, +33 r0, +34 r1, +35 r2. Arquivo sempre no diretorio
; corrente. Um FCB por vez na pratica (chip de arquivo unico), mas as
; operacoes sao sem estado: cada registro abre, posiciona e fecha.
FCB_NOME_CAMINHO:               ; DE=FCB -> TMP_CAMINHO = nome.ext
        push bc
        push de
        push hl
        inc de
        ld hl, TMP_CAMINHO
        ld b, 8
        call FCB_PARTE
        push de
        ld a, (de)
        cp ' '
        jr z, FCB_SEM_EXT
        ld (hl), '.'
        inc hl
        ld b, 3
        call FCB_PARTE
FCB_SEM_EXT:
        pop de
        ld (hl), 0
        pop hl
        pop de
        pop bc
        ret
FCB_PARTE:                      ; DE=fonte HL=destino B=largura
        ld a, (de)
        cp ' '
        jr z, FCB_PARTE_PULA
        ld (hl), a
        inc hl
FCB_PARTE_PULA:
        inc de
        djnz FCB_PARTE
        ret

FCB_POSICAO_SEQ:                ; DE=FCB -> POS32 = ((ex*128)+cr)*128
        push bc
        push hl
        ld hl, 12
        add hl, de
        ld a, (hl)              ; extent
        ld hl, 32
        add hl, de
        ld c, (hl)              ; cr
        ; registro = extent*128 + cr (15 bits)
        ld l, a
        ld h, 0
        add hl, hl
        add hl, hl
        add hl, hl
        add hl, hl
        add hl, hl
        add hl, hl
        add hl, hl              ; extent*128
        ld b, 0
        add hl, bc
        ; posicao = registro*128
        add hl, hl
        add hl, hl
        add hl, hl
        add hl, hl
        add hl, hl
        add hl, hl
        add hl, hl
        ld (POS32), hl
        ld hl, 0
        adc hl, hl              ; carry do ultimo deslocamento
        ld (POS32+2), hl
        pop hl
        pop bc
        ret

FCB_AVANCA_SEQ:                 ; DE=FCB: cr++, extent se passar
        push hl
        ld hl, 32
        add hl, de
        inc (hl)
        ld a, (hl)
        cp 128
        jr c, FCB_AVANCA_FIM
        ld (hl), 0
        ld hl, 12
        add hl, de
        inc (hl)
FCB_AVANCA_FIM:
        pop hl
        ret

FCB_MONTA_BLOCO_AT:             ; DE=FCB; bloco AT p/ DMA 128 POS32
        push de
        call FCB_NOME_CAMINHO
        pop de
        ld hl, TMP_CAMINHO
        ld (BLOCO_AT), hl
        ld hl, (DMA_ATUAL)
        ld (BLOCO_AT+2), hl
        ld hl, 128
        ld (BLOCO_AT+4), hl
        ld hl, (POS32)
        ld (BLOCO_AT+6), hl
        ld hl, (POS32+2)
        ld (BLOCO_AT+8), hl
        ret

F15_ABRE_FCB:
        push de
        call FCB_NOME_CAMINHO
        ld de, TMP_CAMINHO
        call STAT_INT
        pop de
        or a
        jr nz, FCB_NAO_ACHOU
        ld a, b
        and $10
        jr nz, FCB_NAO_ACHOU    ; diretorio nao abre como arquivo
        ; rc = registros do arquivo neste extent (teto 128)
        push de
        ld de, 127
        add hl, de
        ld b, 7
FCB_RC_DIV:
        srl h
        rr l
        djnz FCB_RC_DIV
        pop de
        ld a, l
        cp 128
        jr c, FCB_RC_GRAVA
        ld a, 128
FCB_RC_GRAVA:
        ld hl, 15
        add hl, de
        ld (hl), a
        xor a
        ret
FCB_NAO_ACHOU:
        ld a, $FF
        ret

F16_FECHA_FCB:
        push de
        call FCB_NOME_CAMINHO
        ld de, TMP_CAMINHO
        call STAT_INT
        pop de
        or a
        jr nz, FCB_NAO_ACHOU
        xor a
        ret

F22_CRIA_FCB:
        push de
        call FCB_NOME_CAMINHO
        ld de, TMP_CAMINHO
        call ABRE_ESCREVE_INT
        or a
        jr nz, FCB_CRIA_ERRO
        call FECHA_INT
        pop de
        ld hl, 12
        add hl, de
        ld (hl), 0              ; extent
        ld hl, 15
        add hl, de
        ld (hl), 0              ; rc
        ld hl, 32
        add hl, de
        ld (hl), 0              ; cr
        xor a
        ret
FCB_CRIA_ERRO:
        pop de
        ld a, $FF
        ret

F17_BUSCA_1:
        call FCB_PADRAO_TEXTO
        ld de, TMP_CAMINHO
        ld hl, (DMA_ATUAL)
        call ENUM_INICIA
        or a
        jr nz, FCB_NAO_ACHOU
        xor a
        ret
F18_BUSCA_N:
        call ENUM_PROXIMO
        or a
        jr nz, FCB_NAO_ACHOU
        xor a
        ret
FCB_PADRAO_TEXTO:               ; DE=FCB c/ '?' -> TMP_CAMINHO nome.ext
        push bc
        push de
        push hl
        inc de
        ld hl, TMP_CAMINHO
        ld b, 8
        call FCB_PARTE_Q
        ld a, (de)
        cp ' '
        jr z, FCB_P_SEM_EXT
        ld (hl), '.'
        inc hl
        ld b, 3
        call FCB_PARTE_Q
FCB_P_SEM_EXT:
        ld (hl), 0
        pop hl
        pop de
        pop bc
        ret
FCB_PARTE_Q:
        ld a, (de)
        cp ' '
        jr z, FCB_P_PULA
        ld (hl), a
        inc hl
FCB_P_PULA:
        inc de
        djnz FCB_PARTE_Q
        ret

F19_APAGA_FCB:
        ld (FCB_ATUAL), de
        push de
        call FCB_PADRAO_TEXTO
        pop de
        xor a
        ld (APAGA_CONTA), a
F19_LOOP:
        ld de, TMP_CAMINHO
        ld hl, DIRENT
        call ENUM_INICIA
        or a
        jr nz, F19_FIM
        ld a, (DIRENT+11)
        and $10
        jr nz, F19_FIM          ; nao apaga diretorio por FCB
        ; monta nome achado e apaga
        ld de, DIRENT-1     ; truque: FCB_NOME le de DE+1
        call FCB_NOME_CAMINHO
        ld de, TMP_CAMINHO
        call APAGA_INT
        or a
        jr nz, F19_FIM
        ld a, (APAGA_CONTA)
        inc a
        ld (APAGA_CONTA), a
        ; restaura padrao (TMP foi sobrescrito): chamador guarda FCB
        ; em FCB_ATUAL antes; aqui reconstroi do FCB salvo
        ld de, (FCB_ATUAL)
        call FCB_PADRAO_TEXTO
        jr F19_LOOP
F19_FIM:
        ld a, (APAGA_CONTA)
        or a
        jp z, FCB_NAO_ACHOU
        xor a
        ret

F23_RENOMEIA_FCB:               ; DE=FCB, novo nome em DE+17
        ld (FCB_ATUAL), de
        push de
        call FCB_NOME_CAMINHO
        ld hl, TMP_CAMINHO
        ld de, TMP_ANTIGO
        ex de, hl
        call COPIA_TEXTO
        pop de
        push de
        ld hl, 16
        add hl, de
        ex de, hl               ; DE = FCB+16 (drive do novo)
        call FCB_NOME_CAMINHO
        pop de
        ld hl, TMP_ANTIGO
        ld (BLOCO_REN), hl
        ld hl, TMP_CAMINHO
        ld (BLOCO_REN+2), hl
        ld de, BLOCO_REN
        call RENOMEIA_INT
        or a
        jp nz, FCB_NAO_ACHOU
        xor a
        ret

F20_LE_SEQ:
        push de
        call FCB_POSICAO_SEQ
        call FCB_MONTA_BLOCO_AT
        ld de, BLOCO_AT
        call LE_AT_INT
        pop de
        push af
        push hl
        ld a, h
        or l
        jr z, F20_EOF
        ; completa com zeros se veio menos de 128
        ld bc, 128
        or a
        sbc hl, bc
        jr nc, F20_CHEIO
        ld hl, (DMA_ATUAL)
        pop bc                  ; BC = lidos
        push bc
        add hl, bc
        ld a, 128
        sub c
        ld b, a
F20_ZERA:
        ld (hl), 0
        inc hl
        djnz F20_ZERA
F20_CHEIO:
        pop hl
        pop af
        or a
        jr nz, F20_ERRO
        call FCB_AVANCA_SEQ
        xor a
        ret
F20_EOF:
        pop hl
        pop af
        ld a, 1                 ; fim de arquivo
        ret
F20_ERRO:
        ld a, 1
        ret

F21_ESCREVE_SEQ:
        push de
        call FCB_POSICAO_SEQ
        call FCB_MONTA_BLOCO_AT
        ld de, BLOCO_AT
        call ESCREVE_AT_INT
        pop de
        or a
        jr nz, F21_ERRO
        call FCB_AVANCA_SEQ
        xor a
        ret
F21_ERRO:
        ld a, 2                 ; disco cheio/erro
        ret

FCB_POSICAO_RAND:               ; DE=FCB -> POS32 = r*128; cr/ex de r
        push bc
        push hl
        ld hl, 33
        add hl, de
        ld a, (hl)
        ld (POS32), a
        inc hl
        ld a, (hl)
        ld (POS32+1), a
        inc hl
        ld a, (hl)
        ld (POS32+2), a
        xor a
        ld (POS32+3), a
        ; desloca 7 bits a esquerda (32 bits)
        ld b, 7
FCB_RAND_DESL:
        ld hl, POS32
        sla (hl)
        inc hl
        rl (hl)
        inc hl
        rl (hl)
        inc hl
        rl (hl)
        djnz FCB_RAND_DESL
        ; cr = r baixo 7 bits; extent = r >> 7
        ld hl, 33
        add hl, de
        ld a, (hl)
        and $7F
        ld hl, 32
        add hl, de
        ld (hl), a
        ld hl, 33
        add hl, de
        ld a, (hl)
        srl a
        inc hl
        ld b, (hl)
        sla b
        or b
        and $1F
        ld hl, 12
        add hl, de
        ld (hl), a
        pop hl
        pop bc
        ret

F33_LE_RAND:
        push de
        call FCB_POSICAO_RAND
        call FCB_MONTA_BLOCO_AT
        ld de, BLOCO_AT
        call LE_AT_INT
        pop de
        ld a, h
        or l
        jr z, F20_EOF_RAND
        xor a
        ret
F20_EOF_RAND:
        ld a, 1
        ret
F34_ESCREVE_RAND:
        push de
        call FCB_POSICAO_RAND
        call FCB_MONTA_BLOCO_AT
        ld de, BLOCO_AT
        call ESCREVE_AT_INT
        pop de
        or a
        jr nz, F21_ERRO
        xor a
        ret
F35_TAMANHO_FCB:
        push de                 ; FCB
        call FCB_NOME_CAMINHO
        ld de, TMP_CAMINHO
        call STAT_INT           ; HL/DE = tamanho, B = atributo
        ld (POS32), hl
        ex de, hl
        ld (POS32+2), hl
        pop de                  ; FCB
        or a
        jr nz, F35_ZERO
        ; registros = ceil(tamanho/128), tamanho de 32 bits em POS32
        push de
        ld hl, (POS32)
        ld bc, 127
        add hl, bc
        ld (POS32), hl
        jr nc, F35_DIVIDE
        ld hl, (POS32+2)
        inc hl
        ld (POS32+2), hl
F35_DIVIDE:
        ld b, 7
F35_DIV:
        ld hl, POS32+3
        srl (hl)
        dec hl
        rr (hl)
        dec hl
        rr (hl)
        dec hl
        rr (hl)
        djnz F35_DIV
        pop de
        ld hl, 33
        add hl, de
        ld a, (POS32)
        ld (hl), a
        inc hl
        ld a, (POS32+1)
        ld (hl), a
        inc hl
        ld a, (POS32+2)
        ld (hl), a
        xor a
        ret
F35_ZERO:
        ld hl, 33
        add hl, de
        ld (hl), 0
        inc hl
        ld (hl), 0
        inc hl
        ld (hl), 0
        xor a
        ret
F36_RAND_SEQ:                   ; r = extent*128 + cr
        push hl
        ld hl, 12
        add hl, de
        ld a, (hl)
        ld hl, 32
        add hl, de
        ld b, (hl)
        sla a
        ld c, a
        ld a, b
        and $7F
        or c
        ld hl, 33
        add hl, de
        ld (hl), a
        ld hl, 12
        add hl, de
        ld a, (hl)
        srl a
        ld hl, 34
        add hl, de
        ld (hl), a
        inc hl
        ld (hl), 0
        pop hl
        ret

; ---- Variaveis e buffers ----------------------------------------------
MONTADO:        db 0
FLUXO:          db 0            ; 0 nenhum, 1 leitura, 2 escrita
FAT_TIPO:       db 0
PERMITE_CURINGA: db 1
NAV_PRIMEIRO:   db 0
PAI_RAIZ:       db 0
APAGA_CONTA:    db 0
DMA_ATUAL:      dw DMA_PADRAO
ENUM_BUF:       dw 0
FCB_ATUAL:      dw 0
LE_TOTAL:       dw 0
DATA_SESSAO:    dw $0000        ; hora FAT (0 = meia-noite)
                dw $5D99        ; data FAT 2026-12-25 (padrao declarado)
CWD:            ds 65
CANON:          ds 65
COMP:           ds 14
ULTIMO_COMP:    ds 14
NOME_CHIP:      ds 15
PADRAO11:       ds 11
NOVO11:         ds 11
DIRENT:         ds 32
TMP_CAMINHO:    ds 66
TMP_ANTIGO:     ds 16
BLOCO_AT:       ds 10
BLOCO_REN       equ BLOCO_AT
POS32:          ds 4
TAM_TMP         equ POS32
DISCO_INFO      equ DIRENT
FMT_LBA:        ds 4
SETOR_BUF:      dw 0

        end
