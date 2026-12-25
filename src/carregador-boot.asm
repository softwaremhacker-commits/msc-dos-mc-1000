; MSC-DOS - carregador de boot compartilhado com o MCS-CPM
; Preparado por Marcelo Coelho Silva.
;
; Origem: adaptado do carregador do MCS-CPM
; (~/workspace/projects/mcs-cpm/src/carregador-boot.asm), completado
; para detectar os dois sistemas no mesmo pendrive. Este modulo e a
; referencia local do contrato fechado com a ROM B em 25/12/2026:
; CALL 49783 ($C277), nao 49251; faixa reservada $B800-$BFFF com
; HIMEM do modo 64 KiB nascendo em $B7FF; entrada em $F200 com
; A=0 (MCS-CPM) ou A=1 (MSC-DOS), PEEK(241)=0, DI e SP=$BFE0.
; A ROM B local nova tem CRC32 be08421c e suites 1832/1832, ainda
; nada publicado. Nenhuma ROM foi remontada nesta frente.
;
; Comportamento:
; - Partida com JP64 em 64 KiB: mostra a busca, monta o pendrive,
;   detecta /MSCDOS.SYS e /CPM-A.IMG na raiz e carrega o sistema.
;   Sem pendrive/sistema ou com CTRL-C antes da virada do topo,
;   volta e o BASIC carrega normalmente (fallback).
; - Com os dois sistemas: BOOT.TXT opcional na raiz com CPM, DOS ou
;   BASIC decide sem perguntar; sem BOOT.TXT valido, pergunta
;   [1] MCS-CPM / [2] MSC-DOS / [CTRL-C] BASIC, espera cerca de
;   10 s e o padrao ao fim da espera e o MCS-CPM. Com um so
;   sistema presente, ele entra direto.
; - Ja no BASIC, CALL 49783 repete a tentativa preservando o
;   programa (a faixa $B800-$BFFF e reservada).
; - Modo 48 KiB: a partida nao tenta; o CALL mostra erro limpo,
;   grava o motivo 6 e volta ao BASIC sem mudar nada.
; - MSCDOS.SYS e validado pelo tamanho exato do arquivo e pelo
;   cabecalho de 128 bytes (assinatura, versao 1, carga $DC00,
;   tamanho e soma16 conferida ja com o topo em RAM).
;
; Codigos de motivo em PEEK(241), como no MCS-CPM: 0 entrou no
; sistema, 1 sem pendrive, 2 sem CPM-A.IMG ou nenhum sistema,
; 3 imagem invalida, 4 erro de leitura/timeout, 5 cancelado,
; 6 JP64 fora de 64 KiB, 7 BOOT.TXT pediu BASIC, 8 sem
; MSCDOS.SYS, 9 MSCDOS.SYS invalido.
;
; Pontos de integracao (EQU abaixo; defines do montador tem
; prioridade, para o harness de teste):
;   ROMB_PRINT   imprime string terminada em 0 (HL) na tela de
;                texto de 32 colunas, avancando o cursor.
;   ROMB_TECLA   devolve em A o codigo da tecla ou 0 se nenhuma
;                (sem bloquear); CTRL-C = 3, digitos ASCII.
;   PEEK_241     celula $00F1 que o BASIC le como PEEK(241).
;   PORTA_STATUS/BIT_JP64  leitura do jumper JP64. ATENCAO: $0C
;                bit 1 e o valor declarado na arquitetura do
;                MCS-CPM, mas $0C tambem e o status da Centronics
;                na PL48 de E/S. A frente de hardware/ROM B precisa
;                declarar onde o MODE64 e legivel antes da
;                integracao; aqui fica como EQU, sem resolver.
;   BANCO_FLASH  banco da flash onde este modulo mora (a virada do
;                topo usa BANCO_FLASH com D7+D6; a volta restaura
;                BANCO_FLASH sem D7/D6).
;
; Entradas neste banco: +0 PARTIDA (gancho de reset), +3
; CALL_SISTEMA (alvo do vetor $C277 = CALL 49783 na ROM B).

        org     $C000           ; banco da flash, topo em ROM

