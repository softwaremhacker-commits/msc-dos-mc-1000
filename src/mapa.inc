; MSC-DOS - mapa de memoria, portas e API compartilhados
; Preparado por Marcelo Coelho Silva.
;
; Esqueleto comum com o MCS-CPM (docs/ESPECIFICACAO.md): area de
; programas $0100-$DBFF e interpretador residente em $DC00. Os
; enderecos exatos de nucleo, BIOS e pilha sao gerados pelo build
; (ferramentas/monta-sistema.py passa NUCLEO_BASE, BIOS_BASE,
; PILHA_SISTEMA e CMD_TAM_MAX como defines; os valores abaixo sao
; apenas padroes para montagem avulsa). O console 64x24 sem sombra
; de texto (rolagem no proprio mapa de bits do RG6) e o driver FAT
; com subdiretorios pediram essa distribuicao dos 9 KiB de sistema.
; Contrato fechado com a ROM B: MSCDOS.SYS tem cabecalho de 128
; bytes, imagem carregada em $DC00 e entrada em $F200 com A=1,
; PEEK(241)=0, DI e SP=$BFE0. O build confere ENTRADA_ROMB=$F200.

TPA_BASE        equ $0100
TPA_TOPO        equ $DBFF
CMD_BASE        equ $DC00       ; COMMAND.COM residente
CMD_TAM_MAX     equ $0980
NUCLEO_BASE     equ $E580       ; padrao; build define o exato
BIOS_BASE       equ $F800
PILHA_SISTEMA   equ $F7E0

; Vetores da pagina zero (estilo CP/M / MSX-DOS 1)
VETOR_WBOOT     equ $0000       ; JP boot quente
VETOR_BDOS      equ $0005       ; JP entrada de chamadas de sistema
FCB_PADRAO      equ $005C
DMA_PADRAO      equ $0080

; Tabela de saltos da BIOS (padrao CP/M, base BIOS_BASE)
BIOS_BOOT       equ BIOS_BASE+0
BIOS_WBOOT      equ BIOS_BASE+3
BIOS_CONST      equ BIOS_BASE+6
BIOS_CONIN      equ BIOS_BASE+9
BIOS_CONOUT     equ BIOS_BASE+12
BIOS_LIST       equ BIOS_BASE+15
BIOS_PUNCH      equ BIOS_BASE+18
BIOS_READER     equ BIOS_BASE+21
BIOS_HOME       equ BIOS_BASE+24
BIOS_SELDSK     equ BIOS_BASE+27
BIOS_SETTRK     equ BIOS_BASE+30
BIOS_SETSEC     equ BIOS_BASE+33
BIOS_SETDMA     equ BIOS_BASE+36
BIOS_READ       equ BIOS_BASE+39
BIOS_WRITE      equ BIOS_BASE+42
BIOS_LISTST     equ BIOS_BASE+45
BIOS_SECTRAN    equ BIOS_BASE+48
; Extensoes MSC-DOS da BIOS
BIOS_INIT       equ BIOS_BASE+51        ; inicializa console/teclado/serial
BIOS_CLS        equ BIOS_BASE+54        ; limpa tela 64x24
BIOS_AUXST      equ BIOS_BASE+57        ; A=$FF se byte serial disponivel
BIOS_TICKS      equ BIOS_BASE+60        ; HL = contador do RST $38

; Tabela de saltos do nucleo (base NUCLEO_BASE)
NUC_FRIO        equ NUCLEO_BASE+0       ; partida fria (pos-boot)
NUC_QUENTE      equ NUCLEO_BASE+3       ; recarrega COMMAND.COM
NUC_BDOS        equ NUCLEO_BASE+6       ; chamadas de sistema (C=funcao)

; Portas
CH376_DADOS     equ $08
CH376_CMD       equ $09
PORTA_BANCO     equ $0A         ; banco flash; D7+D6 = topo em RAM
PORTA_PS2       equ $0B         ; PL48: PS/2 (nao usado nesta versao)
CENT_DADOS      equ $0C         ; PL48: Centronics dados/status
CENT_CTRL       equ $0D         ; PL48: Centronics controle
UART_INDICE     equ $0E         ; PL48: indice do 16550
UART_DADO       equ $0F         ; PL48: registrador do 16550
AY_REG          equ $20         ; AY-3-8910 seleciona registrador
AY_LE           equ $40         ; AY le registrador
AY_ESCREVE      equ $60         ; AY escreve registrador
PORTA_VIDEO     equ $80         ; MC6847 modo + bit0 janela VRAM
VIDEO_RG6       equ $9C         ; A/G=1, GM2..0=111 (RG6 256x192), CSS=0
VIDEO_TEXTO     equ $00         ; modo texto do BASIC (volta)

