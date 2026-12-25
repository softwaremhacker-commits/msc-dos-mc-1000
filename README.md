# MSC-DOS

MSX-DOS para o CCE MC-1000 com a expansão PL48 no modo de 64 KiB.

Preparado por Marcelo Coelho Silva.

## O que é

O MSC-DOS é um sistema operacional estilo MSX-DOS 1/CP/M para o
MC-1000 equipado com a PL48. Ele lê e escreve o pendrive diretamente
em FAT12, FAT16 ou FAT32 pelo CH376S, com subdiretórios de primeira
classe, console de 64 colunas × 24 linhas, interpretador de comandos
residente e programas `.COM`/`.BAT`.

Não roda na PEN1000: o sistema precisa da RAM integral do modo de
64 KiB da PL48.

## Estado em 25/12/2026

Implementado localmente e testado em harness Z80/CH376S simulado:

- núcleo FAT com subdiretórios, caminhos relativos/absolutos, `.` e
  `..`, curingas 8.3 e prompt com diretório corrente;
- `COMMAND.COM` residente com `DIR`, `CD`/`CHDIR`, `MD`/`MKDIR`,
  `RD`/`RMDIR`, `TYPE`, `COPY`, `REN`/`RENAME`, `DEL`/`ERASE`, `CLS`,
  `VER`, `DATE`, `HELP`, `BASIC`/`EXIT`, `AUTOEXEC.BAT`, `.BAT` e
  programas `.COM` com FCBs padrão e cauda de comando;
- BIOS/console 64×24, teclado da matriz do MC-1000, Centronics e
  RS-232 da PL48;
- chamadas BDOS estilo CP/M/MSX-DOS 1, FCB sequencial/aleatório e
  funções estendidas `$40–$54`;
- `FORMAT.COM` externo para formatar FAT16 até 2 GiB, com
  confirmação digitada;
- integração com a ROM B fechada em 25/12/2026: `CALL 49783`
  (`$C277`, não 49251), entrada em `$F200` com `A=1`, `PEEK(241)=0`,
  `DI` e `SP=$BFE0`, HIMEM do modo 64 KiB nascendo em `$B7FF`;
- escolha na partida: um só sistema entra direto; com MCS-CPM e
  MSC-DOS, menu `1`/`2`/`CTRL-C` com espera de cerca de 10 s e
  padrão MCS-CPM, ou `BOOT.TXT` com `CPM`, `DOS` ou `BASIC`;
- suíte formal em `testes/testa-sistema.py`: **75/75 conferências
  OK** em imagens FAT12, FAT16 e FAT32 simuladas.

Ainda **não** é uma entrega validada em hardware. A ROM B local nova
tem CRC32 `be08421c` e suítes 1.832/1.832, mas ainda nada foi
publicado. A semântica dos comandos de setor do CH376S e o
comportamento elétrico da PL48 continuam para a rodada de hardware.
Nenhuma ROM foi remontada nesta frente.

## Arquivos do pendrive

Na raiz do pendrive FAT:

- `MSCDOS.SYS` — COMMAND + núcleo + BIOS, cabeçalho de 128 bytes;
- `COMMAND.COM` — interpretador residente;
- `FORMAT.COM` — formatador externo opcional.

Build atual:

| Arquivo | Bytes | CRC32 |
|---|---:|---|
| `pendrive/MSCDOS.SYS` | 9.182 | `639bfc18` |
| `pendrive/COMMAND.COM` | 3.064 | `9d0bcb43` |
| `pendrive/FORMAT.COM` | 862 | `58110e4f` |

Layout gerado: programas em `$0100–$DBFF`, `COMMAND.COM` em `$DC00`,
núcleo em `$E7F8`, entrada da ROM B em `$F200`, BIOS em `$F9F5`, fim
do sistema em `$FF5E`, pilha do sistema em `$FFFE` e 2 bytes de sobra
acima da pilha. O `MSCDOS.SYS` tem tamanho exato de 128 bytes de
cabeçalho mais a imagem carregada em `$DC00`; assinatura, versão 1,
carga, tamanho e soma de 16 bits são validados pela ROM B, com a
soma conferida já com o topo em RAM.

## Como montar e testar

```sh
python3 ferramentas/monta-sistema.py
python3 testes/testa-sistema.py
```

O build usa o montador Z80 próprio do projeto e também valida a
montagem do carregador de boot, sem gerar binário dele. A suíte usa
imagens FAT criadas localmente e o pacote Python `z80` (MIT) apenas
como dependência de teste; ele não entra nos binários do sistema.

## Documentação

- `docs/ESPECIFICACAO.md` — especificação fechada e estado real.
- `docs/MANUAL-DE-USO.md` — manual de uso do estado implementado.
- `docs/ARQUITETURA-E-API.md` — mapa, boot, API, build, testes e
  limitações conhecidas.

## Origem e terceiros

O código do sistema foi escrito para este projeto. O esqueleto de
console/BIOS e o carregador foram adaptados do MCS-CPM, com a origem
declarada nos fontes correspondentes. Nenhum binário de terceiros é
redistribuído nos arquivos do pendrive.
