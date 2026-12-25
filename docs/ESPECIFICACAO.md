# MSC-DOS — especificação

Preparado por Marcelo Coelho Silva.

Especificação registrada em 25/12/2026. O MSC-DOS é o MSX-DOS para o
CCE MC-1000: nome definido por Marcelo, com a exigência de aceitar
todos os modos FAT do CH376S e subdiretórios.

## Alvo

- **PL48 no modo de 64 KiB** (jumper JP64): SRAM UM61512 integral
  cobrindo `$0000–$FFFF`, topo `$C000–$FFFF` comutável entre flash da
  ROM B e RAM, boot sempre pela flash.
- **Não roda na PEN1000**: ela tem só os 16 KiB internos de RAM e o
  sistema precisa da RAM integral.
- Console de **64 colunas × 24 linhas** sobre o MC6847, o mesmo do
  MCS-CPM, com quebra automática na coluna 64.
- Impressora Centronics e serial RS-232 da PL48 como dispositivos de
  lista e auxiliar.

## Modos FAT do CH376S

O CH376S traz no próprio firmware o gerenciamento de FAT12, FAT16 e
FAT32. O MSC-DOS aceita **todos os três**, sem o usuário precisar
saber qual está no pendrive: a detecção é do chip.

### O que o chip faz

- FAT12, FAT16 e FAT32, com volumes de até **32 GiB**.
- Abrir, criar, apagar, enumerar e procurar arquivos; criar
  subdiretórios; ler e escrever em subdiretórios de vários níveis,
  por byte ou por setor.
- Nomes longos são suportados pelo firmware do chip.
- Setor físico de **512 bytes** — setor maior é recusado pelo chip.
- Consulta de capacidade e de espaço livre; leitura e escrita de
  setores físicos.
- Na raiz de FAT12/FAT16, menos de **512 arquivos** — limite do
  formato, sinalizado pelo chip quando a raiz enche.

### Limites e o que fica por software no MSC-DOS

- **Nomes 8.3 na interface do sistema.** Embora o chip suporte nomes
  longos, o MSC-DOS trabalha, como o MSX-DOS e o CP/M, com nomes de
  até 8 caracteres e extensão de 3, em maiúsculas. Arquivo com nome
  longo criado no PC aparece pelo nome curto 8.3 correspondente.
  Exibir e criar nomes longos fica fora da primeira versão.
- **Profundidade de subdiretórios:** o chip abre caminho nível a
  nível, sempre a partir da raiz. O MSC-DOS mantém o diretório
  corrente e resolve caminhos relativos por software, abrindo cada
  nível em sequência. Não há limite prático de profundidade além do
  tamanho do caminho que o sistema guarda — especificado em
  **64 caracteres** de caminho completo.
- **Tamanho de arquivo:** limitado pelo formato FAT do volume; no
  FAT32, até 4 GiB por arquivo. Para os programas do MC-1000, o
  limite prático é a memória.
- **Troca de pendrive:** o chip detecta conexão e desconexão. O
  MSC-DOS trata a troca como troca de disco: ao detectar pendrive
  novo, remonta o volume, volta ao diretório raiz e invalida
  arquivos abertos, avisando o usuário. Retirar o pendrive com
  escrita pendente pode corromper o arquivo em escrita, como em
  qualquer sistema FAT.
- **Partições:** o chip trabalha com a partição FAT do pendrive;
  pendrive sem partição FAT12/16/32 reconhecível é recusado com
  mensagem, e o boot cai para o BASIC.
- **Datas e horas** dos arquivos seguem o relógio que o sistema
  tiver; sem relógio de tempo real na máquina, o MSC-DOS grava a
  data que o usuário acertar na sessão ou uma data fixa declarada.

## Subdiretórios

Subdiretório é requisito de primeira classe, mesmo com o núcleo em
estilo MSX-DOS 1: os comandos de navegação seguem o MSX-DOS 2.