ROMB_PRINT      equ     $0000   ; preencher na rodada da ROM B
ROMB_TECLA      equ     $0000   ; preencher na rodada da ROM B
PEEK_241        equ     $00F1   ; confirmado na integracao ROM B
PORTA_STATUS    equ     $0C     ; ver atencao no cabecalho
BIT_JP64        equ     1
BANCO_FLASH     equ     0

CH_DADOS        equ     $08
CH_CMD          equ     $09
PORTA_BANCO     equ     $0A
RAM_CARREGADOR  equ     $B800   ; faixa reservada no modo 64 KiB

; Estado e buffers na faixa reservada (nunca em flash)
HDR_DOS         equ     $BE00   ; 128 bytes
HDR_CPM         equ     $BE80   ; 128 bytes
BOOT_BUF        equ     $BF00   ; 16 bytes
ESTADO          equ     $BF80
VEIO_PARTIDA    equ     ESTADO+0
TEM_DOS         equ     ESTADO+1
TEM_CPM         equ     ESTADO+2
ESCOLHA         equ     ESTADO+3        ; 1 = CPM, 2 = DOS
PARAM_CARGA     equ     ESTADO+4        ; dw endereco de carga
PARAM_TAMANHO   equ     ESTADO+6        ; dw tamanho da imagem
PARAM_SOMA      equ     ESTADO+8        ; dw soma de 16 bits
PARAM_ENTRADA   equ     ESTADO+10       ; dw endereco de entrada
TAM_ARQUIVO     equ     ESTADO+12       ; 4 bytes (GET_FILE_SIZE)

; ---- Entradas ---------------------------------------------------------
        jp      PARTIDA
        jp      CALL_SISTEMA

PARTIDA:
        in      a, (PORTA_STATUS)
        bit     BIT_JP64, a
        ret     z               ; modo 48: BASIC de sempre
        ld      a, 1
        ld      (VEIO_PARTIDA), a
        jp      TENTA

CALL_SISTEMA:
        in      a, (PORTA_STATUS)
        bit     BIT_JP64, a
        jp      nz, CALL_64
        ld      hl, MSG_MODO_48
        call    ROMB_PRINT
        ld      a, 6
        ld      (PEEK_241), a
        ret                     ; volta ao BASIC, nada muda
CALL_64:
        xor     a
        ld      (VEIO_PARTIDA), a

TENTA:
        ld      hl, MSG_BUSCANDO
        call    ROMB_PRINT
        ld      hl, MSG_CANCELA
        call    ROMB_PRINT
        call    CH_MONTA        ; carry + A = motivo (1 ou 5)
        jp      c, FALHA
        ; deteccao dos dois sistemas (presenca na raiz)
        ld      hl, NOME_DOS
        call    CH_EXISTE
        ld      (TEM_DOS), a
        ld      hl, NOME_CPM
        call    CH_EXISTE
        ld      (TEM_CPM), a
        ld      a, (TEM_DOS)
        ld      b, a
        ld      a, (TEM_CPM)
        or      b
        jp      z, SEM_SISTEMA
        ; BOOT.TXT decide, se valido
        call    LE_BOOT_TXT     ; A: 0 invalido/ausente, 1 CPM,
                                ;    2 DOS, 3 BASIC
        cp      3
        jp      z, BOOT_BASIC
        cp      1
        jp      z, ESCOLHE_CPM
        cp      2
        jp      z, ESCOLHE_DOS
        ; sem BOOT.TXT valido: um so sistema carrega direto
        ld      a, (TEM_DOS)
        or      a
        jp      z, ESCOLHE_CPM   ; so CPM
        ld      a, (TEM_CPM)
        or      a
        jp      z, ESCOLHE_DOS   ; so DOS
        ; os dois: pergunta, espera ~10 s; padrao = MCS-CPM
        ld      hl, MSG_ESCOLHA
        call    ROMB_PRINT
        ld      bc, 21          ; 21 x 65536 voltas de pausa
MENU_LACO:
        push    bc
        call    ROMB_TECLA
        cp      3
        jp      z, MENU_CANCELA
        cp      '1'
        jp      z, MENU_CPM
        cp      '2'
        jp      z, MENU_DOS
        ld      hl, 0           ; pausa: 65536 voltas (~10 s no total)
