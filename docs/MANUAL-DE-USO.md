# MSC-DOS — manual de uso

Preparado por Marcelo Coelho Silva.

Manual do estado implementado localmente em 25/12/2026 e testado em
harness Z80/CH376S simulado. A integração com a ROM B foi fechada na
mesma data; a ROM B local nova ainda não foi publicada e o teste em
PL48/hardware real continua sendo etapa seguinte.

## O que é

O MSC-DOS é o sistema operacional estilo MSX-DOS do MC-1000 com a
expansão PL48 no modo de 64 KiB. Ele lê e escreve o pendrive
diretamente em FAT12, FAT16 ou FAT32 — os mesmos arquivos que o PC
enxerga — e organiza os arquivos em subdiretórios.

Não roda na PEN1000.

## Preparar o pendrive

Formate o pendrive no PC em FAT32, ou FAT16 para volumes pequenos, e
copie para a raiz:

- `MSCDOS.SYS`
- `COMMAND.COM`
- `FORMAT.COM` (opcional, para formatar pelo próprio MSC-DOS)

Se o MCS-CPM também estiver no pendrive, `CPM-A.IMG` pode ficar na
mesma raiz. Um `BOOT.TXT` opcional na raiz, contendo `CPM`, `DOS` ou
`BASIC`, escolhe a partida sem menu.

## Partida

Com a ROM B integrada, o fluxo é:

1. Com o micro desligado, confira o JP64 da PL48 em 64 KiB e encaixe
   o pendrive.
2. Ligue o MC-1000. A tela mostra a busca do sistema.
3. Se houver só MCS-CPM ou só MSC-DOS, ele entra direto.
4. Se houver os dois sem `BOOT.TXT` válido, escolha `1` para
   MCS-CPM, `2` para MSC-DOS ou `CTRL-C` para o BASIC. A espera é de
   cerca de 10 segundos; sem tecla, entra o MCS-CPM.
5. Sem pendrive, sem sistema ou com imagem inválida, a tela mostra o
   motivo e o BASIC carrega normalmente. No BASIC, tente de novo sem
   desligar:

   ```basic
   CALL 49783
   ```

6. No modo de 48 KiB não há tentativa na partida; `CALL 49783` mostra
   que o sistema exige JP64 em 64 KiB e volta ao BASIC.

O decimal final é **49783**, não 49251. No modo 64 KiB, o HIMEM do
BASIC nasce em `$B7FF`, abaixo da faixa reservada `$B800–$BFFF`, para
a tentativa pelo `CALL` preservar programa e variáveis quando falha.
Se der certo, é troca de sistema: salve o programa BASIC antes.

Ao entrar, o MSC-DOS mostra `MSC-DOS 1.0`, executa
`\AUTOEXEC.BAT` se existir e apresenta o prompt. Se o núcleo carregar
mas faltar `COMMAND.COM`, mostra `SEM COMMAND.COM NA RAIZ.` e espera
uma tecla para voltar ao BASIC. Sem pendrive/FAT, mostra
`SEM PENDRIVE/FAT.` com o mesmo retorno.

## Prompt, nomes e caminhos

```text
A:\>
A:\JOGOS>
A:\JOGOS\MSX>
```

- Só existe o drive `A:`.
- Nomes são 8.3 em maiúsculas: `PROGRAMA.COM`, `TEXTO.TXT`. Nome
  longo criado no PC aparece pelo alias curto.