; Comandos do CH376S (datasheet WCH, ver pesquisa do projeto PL48)
CH_CHECK_EXIST  equ $06
CH_GET_FILE_SIZE equ $0C
CH_SET_USB_MODE equ $15
CH_GET_STATUS   equ $22
CH_RD_DATA      equ $27
CH_WR_REQ_DATA  equ $2D
CH_WR_OFS_DATA  equ $2E
CH_SET_FILE_NAME equ $2F
CH_DISK_CONNECT equ $30
CH_DISK_MOUNT   equ $31
CH_FILE_OPEN    equ $32
CH_FILE_ENUM_GO equ $33
CH_FILE_CREATE  equ $34
CH_FILE_ERASE   equ $35
CH_FILE_CLOSE   equ $36
CH_DIR_INFO_READ equ $37
CH_DIR_INFO_SAVE equ $38
CH_BYTE_LOCATE  equ $39
CH_BYTE_READ    equ $3A
CH_BYTE_RD_GO   equ $3B
CH_BYTE_WRITE   equ $3C
CH_BYTE_WR_GO   equ $3D
CH_DISK_CAPACITY equ $3E
CH_DISK_QUERY   equ $3F
CH_DIR_CREATE   equ $40
CH_SEC_LOCATE   equ $4A
CH_SEC_WRITE    equ $4C

; Status de interrupcao do CH376S
CH_ST_OK        equ $14
CH_ST_CONNECT   equ $15
CH_ST_DISCON    equ $16
CH_ST_READ      equ $1D
CH_ST_WRITE     equ $1E
CH_ST_DIR       equ $41
CH_ST_MISS      equ $42
CH_ST_EXIST     equ $43

; Codigos de erro do MSC-DOS (retorno em A das funcoes estendidas)
ERR_OK          equ 0
ERR_NAO_ACHOU   equ 1
ERR_JA_EXISTE   equ 2
ERR_DIR         equ 3           ; nao e diretorio / nao vazio / e diretorio
ERR_DISCO       equ 4           ; erro do chip/pendrive
ERR_CAMINHO     equ 5           ; caminho ou nome invalido
ERR_SEM_PEN     equ 6           ; sem pendrive / nao montado
ERR_FIM         equ 7           ; fim de enumeracao/arquivo
ERR_CHEIO       equ 8           ; disco/diretorio cheio
ERR_PROTEGIDO   equ 9

; Funcoes estendidas de chamada de sistema (C >= $40), DE = parametro.
; Retorno: A = codigo de erro, HL = valor (quando aplicavel).
F_CWD           equ $40         ; DE=buffer 65: copia diretorio corrente
F_CHDIR         equ $41         ; DE=caminho
F_MKDIR         equ $42         ; DE=caminho
F_RMDIR         equ $43         ; DE=caminho
F_ABRE_LE       equ $44         ; DE=caminho: abre fluxo de leitura
F_LE            equ $45         ; DE=bloco dw buffer,dw max: HL=lidos
F_FECHA         equ $46         ; fecha fluxo (grava se escrita)
F_ABRE_ESCREVE  equ $47         ; DE=caminho: cria/trunca e abre escrita
F_ESCREVE       equ $48         ; DE=bloco dw buffer,dw bytes
F_APAGA         equ $49         ; DE=caminho (sem curingas)
F_RENOMEIA      equ $4A         ; DE=bloco: dw caminho_antigo, dw nome_novo
F_ENUM_1        equ $4B         ; DE=bloco: dw padrao, dw buffer32
F_ENUM_N        equ $4C         ; continua enumeracao p/ mesmo buffer
F_DISCO         equ $4D         ; DE=buffer 9: total, livre, tipo FAT
F_STAT          equ $4E         ; DE=caminho: HL=tamanho baixo, B=atributo
F_LE_AT          equ $4F         ; DE=bloco: dw caminho, dw buf, dw len, dd ofs
F_ESCREVE_AT    equ $50         ; idem, escrita (cria se nao existe)
F_DATA          equ $51         ; DE=bloco 4: hora/data FAT (0,0 = le atual)
F_SETOR         equ $52         ; DE=bloco dw buffer, dd LBA: grava setor
F_VERSAO        equ $53         ; HL = versao (H=maior, L=menor)
F_BASIC         equ $54         ; volta ao BASIC (nao retorna)

VERSAO_MAIOR    equ 1
VERSAO_MENOR    equ 0