MENU_PAUSA:
        dec     hl
        ld      a, h
        or      l
        jp      nz, MENU_PAUSA
        pop     bc
        dec     bc
        ld      a, b
        or      c
        jp      nz, MENU_LACO
        jp      ESCOLHE_CPM      ; fim da espera: padrao MCS-CPM
MENU_CANCELA:
        pop     bc
        jp      CANCELADO
MENU_CPM:
        pop     bc
        jp      ESCOLHE_CPM
MENU_DOS:
        pop     bc
        jp      ESCOLHE_DOS

SEM_SISTEMA:
        ld      a, 2
        jp      FALHA
BOOT_BASIC:
        ld      a, 7
        jp      FALHA
CANCELADO:
        ld      a, 5
        jp      FALHA

ESCOLHE_CPM:
        ld      a, (TEM_CPM)
        or      a
        jp      z, SEM_SISTEMA   ; BOOT.TXT pediu o que nao ha
        ld      a, 1
        ld      (ESCOLHA), a
        ld      hl, MSG_CARREGA_CPM
        call    ROMB_PRINT
        call    VALIDA_CPM      ; carry + A = motivo (3 ou 4)
        jp      c, FALHA
        jp      CARREGA

ESCOLHE_DOS:
        ld      a, (TEM_DOS)
        or      a
        jp      z, SEM_MSCDOS    ; BOOT.TXT pediu DOS ausente
        ld      a, 2
        ld      (ESCOLHA), a
        ld      hl, MSG_CARREGA_DOS
        call    ROMB_PRINT
        call    VALIDA_DOS      ; carry + A = motivo (9 ou 4)
        jp      c, FALHA
        jp      CARREGA
SEM_MSCDOS:
        ld      a, 8
        jp      FALHA

; Arquivo escolhido ja aberto e posicionado apos o cabecalho.
; Copia o residente para a faixa reservada e executa de la: depois
; da virada do topo a flash sai da frente.
CARREGA:
        ld      hl, RESIDENTE
        ld      de, RAM_CARREGADOR
        ld      bc, FIM_RESIDENTE-RESIDENTE
        ldir
        ld      hl, FALHA_SEM_TOPO
        push    hl              ; retorno em caso de falha tardia
        jp      RAM_CARREGADOR

FALHA:                          ; A = motivo, topo ainda em flash
        ld      (PEEK_241), a
        call    MOSTRA_MOTIVO
        ld      a, (VEIO_PARTIDA)
        or      a
        ret     z               ; veio do CALL: programa preservado
        ld      hl, MSG_BASIC
        call    ROMB_PRINT
        call    ESPERA_2S
        ret                     ; partida segue: BASIC carrega normal

FALHA_SEM_TOPO:                 ; residente ja desfez a virada
        jp      FALHA           ; A = motivo (3 ou 4)

MOSTRA_MOTIVO:                  ; A = codigo 1..9
        push    af
        ld      hl, MSG_NAO_CARREG
        call    ROMB_PRINT
        pop     af
        dec     a
        add     a, a
        ld      hl, TAB_MOTIVOS
        add     a, l
        ld      l, a
        jp      nc, MM_OK
        inc     h
MM_OK:
        ld      a, (hl)
        inc     hl
        ld      h, (hl)
        ld      l, a
        jp      ROMB_PRINT
TAB_MOTIVOS:
        dw      MSG_SEM_PEN, MSG_SEM_SIST, MSG_INVALIDA
        dw      MSG_LEITURA, MSG_CANCELADO, MSG_MODO_48
        dw      MSG_BOOT_BASIC, MSG_SEM_DOS, MSG_DOS_INVALIDO

ESPERA_2S:                      ; ~2 s a 3,58 MHz (laco de ~26 ciclos)
        ld      bc, 0
        ld      de, 4
ESPERA_LACO:
        dec     bc
        ld      a, b
        or      c
        jp      nz, ESPERA_LACO
        dec     de
        ld      a, d
        or      e
        jp      nz, ESPERA_LACO
        ret

; ---- CH376S -----------------------------------------------------------
CH_ESPERA:                      ; A = status; carry = timeout
        ld      bc, 0