- Caminho absoluto começa com `\`: `\JOGOS\MSX\ARQUIVO.COM`.
- Caminho relativo parte do diretório corrente.
- `.` é o diretório corrente; `..` é o nível acima.
- `/` também é aceito como separador.
- O teclado do MC-1000 não tem barra invertida: use `CTRL+/` para
  digitar `\`.
- Curingas: `*` substitui qualquer sequência e `?` um caractere,
  como em `DIR *.COM`.
- O caminho completo pode ter até 64 caracteres.
- O console mostra maiúsculas; minúsculas digitadas são dobradas.

## Comandos

| Comando | Uso |
|---|---|
| `DIR [caminho\|padrão]` | Lista diretório ou padrão, com tamanho/`<DIR>`, data, total e setores livres |
| `CD [caminho]` | Entra no diretório; sem argumento mostra o corrente |
| `CHDIR [caminho]` | Sinônimo de `CD` |
| `CD ..` ou `CD..` | Sobe um nível |
| `CD \` | Volta à raiz |
| `MD nome` / `MKDIR nome` | Cria subdiretório |
| `RD nome` / `RMDIR nome` | Apaga subdiretório vazio |
| `TYPE arquivo` | Mostra texto até o fim ou `^Z`; `CTRL-C` interrompe |
| `COPY origem destino` | Copia um arquivo; destino pode ser diretório |
| `REN antigo novo` | Renomeia no mesmo diretório |
| `RENAME antigo novo` | Sinônimo de `REN` |
| `DEL padrão` | Apaga arquivos, com curingas; não apaga diretório |
| `ERASE padrão` | Sinônimo de `DEL` |
| `CLS` | Limpa a tela |
| `VER` | Mostra versão e tipo FAT do pendrive |
| `DATE` | Mostra a data da sessão |
| `HELP` | Lista os comandos internos |
| `BASIC` ou `EXIT` | Volta ao BASIC como ao ligar |
| `A:` | Aceito como único drive |
| `A:PROGRAMA` | Executa programa com prefixo de drive |

Exemplos:

```text
DIR
DIR *.TXT
DIR JOGOS\*.TXT
CD JOGOS
TYPE NOTAS.TXT
CD MSX
CD..
COPY \LEIA-ME.TXT \JOGOS\
COPY GRANDE.BIN COPIA.BIN
REN COPIA.BIN NOVO.BIN
DEL *.TMP
MD BACKUP
RD BACKUP
```

Limitações desta versão:

- `COPY` não aceita curingas e copia um arquivo por vez.
- `DATE` só mostra a data; o acerto é feito por programa via API.
  A sessão começa em 25/12/2026, 00:00.
- `RD` recusa diretório não vazio, raiz, diretório corrente e
  ancestral do corrente.

## Programas e arquivos `.BAT`

Digitar um nome sem comando interno procura primeiro `.COM` e depois
`.BAT`, no diretório corrente ou no caminho dado:

```text
OLA ARG1.TXT *.TMP
\JOGOS\XADREZ
TESTE
```

Programa `.COM` carrega em `$0100`, recebe FCBs padrão em `$005C` e
`$006C` e a cauda de argumentos em `$0080` (comprimento no primeiro
byte, texto sem o espaço inicial). Ao retornar com `RET`, volta ao
prompt sem recarregar o `COMMAND.COM`.

Arquivo `.BAT` executa uma linha por vez; linhas começando com `;`
são comentários. `AUTOEXEC.BAT` só é procurado na raiz e só na
partida fria.

Programas que usam chamadas de sistema/console rodam. Programas que
escrevem direto no VDP TMS9918 do MSX ou chamam a BIOS gráfica do
MSX não rodam no MC-1000.

## FORMAT

`FORMAT` é o programa externo `FORMAT.COM`. Ele avisa que apaga
tudo e exige digitar:

```text
SIM
```

Ele formata volume único FAT16 sem partição até 2 GiB e, ao terminar,
orienta copiar `MSCDOS.SYS` e `COMMAND.COM`. Acima de 2 GiB, formate
no PC em FAT32. Não use `FORMAT` em pendrive com dados que precise
guardar.

A estrutura FAT16 gerada foi conferida na simulação e remontada pelo
núcleo no harness. A semântica real dos comandos de setor do CH376S
ainda precisa de conferência em hardware antes de confiar o
formatador a um pendrive importante.

## Troca de pendrive e cuidados

- Não retire o pendrive com escrita em andamento. Espere o prompt.
- Trocar de pendrive com o sistema rodando é tratado como troca de
  disco: na próxima operação o sistema avisa `PENDRIVE TROCADO.`,
  remonta, volta à raiz e invalida arquivos abertos. Repita o comando
  no pendrive novo.
- Não troque o JP64 com o micro ligado.
- Na raiz de FAT12/FAT16 cabem menos de 512 entradas; subdiretórios
  evitam esse limite.

## Volta ao BASIC

`BASIC` ou `EXIT` encerra o MSC-DOS, devolve o topo à flash da ROM B,
volta ao modo de texto e salta para `$C000`, como ao ligar. Salve o
trabalho antes: o que estiver só na memória se perde.

## Solução de problemas

- **Caiu no BASIC na partida:** confira JP64 em 64 KiB, pendrive
  FAT12/16/32 e `MSCDOS.SYS`/`COMMAND.COM` na raiz; tente
  `CALL 49783`. O código do motivo fica em `PEEK(241)`: 1 sem
  pendrive, 2 sem `CPM-A.IMG` ou nenhum sistema, 3 imagem inválida,
  4 erro de leitura, 5 cancelado, 6 JP64 fora de 64 KiB, 7
  `BOOT.TXT` pediu BASIC, 8 sem `MSCDOS.SYS`, 9 `MSCDOS.SYS`
  inválido. Código 8/9 costuma ser arquivo ausente, truncado ou de
  build antigo na raiz: recopie o `MSCDOS.SYS` atual.
- **`SEM COMMAND.COM NA RAIZ.`:** copie o `COMMAND.COM` do mesmo
  build para a raiz e tente de novo.
- **`NAO ENCONTRADO`:** confira diretório corrente, caminho e nome
  curto 8.3.
- **`DIRETORIO INVALIDO` no `RD`:** esvazie o diretório e saia dele
  antes de apagar.
- **`CAMINHO INVALIDO`:** confira drive, tamanho do caminho e
  caracteres do nome 8.3.
- **Arquivo não aparece:** nome longo do PC aparece pelo alias curto;
  confira também se está no diretório certo com `DIR`.
