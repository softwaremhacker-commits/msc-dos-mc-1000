# MSC-DOS — especificação e estado implementado

Preparado por Marcelo Coelho Silva.

Especificação registrada em 25/12/2026 e implementação local feita
na mesma data. O MSC-DOS é o MSX-DOS para o CCE MC-1000, com todos
os modos FAT do CH376S e subdiretórios de primeira classe.

## Alvo

- **PL48 no modo de 64 KiB** (jumper JP64): SRAM integral cobrindo
  `$0000–$FFFF`, topo `$C000–$FFFF` comutável entre flash da ROM B e
  RAM, boot sempre pela flash.
- **Não roda na PEN1000**: ela tem só os 16 KiB internos de RAM e o
  sistema precisa da RAM integral.
- Console de **64 colunas × 24 linhas** sobre o MC6847, com quebra
  automática na coluna 64.
- Impressora Centronics e serial RS-232 da PL48 como dispositivos de
  lista e auxiliar.

## FAT pelo CH376S

O firmware do CH376S gerencia FAT12, FAT16 e FAT32. O MSC-DOS aceita
os três, com volumes de até 32 GiB e setor físico de 512 bytes. Na
raiz de FAT12/FAT16 cabem menos de 512 entradas, limite do formato.

Limites assumidos na interface:

- nomes **8.3 em maiúsculas**; nome longo criado no PC aparece pelo
  alias curto correspondente;
- caminho completo de até **64 caracteres**;
- o chip abre um arquivo por vez e navega subdiretórios nível a
  nível desde a raiz; o núcleo resolve o diretório corrente e os
  caminhos relativos por software;
- troca de pendrive remonta o volume, volta à raiz, invalida o fluxo
  aberto e avisa `PENDRIVE TROCADO.`;
- sem RTC, a data da sessão começa em **25/12/2026, 00:00** e pode
  ser acertada por programa pela função estendida `F_DATA`.

## Subdiretórios e comandos