CH_ESP_LACO:
        in      a, (CH_CMD)
        bit     7, a
        jp      z, CH_ESP_OK
        dec     bc
        ld      a, b
        or      c
        jp      nz, CH_ESP_LACO
        scf
        ret
CH_ESP_OK:
        ld      a, $22          ; GET_STATUS
        out     (CH_CMD), a
        ld      bc, 0
CH_ESP_BUSY:
        in      a, (CH_CMD)
        and     $10             ; busy
        jp      z, CH_ESP_LE
        dec     bc
        ld      a, b
        or      c
        jp      nz, CH_ESP_BUSY
CH_ESP_LE:
        in      a, (CH_DADOS)
        or      a                ; limpa carry
        ret

; Monta o pendrive: presenca, modo host, conexao e montagem com
; repeticao por ate ~5 s; CTRL-C cancela. Carry + A = 1 ou 5.
CH_MONTA:
        ld      a, $06          ; CHECK_EXIST
        out     (CH_CMD), a
        ld      a, $57
        out     (CH_DADOS), a
        in      a, (CH_DADOS)
        cp      $A8
        jp      nz, CH_SEM_PEN
        ld      a, $15          ; SET_USB_MODE
        out     (CH_CMD), a
        ld      a, 6            ; host USB com SOF
        out     (CH_DADOS), a
        in      a, (CH_DADOS)
        cp      $51
        jp      nz, CH_SEM_PEN
        ld      b, 100          ; ~5 s de tentativas
CH_MONTA_LACO:
        push    bc
        call    ROMB_TECLA
        cp      3               ; CTRL-C
        jp      z, CH_CANCELADO_POP
        ld      a, $30          ; DISK_CONNECT
        out     (CH_CMD), a
        call    CH_ESPERA
        jp      c, CH_MONTA_PROXIMA
        cp      $14
        jp      nz, CH_MONTA_PROXIMA
        ld      a, $31          ; DISK_MOUNT
        out     (CH_CMD), a
        call    CH_ESPERA
        jp      c, CH_MONTA_PROXIMA
        cp      $14
        jp      nz, CH_MONTA_PROXIMA
        call    CH_DESCARTA     ; identificacao (36 bytes)
        pop     bc
        or      a
        ret
CH_MONTA_PROXIMA:
        pop     bc
        ld      hl, 30000       ; pausa entre tentativas
CH_MONTA_PAUSA:
        dec     hl
        ld      a, h
        or      l
        jp      nz, CH_MONTA_PAUSA
        djnz    CH_MONTA_LACO
CH_SEM_PEN:
        ld      a, 1
        scf
        ret
CH_CANCELADO_POP:
        pop     bc
        ld      a, 5
        scf
        ret

CH_DESCARTA:
        ld      a, $27          ; RD_USB_DATA0
        out     (CH_CMD), a
        in      a, (CH_DADOS)
        ld      b, a
        or      a
        ret     z
CH_DESC_LACO:
        in      a, (CH_DADOS)
        djnz    CH_DESC_LACO
        ret

; HL = nome "/ARQUIVO.EXT" terminado em 0. A = status do FILE_OPEN
; ($14 arquivo, $41 diretorio, $42 nao achou), carry = timeout.
CH_ABRE:
        ld      a, $2F          ; SET_FILE_NAME
        out     (CH_CMD), a
CH_ABRE_NOME:
        ld      a, (hl)
        out     (CH_DADOS), a
        inc     hl
        or      a
        jp      nz, CH_ABRE_NOME
        ld      a, $32          ; FILE_OPEN
        out     (CH_CMD), a
        jp      CH_ESPERA

; HL = nome. A = 1 se existe (arquivo ou diretorio), 0 se nao.
CH_EXISTE:
        call    CH_ABRE
        jp      c, CH_EXISTE_NAO
        cp      $14
        jp      z, CH_EXISTE_SIM
        cp      $41
        jp      z, CH_EXISTE_SIM
CH_EXISTE_NAO:
        xor     a
        ret
CH_EXISTE_SIM:
        ld      a, 1
        ret