- `CD caminho` / `CHDIR caminho` — entra no subdiretório; `CD ..`
  sobe um nível, `CD \` volta à raiz, `CD` sozinho mostra o
  diretório corrente.
- `MD nome` / `MKDIR nome` — cria subdiretório.
- `RD nome` / `RMDIR nome` — apaga subdiretório vazio.
- `DIR [caminho]` — lista o diretório corrente ou o caminho dado,
  com curingas.
- Caminhos com **barra invertida** separando níveis
  (`\JOGOS\MSX\ARQUIVO.COM`), `.` para o diretório corrente e `..`
  para o nível acima. Caminho começando com `\` é absoluto, a partir
  da raiz; sem ela, é relativo ao diretório corrente.
- Todo comando de arquivo aceita caminho completo, não só nome no
  diretório corrente.
- O prompt mostra o diretório corrente, no estilo
  `A:\JOGOS>`.

## Arquivos no pendrive

Na raiz do pendrive, o MSC-DOS procura:

- `MSCDOS.SYS` — o núcleo do sistema, carregado na partida.
- `COMMAND.COM` — o interpretador de comandos, no nome clássico do
  MSX-DOS.

Os nomes não colidem com os do MCS-CPM (`CPM-A.IMG`, `CPM-B.IMG`),
então os dois sistemas convivem no mesmo pendrive. Programas e dados
do usuário ficam em arquivos e subdiretórios comuns do FAT, visíveis
e copiáveis no PC sem ferramenta especial.

## Boot e relação com o MCS-CPM

O fluxo de partida é o compartilhado com o MCS-CPM, já especificado
naquele projeto:

- PL48 em 64 KiB: a partida busca sistema no pendrive mostrando
  mensagem ao usuário; sem pendrive ou sem conteúdo correto, o BASIC
  carrega normalmente. No BASIC, `CALL` tenta de novo. No modo de
  48 KiB não há tentativa.
- **Escolha do sistema:** se o pendrive tiver só o MSC-DOS
  (`MSCDOS.SYS` na raiz), entra o MSC-DOS; se tiver só o MCS-CPM
  (`CPM-A.IMG`), entra o MCS-CPM, como já especificado. Se tiver os
  dois, a partida mostra a escolha na tela — tecla `1` para o
  MCS-CPM, `2` para o MSC-DOS, `CTRL-C` para o BASIC — com tempo de
  espera declarado e um padrão configurável por arquivo de texto na
  raiz (`BOOT.TXT` com `CPM`, `DOS` ou `BASIC`), para quem quiser
  partida direta sem pergunta.
- BIOS, console 64×24, tratador da interrupção periódica e
  dispositivos são compartilhados entre os dois sistemas; muda o
  núcleo e o driver de disco — imagem CP/M num caso, FAT direto no
  outro.

## Compatibilidade

- Chamadas de sistema no estilo BDOS do CP/M e do MSX-DOS 1:
  programas que usam chamadas de sistema e console rodam.
- Programas que escrevem direto no VDP TMS9918 do MSX ou chamam a
  BIOS gráfica do MSX **não rodam** — o MC-1000 tem MC6847 e outra
  organização de vídeo; esses programas continuam sendo conversão,
  como os jogos já convertidos.
- Sem mapper de memória: é um sistema de 64 KiB, no patamar do
  MSX-DOS 1 com comandos de subdiretório do MSX-DOS 2. Recursos do
  MSX-DOS 2 que dependem de mapper ficam fora.

## Mapa de memória

O mesmo esqueleto do MCS-CPM, para compartilhar BIOS e carregador:

- `$0100–$DBFF` — área de programas.
- `$DC00` — interpretador de comandos residente.
- `$E400` — núcleo do sistema.
- `$F200` — BIOS compartilhada, com o buffer de tela de 64×24.
- Faixa reservada do carregador e códigos de motivo do boot nos
  mesmos endereços já especificados no MCS-CPM, incluindo o motivo
  em `PEEK(241)` quando a partida cai para o BASIC.

Os endereços exatos do núcleo se fecham na implementação; o que esta
especificação fixa é o esqueleto comum e a área de programas.

## Estado

Especificação registrada em 25/12/2026. Sistema ainda não
implementado: núcleo, driver FAT sobre o CH376S, comandos de
subdiretório e integração com a ROM B são trabalho futuro, sem
remontagem de ROM nesta etapa e sem binário de terceiros.
