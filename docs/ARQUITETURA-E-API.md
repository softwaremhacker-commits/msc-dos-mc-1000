# MSC-DOS — arquitetura, API, build e testes

Preparado por Marcelo Coelho Silva.

Documento do estado implementado localmente em 25/12/2026. O sistema
foi exercitado em harness Z80/CH376S simulado; hardware real e
integração com a ROM B continuam pendentes.

## Componentes

| Arquivo | Papel |
|---|---|
| `src/nucleo.asm` | Partida, driver CH376S, caminhos, FAT/subdiretórios, BDOS, FCB e funções estendidas |
| `src/command.asm` | `COMMAND.COM` residente, comandos internos, `.COM`, `.BAT` e `AUTOEXEC.BAT` |
| `src/bios.asm` | Console 64×24 RG6, teclado AY, Centronics, RS-232 e tabela BIOS |
| `src/format.asm` | `FORMAT.COM` externo FAT16 |
| `src/carregador-boot.asm` | Carregador compartilhado MSC-DOS/MCS-CPM para banco da flash da ROM B |
| `src/mapa.inc` | Mapa, portas, comandos/status do CH376S e códigos da API |
| `src/fonte.inc` | Fonte 3×7 gerada; não editar à mão |
| `ferramentas/z80asm.py` | Montador Z80 próprio do subconjunto usado |
| `ferramentas/gera-fonte.py` | Gerador da fonte |
| `ferramentas/monta-sistema.py` | Build reproduzível e validação do carregador |
| `testes/mkfat.py` | Criador de imagens FAT12/16/32 de teste |
| `testes/ch376_sim.py` | Simulação do CH376S sobre imagem FAT |
| `testes/harness.py` | MC-1000/PL48 simulado: Z80, VRAM, teclado, CH376S, Centronics e UART |
| `testes/testa-sistema.py` | Suíte formal com placar e código de saída |

Origem: esqueleto de console/BIOS e carregador adaptados do MCS-CPM,
com declaração nos fontes. Nenhum arquivo do MCS-CPM foi editado
nesta frente. Nenhum binário de terceiros entra no sistema. O pacote
Python `z80` (MIT) é só dependência de teste do harness.

## Mapa e cabeçalho

Build atual:

- programas: `$0100–$DBFF`;
- `COMMAND.COM`: `$DC00`, 3.064 bytes, CRC32 `625ebc80`;
- núcleo: `$E7F8`, 4.602 bytes;
- BIOS: `$F9F2`, 1.385 bytes;
- fim do sistema: `$FF5B`;
- pilha do sistema: `$FFFB`, reserva de 160 bytes, sobra de 5 bytes;
- `MSCDOS.SYS`: 6.005 bytes, CRC32 `b7677bd7`;
- `FORMAT.COM`: 862 bytes, CRC32 `58110e4f`;
- carregador montado para conferência: 1.715 bytes, residente de
  173 bytes, sem binário gerado.

O `MSCDOS.SYS` tem cabeçalho de 18 bytes: assinatura `MSCDOS\0\0`,
versão 1, endereço de carga, tamanho da imagem núcleo+BIOS, soma de
16 bits, endereço de entrada e byte reservado. O carregador valida
esses campos e o tamanho exato do arquivo antes de virar o topo para
RAM.

Página zero:

- `$0000`: salto de boot quente;
- `$0005`: salto BDOS;
- `$005C` e `$006C`: FCBs padrão do programa;
- `$0080`: cauda de comando e DMA padrão.

## Portas adotadas

| Porta | Uso |
|---|---|
| `$08` | CH376S dados |
| `$09` | CH376S comando/status |
| `$0A` | Banco da flash; D7+D6 colocam o topo em RAM |
| `$0B` | PS/2 da PL48, não implementado nesta versão |
| `$0C` | Centronics dados/status, D7 = BUSY |
| `$0D` | Centronics controle, D0 afirma `/STROBE` |
| `$0E` | Índice do UART 16550 |
| `$0F` | Registrador do UART 16550, 9600 8N1 |
| `$20/$40/$60` | AY-3-8910 selecionar/ler/escrever registrador |
| `$80` | MC6847 modo + bit 0 da janela de VRAM |

Console: RG6 256×192, célula 4×8, glifo 3×7, 64×24, rolagem no mapa
de bits, cursor por inversão de nibbles, minúsculas dobradas para
maiúsculas, CR/LF/BS/TAB e sequências VT52 `ESC Y`, `ESC H`, `ESC E`,
`ESC K`, `ESC J`, `ESC p/q`. Valores adotados: `$9C` sem janela e
`$9D` com janela. A BIOS do MCS-CPM usa `$9F/$9E`; a integração deve
declarar qual par/paleta prevalece.