; Le BC bytes (<= 128) para HL do arquivo aberto, posicao atual.
; Carry = erro ou fim de arquivo antes de completar.
CH_LE:
        push    bc              ; total pedido
        ld      a, $3A          ; BYTE_READ
        out     (CH_CMD), a
        ld      a, c
        out     (CH_DADOS), a
        ld      a, b
        out     (CH_DADOS), a
CH_LE_LACO:
        call    CH_ESPERA
        jp      c, CH_LE_ERRO
        cp      $14
        jp      z, CH_LE_FIM
        cp      $1D
        jp      nz, CH_LE_ERRO
        ld      a, $27          ; RD_USB_DATA0
        out     (CH_CMD), a
        in      a, (CH_DADOS)
        ld      b, a
        or      a
        jp      z, CH_LE_GO
CH_LE_BYTE:
        in      a, (CH_DADOS)
        ld      (hl), a
        inc     hl
        ; conta o byte no total restante (topo da pilha)
        ex      (sp), hl
        dec     hl
        ex      (sp), hl
        djnz    CH_LE_BYTE
CH_LE_GO:
        ld      a, $3B          ; BYTE_RD_GO
        out     (CH_CMD), a
        jp      CH_LE_LACO
CH_LE_FIM:
        pop     hl              ; restante: 0 = leu tudo
        ld      a, h
        or      l
        ret     z
        scf                     ; EOF antes de completar
        ret
CH_LE_ERRO:
        pop     bc
        scf
        ret

; Tamanho do arquivo aberto -> TAM_ARQUIVO (4 bytes LE).
CH_TAMANHO:
        ld      a, $0C          ; GET_FILE_SIZE
        out     (CH_CMD), a
        ld      a, $68
        out     (CH_DADOS), a
        ld      hl, TAM_ARQUIVO
        ld      b, 4
CH_TAM_LACO:
        in      a, (CH_DADOS)
        ld      (hl), a
        inc     hl
        djnz    CH_TAM_LACO
        ret

; ---- BOOT.TXT ---------------------------------------------------------
; A = 1 (CPM), 2 (DOS), 3 (BASIC) ou 0 (ausente/invalido/ilegivel:
; ignorado, a escolha segue a regra normal).
LE_BOOT_TXT:
        ld      hl, NOME_BOOT
        call    CH_ABRE
        jp      c, BOOT_INVALIDO
        cp      $14
        jp      nz, BOOT_INVALIDO
        ld      hl, BOOT_BUF
        ld      bc, 16
        ld      a, 0
BOOT_ZERA:
        ld      (hl), a
        inc     hl
        dec     bc
        ld      a, b
        or      c
        ld      a, 0
        jp      nz, BOOT_ZERA
        ld      hl, BOOT_BUF
        ld      bc, 15
        call    CH_LE           ; EOF com menos de 15: buffer vale
        ld      hl, BOOT_BUF
BOOT_PULA:
        ld      a, (hl)
        cp      ' '
        jp      z, BOOT_PULA1
        cp      9
        jp      z, BOOT_PULA1
        cp      13
        jp      z, BOOT_PULA1
        cp      10
        jp      nz, BOOT_TOKEN
BOOT_PULA1:
        inc     hl
        jp      BOOT_PULA
BOOT_TOKEN:
        ld      de, TXT_CPM
        call    BOOT_COMPARA
        jp      z, BOOT_RET1
        ld      de, TXT_DOS
        call    BOOT_COMPARA
        jp      z, BOOT_RET2
        ld      de, TXT_BASIC
        call    BOOT_COMPARA
        jp      z, BOOT_RET3
BOOT_INVALIDO:
        xor     a
        ret
BOOT_RET1:
        ld      a, 1
        ret
BOOT_RET2:
        ld      a, 2
        ret
BOOT_RET3:
        ld      a, 3
        ret

; HL = token no buffer, DE = palavra terminada em 0. Z = casa e o
; caractere seguinte e delimitador (<= espaco ou fim). Maiusculas e
; minusculas aceitas. Preserva HL.
BOOT_COMPARA:
        push    hl
BOOT_COMP_LACO:
        ld      a, (de)
        or      a
        jp      z, BOOT_COMP_FIM
        ld      b, a
        ld      a, (hl)
        cp      'a'
        jp      c, BOOT_COMP_CMP
        cp      'z'+1
        jp      nc, BOOT_COMP_CMP
        sub     32