- `CD caminho` / `CHDIR caminho`; `CD ..`, `CD..`, `CD \` e `CD`
  sozinho mostrando o diretório corrente.
- `MD nome` / `MKDIR nome` cria; `RD nome` / `RMDIR nome` apaga
  somente diretório vazio, nunca a raiz nem o corrente/ancestral.
- `DIR [caminho|padrão]` lista com curingas, tamanho ou `<DIR>`,
  data, total e setores livres.
- Caminhos aceitam `\` e `/`; `.` é o corrente e `..` o nível acima.
  O prompt mostra o corrente, por exemplo `A:\JOGOS>`. Como o teclado
  do MC-1000 não tem barra invertida, `CTRL+/` produz `\`.
- Comandos internos implementados: `DIR`, `CD`/`CHDIR`, `MD`/`MKDIR`,
  `RD`/`RMDIR`, `TYPE`, `COPY`, `REN`/`RENAME`, `DEL`/`ERASE`, `CLS`,
  `VER`, `DATE`, `HELP`, `BASIC`/`EXIT` e `A:` como único drive.
- `COPY` copia um arquivo por vez, aceita destino diretório e
  verifica a origem antes de criar/truncar o destino. Curingas no
  `COPY` não foram implementados nesta versão.
- `DATE` sem argumento mostra a data da sessão. O acerto pelo
  interpretador não foi implementado; programas usam `F_DATA`.
- Nome desconhecido procura `.COM` e depois `.BAT`, com caminho se
  dado. `AUTOEXEC.BAT` da raiz roda na partida fria.

## Arquivos no pendrive

Na raiz:

- `MSCDOS.SYS` — COMMAND + núcleo + BIOS, cabeçalho de 128 bytes e
  tamanho exato de 128 + imagem;
- `COMMAND.COM` — interpretador residente;
- `FORMAT.COM` — formatador externo opcional.

Os nomes não colidem com `CPM-A.IMG` do MCS-CPM, então os dois
sistemas podem conviver no mesmo pendrive.

`FORMAT` pede confirmação digitada `SIM` e formata volume único
FAT16 sem partição até 2 GiB. Acima disso, orienta formatar no PC em
FAT32. A semântica exata dos comandos de setor do CH376S ainda é
ponto de integração a conferir no datasheet/hardware.

## Boot compartilhado com o MCS-CPM

A integração com a ROM B foi fechada em 25/12/2026.
`src/carregador-boot.asm` é a referência local desse contrato,
adaptada do MCS-CPM e completada para os dois sistemas:

- decimal final do `CALL`: **49783** (`$C277`), não 49251;
- modo 48 KiB: partida não tenta; `CALL 49783` mostra erro limpo e
  grava motivo 6;
- modo 64 KiB: mostra busca, monta o pendrive, detecta
  `/MSCDOS.SYS` e `/CPM-A.IMG`, aceita `CTRL-C` antes da virada do
  topo e cai para o BASIC em falha;
- só um sistema presente entra direto;
- os dois presentes: `BOOT.TXT` opcional com `CPM`, `DOS` ou `BASIC`
  decide; sem arquivo válido, menu `1` MCS-CPM, `2` MSC-DOS ou
  `CTRL-C` BASIC com espera de cerca de 10 s e padrão MCS-CPM;
- `MSCDOS.SYS` é validado pelo tamanho exato e pelo cabeçalho de
  128 bytes: assinatura, versão 1, carga `$DC00`, tamanho e soma de
  16 bits conferida já com o topo em RAM;
- entrada do sistema em `$F200` com `A=1` (MSC-DOS; MCS-CPM usa
  `A=0`), `PEEK(241)=0`, interrupções desligadas (`DI`) e
  `SP=$BFE0`;
- HIMEM do BASIC no modo 64 KiB nasce em `$B7FF`, abaixo da faixa
  reservada `$B800–$BFFF`;
- motivos em `PEEK(241)`, como no MCS-CPM: 0 entrou no sistema, 1
  sem pendrive, 2 sem `CPM-A.IMG` ou nenhum sistema, 3 imagem
  inválida, 4 erro de leitura/timeout, 5 cancelado, 6 JP64 fora de
  64 KiB, 7 `BOOT.TXT` pediu BASIC, 8 sem `MSCDOS.SYS`, 9
  `MSCDOS.SYS` inválido.

A ROM B local nova tem CRC32 `be08421c` e suítes 1.832/1.832, ainda
nada publicado. Resta o teste em hardware; em especial, a leitura do
JP64 não pode conflitar com a Centronics em `$0C` na PL48 de E/S.

## Compatibilidade

- Chamadas BDOS estilo CP/M/MSX-DOS 1 em `$0005`, página zero com
  vetores, FCBs padrão em `$005C`/`$006C`, cauda em `$0080` e DMA
  padrão em `$0080`.
- FCB no diretório corrente: abrir, fechar, buscar, apagar, criar,
  renomear, leitura/escrita sequencial e aleatória, tamanho e
  random-from-sequential.
- Funções estendidas `$40–$54` para caminho, fluxo, enumeração,
  disco, posição, data, setor, versão e volta ao BASIC.
- Programas que escrevem direto no VDP TMS9918 do MSX ou chamam a
  BIOS gráfica do MSX não rodam. Sem mapper: sistema de 64 KiB.

## Mapa de memória implementado

O esqueleto inicial previa núcleo em `$E400` e BIOS em `$F200`, mas
COMMAND residente, núcleo FAT com subdiretórios/FCB, BIOS 64×24,
fonte, buffers e pilha não couberam nessa divisão. A especificação
permitia fechar os endereços exatos na implementação; o build gera:

- `$0100–$DBFF` — área de programas;
- `$DC00` — `COMMAND.COM` residente, 3.064 bytes;
- `$E7F8` — núcleo, 4.605 bytes, com a entrada da ROM B em `$F200`;
- `$F9F5` — BIOS, 1.385 bytes;
- `$FF5E` — fim do sistema;
- `$FFFE` — pilha do sistema, com reserva de 160 bytes e 2 bytes de
  sobra acima dela.

O cabeçalho de 128 bytes do `MSCDOS.SYS` segue o formato do MCS-CPM:
assinatura nos bytes 0–7, versão 1 no byte 8, carga `$DC00` nos bytes
9–10, tamanho nos bytes 11–12, soma de 16 bits nos bytes 13–14 e
zeros reservados nos bytes 15–127. A entrada é fixa em `$F200`.

## Estado e limites honestos

Implementado e testado em harness local: **75/75 conferências OK**
em FAT12/FAT16/FAT32 simulados, comandos, API, FCB, FORMAT, troca de
pendrive, falhas de partida e carregador de referência com stubs.

Não testado em hardware real. A integração da ROM B está fechada e a
ROM B local nova (`be08421c`, 1.832/1.832) ainda não foi publicada.
Pendências: teste em PL48/hardware, JP64/Centronics, valores RG6 do
MSC-DOS (`$9C/$9D`) contra os da BIOS do MCS-CPM (`$9F/$9E`),
interrupção periódica/cursor/TICKS no harness, PS/2 não implementado,
comandos de setor do CH376S e tempos reais do chip/teclado/vídeo.
Nenhum binário de terceiros faz parte do sistema.
