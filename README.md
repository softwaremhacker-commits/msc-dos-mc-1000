# MSC-DOS

MSX-DOS para o CCE MC-1000 com a expansão PL48 no modo de 64 KiB.

Preparado por Marcelo Coelho Silva.

## O que é

O MSC-DOS é o porte do MSX-DOS para o MC-1000 equipado com a PL48.
Com o jumper JP64 na posição de 64 KiB, a SRAM da placa cobre todo o
espaço de endereços, a partida tenta buscar o sistema no pendrive
mostrando mensagem ao usuário e, se o pendrive ou o conteúdo correto
faltarem, o BASIC carrega normalmente — já no BASIC, um comando
`CALL` tenta de novo, no mesmo fluxo do MCS-CPM.

A diferença para o MCS-CPM é o disco: o MSC-DOS lê e escreve o
pendrive **diretamente no formato FAT**, enxergando os mesmos arquivos
que o PC enxerga, em todos os modos FAT que o CH376S aceita —
FAT12, FAT16 e FAT32 — e com **subdiretórios** como recurso de
primeira classe, com comandos de navegação no estilo do MSX-DOS 2.

## Conteúdo

- `docs/ESPECIFICACAO.md` — especificação fechada do projeto: alvo,
  modos FAT e limites do CH376S, subdiretórios, boot, compatibilidade,
  mapa de memória e arquivos no pendrive.
- `docs/MANUAL-DE-USO.md` — manual de uso inicial, em português.

## Estado

Projeto registrado em 25/12/2026, em fase de especificação. O sistema
ainda não está implementado: núcleo, driver do CH376S e integração com
a ROM B são trabalho futuro, e o teste em hardware depende da PL48 no
modo de 64 KiB. Nenhum binário de terceiros faz parte deste projeto.

## Relação com o MCS-CPM

O MSC-DOS e o MCS-CPM são os dois sistemas da PL48 em modo de 64 KiB
e compartilham BIOS, console de 64 colunas × 24 linhas, boot com
mensagem e fallback ao BASIC e nova tentativa por `CALL`. Quando os
dois estiverem no mesmo pendrive, a partida oferece a escolha do
sistema, como especificado em `docs/ESPECIFICACAO.md`.