BOOT_COMP_CMP:
        cp      b
        jp      nz, BOOT_COMP_NAO
        inc     hl
        inc     de
        jp      BOOT_COMP_LACO
BOOT_COMP_FIM:
        ld      a, (hl)
        cp      ' '+1
        jp      c, BOOT_COMP_SIM ; delimitador ou fim
BOOT_COMP_NAO:
        pop     hl
        ld      a, 1
        or      a                ; NZ
        ret
BOOT_COMP_SIM:
        pop     hl
        xor     a               ; Z
        ret
TXT_CPM:        db      "CPM", 0
TXT_DOS:        db      "DOS", 0
TXT_BASIC:      db      "BASIC", 0

; ---- Validacao das imagens --------------------------------------------
; Abre /MSCDOS.SYS, confere cabecalho de 128 bytes e tamanho exato
; do arquivo, preenche PARAM_* e deixa o arquivo posicionado no
; inicio da imagem. Carry + A = 9 (invalido) ou 4 (leitura).
VALIDA_DOS:
        ld      hl, NOME_DOS
        call    CH_ABRE
        jp      c, VALIDA_LEITURA
        cp      $14
        jp      nz, VALIDA_DOS_INVALIDA
        call    CH_TAMANHO
        ld      hl, HDR_DOS
        ld      bc, 128
        call    CH_LE
        jp      c, VALIDA_LEITURA
        ld      hl, HDR_DOS
        ld      de, ASS_DOS
        ld      b, 8
        call    COMPARA8
        jp      nz, VALIDA_DOS_INVALIDA
        ld      a, (HDR_DOS+8)
        cp      1                ; versao do formato
        jp      nz, VALIDA_DOS_INVALIDA
        ld      hl, (HDR_DOS+9)  ; carga: contrato fixa $DC00
        ld      (PARAM_CARGA), hl
        ld      de, $DC00
        or      a
        sbc     hl, de
        jp      nz, VALIDA_DOS_INVALIDA
        ld      hl, (HDR_DOS+11) ; tamanho da imagem
        ld      (PARAM_TAMANHO), hl
        ld      a, h
        or      l
        jp      z, VALIDA_DOS_INVALIDA
        ld      hl, (HDR_DOS+13) ; soma, conferida com topo em RAM
        ld      (PARAM_SOMA), hl
        ld      hl, $F200        ; entrada fixa do contrato
        ld      (PARAM_ENTRADA), hl
        ; fim = $DC00 + tamanho nao pode passar de $10000
        ld      hl, (PARAM_CARGA)
        ld      de, (PARAM_TAMANHO)
        add     hl, de
        jp      c, VALIDA_DOS_INVALIDA
        ; arquivo = 128 + tamanho, exato (bytes altos zero)
        ld      a, (TAM_ARQUIVO+2)
        ld      b, a
        ld      a, (TAM_ARQUIVO+3)
        or      b
        jp      nz, VALIDA_DOS_INVALIDA
        ld      hl, (TAM_ARQUIVO)
        ld      de, 128
        or      a
        sbc     hl, de
        jp      c, VALIDA_DOS_INVALIDA
        ld      de, (PARAM_TAMANHO)
        or      a
        sbc     hl, de
        jp      nz, VALIDA_DOS_INVALIDA
        or      a
        ret