Teclado: matriz AY registradores 14/15, SHIFT no bit 6 e CTRL no bit
7. Não há tecla de barra invertida; `CTRL+/` produz `\` e `/` também
separa caminho.

Conflito aberto: documentos do MCS-CPM mencionam JP64/status em
`$0C` bit 1, mas `$0C` é Centronics na PL48 de E/S. O carregador
deixa `PORTA_STATUS`/`BIT_JP64` como `EQU` para a frente de
hardware/ROM B declarar onde o MODE64 é legível.

## CH376S e caminhos

Protocolo usado: `CHECK_EXIST`, `SET_USB_MODE` host com SOF,
`DISK_CONNECT`, `DISK_MOUNT`, `SET_FILE_NAME`, `FILE_OPEN`,
`FILE_ENUM_GO`, `FILE_CREATE`, `FILE_ERASE`, `FILE_CLOSE`,
`DIR_INFO_READ/SAVE`, `WR_OFS_DATA`, `BYTE_LOCATE`, `BYTE_READ/GO`,
`BYTE_WRITE/GO`, `DISK_QUERY`, `DIR_CREATE`, `RD_USB_DATA0`,
`WR_REQ_DATA`, `GET_FILE_SIZE`, `GET_STATUS` e, para o FORMAT,
`SEC_LOCATE`/`SEC_WRITE`.

O chip mantém um arquivo aberto por vez. Por isso:

- cada operação navega da raiz até o pai, nível a nível;
- enumeração usa prefixo do chip e filtro 8.3 completo no núcleo;
- `COPY` relê/regrava em blocos de 4 KiB por posição;
- FCB é sem estado na prática: cada registro abre, posiciona e fecha;
- erro de desconexão remonta, volta à raiz e invalida o fluxo.

## API BDOS

Chamada em `$0005`, `C` = função, `DE` = parâmetro. Funções clássicas
0–40 seguem o estilo CP/M/MSX-DOS 1: console, impressora, auxiliar,
linha, versão, disco, FCB, DMA, usuário e acesso aleatório. A função
12 devolve compatibilidade CP/M 2.2 (`HL=$0022`); a versão MSC-DOS
vem da função estendida `F_VERSAO`.

FCB: `+0` drive, `+1..+11` nome 8.3, `+12` extent, `+15` rc, `+32`
cr, `+33..+35` registro aleatório. Arquivo FCB é sempre no diretório
corrente. Renomear usa novo drive/nome em `FCB+16/+17`.

## API estendida

Retorno principal em `A`: 0 OK, 1 não achou, 2 já existe, 3 erro de
diretório, 4 erro de disco, 5 caminho inválido, 6 sem pendrive, 7
fim, 8 cheio, 9 protegido.

| Código | Nome | Parâmetro/retorno |
|---|---|---|
| `$40` | `F_CWD` | `DE` buffer de 65 bytes |
| `$41` | `F_CHDIR` | `DE` caminho |
| `$42` | `F_MKDIR` | `DE` caminho |
| `$43` | `F_RMDIR` | `DE` caminho |
| `$44` | `F_ABRE_LE` | `DE` caminho; abre fluxo de leitura |
| `$45` | `F_LE` | `DE` bloco `dw buffer, dw máximo`; `HL` lidos |
| `$46` | `F_FECHA` | Fecha fluxo |
| `$47` | `F_ABRE_ESCREVE` | `DE` caminho; cria/trunca |
| `$48` | `F_ESCREVE` | `DE` bloco `dw buffer, dw bytes` |
| `$49` | `F_APAGA` | `DE` caminho sem curingas |
| `$4A` | `F_RENOMEIA` | `DE` bloco com caminho antigo e nome novo |
| `$4B` | `F_ENUM_1` | `DE` bloco `dw padrão, dw buffer32` |
| `$4C` | `F_ENUM_N` | Continua enumeração |
| `$4D` | `F_DISCO` | `DE` buffer de 9 bytes: total, livre, tipo FAT 1/2/3 |
| `$4E` | `F_STAT` | `DE` caminho; `B` atributo, `HL/DE` tamanho |
| `$4F` | `F_LE_AT` | Bloco caminho/buffer/comprimento/deslocamento; `HL` lidos |
| `$50` | `F_ESCREVE_AT` | Idem, escrita; cria se não existe |
| `$51` | `F_DATA` | Bloco de 4 bytes hora/data FAT; zeros leem, valores gravam |
| `$52` | `F_SETOR` | Bloco `dw buffer, dd LBA`; grava setor de 512 bytes |
| `$53` | `F_VERSAO` | `HL=$0100` |
| `$54` | `F_BASIC` | Volta ao BASIC; não retorna |

Data padrão da sessão: 25/12/2026, 00:00, aplicada ao fechar escrita
e ao criar diretório via `DIR_INFO`.

## Carregador de boot

Entradas do módulo em banco da flash: `+0` partida e `+3`
`CALL_SISTEMA`. Estado e buffers ficam em `$B800–$BFFF`; o residente
copiado para `$B800` vira o topo com `OUT $0A`, lê a imagem em blocos
de até 512 bytes, confere a soma e salta para a entrada. Em falha,
restaura o topo e retorna com motivo.

Pontos de integração ainda abertos: `ROMB_PRINT`, `ROMB_TECLA`,
célula real de `PEEK(241)`, vetor/decimal do `CALL`, banco real da
flash, gancho de reset, HIMEM do BASIC em 64 KiB abaixo de `$B800` e
leitura do JP64 sem conflito com Centronics.

## Build e testes

```sh
python3 ferramentas/monta-sistema.py
python3 testes/testa-sistema.py
```

O build calcula o layout iterativamente, gera os três arquivos em
`pendrive/`, grava símbolos apenas em `.tmp/simbolos.txt` e monta o
carregador com endereços de teste não nulos só para validar tamanho e
residente. Nenhum binário do carregador é gerado.

A suíte formal cobre build/cabeçalho, FAT16 comandos, API
BDOS/FCB/estendida, FAT12, FAT32, FORMAT, troca/sem pendrive/sem
`COMMAND.COM`, volta ao BASIC e carregador com stubs. Resultado em
25/12/2026: **74/74 conferências OK**.

Limites da simulação: não imita tempos reais nem todos os casos de
borda do firmware do CH376S; blocos internos simulados são de 64
bytes; a interrupção periódica do 555 não é injetada, portanto cursor
piscante e `TICKS` não foram exercitados. Sucesso no harness não é
teste em hardware.