; Abre /CPM-A.IMG (4 MiB exatos), confere o cabecalho de 128 bytes
; da area de sistema e deixa o arquivo posicionado apos ele.
; Carga $DC00, tamanho $2400, entrada $F200 (formato do MCS-CPM).
VALIDA_CPM:
        ld      hl, NOME_CPM
        call    CH_ABRE
        jp      c, VALIDA_LEITURA
        cp      $14
        jp      nz, VALIDA_INVALIDA
        call    CH_TAMANHO
        ld      a, (TAM_ARQUIVO)
        or      a
        jp      nz, VALIDA_INVALIDA
        ld      a, (TAM_ARQUIVO+1)
        or      a
        jp      nz, VALIDA_INVALIDA
        ld      a, (TAM_ARQUIVO+2)
        cp      $40              ; 4 MiB = $00400000
        jp      nz, VALIDA_INVALIDA
        ld      a, (TAM_ARQUIVO+3)
        or      a
        jp      nz, VALIDA_INVALIDA
        ld      hl, HDR_CPM
        ld      bc, 128
        call    CH_LE
        jp      c, VALIDA_LEITURA
        ld      hl, HDR_CPM
        ld      de, ASS_CPM
        ld      b, 8
        call    COMPARA8
        jp      nz, VALIDA_INVALIDA
        ld      a, (HDR_CPM+8)
        cp      1
        jp      nz, VALIDA_INVALIDA
        ld      hl, (HDR_CPM+9)
        ld      de, $DC00
        or      a
        sbc     hl, de
        jp      nz, VALIDA_INVALIDA
        ld      hl, (HDR_CPM+11)
        ld      de, $2400
        or      a
        sbc     hl, de
        jp      nz, VALIDA_INVALIDA
        ld      hl, (HDR_CPM+13)
        ld      (PARAM_SOMA), hl
        ld      hl, $DC00
        ld      (PARAM_CARGA), hl
        ld      hl, $2400
        ld      (PARAM_TAMANHO), hl
        ld      hl, $F200
        ld      (PARAM_ENTRADA), hl
        or      a
        ret

VALIDA_INVALIDA:
        ld      a, 3
        scf
        ret
VALIDA_DOS_INVALIDA:
        ld      a, 9
        scf
        ret
VALIDA_LEITURA:
        ld      a, 4
        scf
        ret

COMPARA8:                       ; HL x DE, B bytes; Z = iguais
        ld      a, (de)
        cp      (hl)
        ret     nz
        inc     hl
        inc     de
        djnz    COMPARA8
        xor     a
        ret

NOME_DOS:       db      "/MSCDOS.SYS", 0
NOME_CPM:       db      "/CPM-A.IMG", 0
NOME_BOOT:      db      "/BOOT.TXT", 0
ASS_DOS:        db      "MSCDOS", 0, 0
ASS_CPM:        db      "MCS-CPM", 0

; ---- Residente em RAM ($B800) -----------------------------------------
; Copiado para RAM_CARREGADOR e executado de la. Codigo independente
; de posicao (so saltos relativos e constantes da faixa reservada):
; vira o topo para RAM, le a imagem em blocos de ate 512 bytes
; (arquivo ja posicionado apos o cabecalho), confere a soma e salta
; para a entrada do sistema. Falha: desfaz a virada e retorna pelo
; endereco empilhado, com A = motivo. CTRL-C nao e ouvido aqui:
; depois da virada, so sucesso ou volta.
; Pilha na entrada: [retorno].
RESIDENTE:
        ld      a, BANCO_FLASH+$C0
        out     (PORTA_BANCO), a        ; topo vira RAM
        ld      hl, (PARAM_CARGA)       ; destino
        ld      de, (PARAM_TAMANHO)     ; restante total
RES_BLOCO:
        ld      a, d
        or      e
        jp      z, RES_CONFERE
        ; BC = min(restante, 512)
        ld      a, d
        cp      2
        jp      c, RES_BLOCO_MENOR
        ld      bc, 512
        jp      RES_BLOCO_PEDE
RES_BLOCO_MENOR:
        ld      b, d
        ld      c, e
RES_BLOCO_PEDE:
        push    bc
        pop     ix              ; IX = bytes deste bloco
        ld      a, $3A          ; BYTE_READ
        out     (CH_CMD), a
        ld      a, c
        out     (CH_DADOS), a
        ld      a, b
        out     (CH_DADOS), a
RES_LACO:
        ld      bc, 0
RES_ESPERA:
        in      a, (CH_CMD)
        bit     7, a
        jp      z, RES_STATUS
        dec     bc
        ld      a, b
        or      c
        jp      nz, RES_ESPERA
        jp      RES_FALHA_LEITURA
RES_STATUS:
        ld      a, $22          ; GET_STATUS
        out     (CH_CMD), a
        in      a, (CH_DADOS)
        cp      $14
        jp      z, RES_BLOCO_FIM
        cp      $1D
        jp      nz, RES_FALHA_LEITURA
        ld      a, $27          ; RD_USB_DATA0
        out     (CH_CMD), a
        in      a, (CH_DADOS)
        ld      b, a
        or      a
        jp      z, RES_GO
RES_BYTE:
        in      a, (CH_DADOS)
        ld      (hl), a
        inc     hl
        dec     de              ; restante total
        dec     ix              ; restante do bloco
        djnz    RES_BYTE
RES_GO:
        ld      a, $3B          ; BYTE_RD_GO
        out     (CH_CMD), a
        jp      RES_LACO
RES_BLOCO_FIM:
        push    ix
        pop     bc
        ld      a, b
        or      c
        jp      nz, RES_FALHA_LEITURA    ; EOF antes de completar
        jp      RES_BLOCO
RES_CONFERE:
        ld      hl, (PARAM_CARGA)
        ld      bc, (PARAM_TAMANHO)
        ld      de, 0           ; soma calculada
RES_SOMA:
        ld      a, (hl)
        add     a, e
        ld      e, a
        jp      nc, RES_SOMA_OK
        inc     d
RES_SOMA_OK:
        inc     hl
        dec     bc
        ld      a, b
        or      c
        jp      nz, RES_SOMA
        ld      hl, (PARAM_SOMA)
        ld      a, d
        cp      h
        jp      nz, RES_FALHA_SOMA
        ld      a, e
        cp      l
        jp      nz, RES_FALHA_SOMA
        pop     hl              ; descarta retorno
        xor     a
        ld      (PEEK_241), a   ; 0 = entrou no sistema
        ld      a, (ESCOLHA)
        dec     a               ; CPM: A=0; MSC-DOS: A=1
        ld      sp, $BFE0
        di
        jp      $F200           ; entrada fechada do contrato
RES_FALHA_SOMA:
        ld      a, (ESCOLHA)
        cp      2
        ld      a, 3
        jp      nz, RES_VOLTA
        ld      a, 9             ; MSCDOS.SYS invalido
        jp      RES_VOLTA
RES_FALHA_LEITURA:
        ld      a, 4
RES_VOLTA:                      ; pilha: [retorno], A = motivo
        push    af
        ld      a, BANCO_FLASH
        out     (PORTA_BANCO), a        ; topo volta a flash
        pop     af
        pop     hl              ; retorno
        jp      (hl)
FIM_RESIDENTE:

; ---- Mensagens (tela de texto de 32 colunas) ---------------------------
MSG_BUSCANDO:   db      "BUSCANDO SISTEMA NO PENDRIVE...", 13, 0
MSG_CANCELA:    db      "[CTRL-C] CANCELA E VAI AO BASIC", 13, 0
MSG_ESCOLHA:    db      "[1] MCS-CPM  [2] MSC-DOS", 13
                db      "[CTRL-C] BASIC", 13, 0
MSG_CARREGA_CPM: db     "CARREGANDO MCS-CPM...", 13, 0
MSG_CARREGA_DOS: db     "CARREGANDO MSC-DOS...", 13, 0
MSG_NAO_CARREG: db      "SISTEMA NAO CARREGADO:", 13, 0
MSG_SEM_PEN:    db      "SEM PENDRIVE.", 13, 0
MSG_SEM_SIST:   db      "SEM MSCDOS.SYS/CPM-A.IMG NA RAIZ.", 13, 0
MSG_INVALIDA:   db      "IMAGEM DO SISTEMA INVALIDA.", 13, 0
MSG_LEITURA:    db      "ERRO DE LEITURA DO PENDRIVE.", 13, 0
MSG_CANCELADO:  db      "CANCELADO.", 13, 0
MSG_MODO_48:    db      "SISTEMA EXIGE JP64 EM 64KB.", 13, 0
MSG_BOOT_BASIC: db      "BOOT.TXT PEDIU BASIC.", 13, 0
MSG_SEM_DOS:    db      "SEM MSCDOS.SYS NA RAIZ.", 13, 0
MSG_DOS_INVALIDO: db    "MSCDOS.SYS INVALIDO.", 13, 0
MSG_BASIC:      db      "CARREGANDO O BASIC...", 13, 0

        end
