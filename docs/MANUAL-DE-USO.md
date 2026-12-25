# MSC-DOS — manual de uso

Preparado por Marcelo Coelho Silva.

> **Manual da especificação.** O MSC-DOS está especificado, mas ainda
> não implementado. Este manual descreve o uso como ele foi
> especificado em 25/12/2026, para o usuário saber o que esperar e
> para guiar a implementação. Nada aqui afirma funcionamento atual.

## O que é

O MSC-DOS é o sistema operacional estilo MSX-DOS do MC-1000 com a
expansão PL48 no modo de 64 KiB. Ele lê e escreve o pendrive
diretamente no formato FAT — os mesmos arquivos que o PC enxerga,
em FAT12, FAT16 ou FAT32, sem precisar saber qual — e organiza os
arquivos em subdiretórios, como no MSX-DOS 2.

## Partida

1. Com o micro desligado, confira o jumper JP64 da PL48 na posição
   de 64 KiB e encaixe o pendrive com `MSCDOS.SYS` e `COMMAND.COM`
   na raiz.
2. Ligue o MC-1000. A tela mostra a busca do sistema no pendrive.
3. Se o pendrive tiver também o MCS-CPM, a partida pergunta qual
   sistema carregar: tecla `1` para o MCS-CPM, `2` para o MSC-DOS,
   `CTRL-C` para o BASIC. Um arquivo `BOOT.TXT` na raiz com `CPM`,
   `DOS` ou `BASIC` dispensa a pergunta.
4. Sem pendrive, sem os arquivos do sistema ou com conteúdo
   inválido, a tela mostra o motivo e o **BASIC carrega
   normalmente**. Já no BASIC, o comando `CALL` tenta carregar o
   sistema de novo, sem desligar o micro.

No modo de 48 KiB da PL48 não há tentativa de partida: o BASIC entra
direto, como sempre.

## O prompt e os caminhos

O prompt mostra o drive e o diretório corrente:

```text
A:\>
A:\JOGOS>
```

- Nomes de arquivo têm até 8 caracteres e extensão de 3, em
  maiúsculas: `PROGRAMA.COM`, `TEXTO.TXT`. Arquivo com nome longo
  criado no PC aparece pelo nome curto correspondente.
- Caminho completo usa barra invertida: `\JOGOS\MSX\ARQUIVO.COM`.
  Começando com `\`, o caminho parte da raiz; sem ela, parte do
  diretório corrente. `.` é o diretório corrente e `..` é o nível
  acima.
- Curingas: `*` substitui qualquer sequência e `?` um caractere,
  como em `DIR *.COM`.

## Comandos de subdiretório

| Comando | O que faz |
|---|---|
| `CD caminho` | Entra no subdiretório. `CD ..` sobe, `CD \` volta à raiz |
| `CD` | Mostra o diretório corrente |
| `MD nome` | Cria um subdiretório |
| `RD nome` | Apaga um subdiretório vazio |
| `DIR [caminho]` | Lista arquivos e subdiretórios, com curingas |

`CHDIR`, `MKDIR` e `RMDIR` são aceitos como sinônimos de `CD`, `MD`
e `RD`.

## Comandos de arquivo

| Comando | O que faz |
|---|---|
| `DIR [caminho]` | Lista o diretório |
| `TYPE arquivo` | Mostra um arquivo de texto na tela |
| `COPY origem destino` | Copia arquivo, aceitando caminhos |
| `REN antigo novo` | Renomeia arquivo |
| `DEL arquivo` | Apaga arquivo, com curingas |
| `FORMAT` | Formata o pendrive em FAT, apagando tudo — pede confirmação |

Todo comando de arquivo aceita caminho completo:
`COPY \JOGOS\JOGO.COM \BACKUP\` copia entre subdiretórios.

## FAT aceitos e cuidados com o pendrive

- **FAT12, FAT16 e FAT32**, detectados automaticamente, volumes de
  até 32 GiB. Pendrive formatado no PC no formato comum já serve.
- Na raiz de FAT12/FAT16 cabem menos de 512 arquivos; usando
  subdiretórios, esse limite não atrapalha.
- **Não retire o pendrive com escrita em andamento.** Espere o
  comando terminar e o prompt voltar. Retirar no meio pode
  corromper o arquivo em escrita.
- Trocar de pendrive com o sistema rodando é permitido: o MSC-DOS
  detecta a troca, volta ao diretório raiz do pendrive novo e avisa
  na tela. Arquivos abertos do pendrive anterior são invalidados.
- Não troque o jumper JP64 com o micro ligado.

## Volta ao BASIC

O comando `BASIC` encerra o MSC-DOS e reinicia a máquina no BASIC,
como ao ligar. Salve o trabalho antes: o que estiver só na memória
se perde na troca de sistema.

## Solução de problemas

- **Caiu no BASIC na partida:** a tela mostrou o motivo — sem
  pendrive, sem `MSCDOS.SYS`/`COMMAND.COM` na raiz, ou pendrive sem
  partição FAT reconhecível. Corrija e tente de novo com `CALL` no
  BASIC, sem desligar.
- **Arquivo não aparece no `DIR`:** confira o diretório corrente no
  prompt e o nome curto 8.3 — nome longo do PC aparece abreviado.
- **`RD` recusa apagar:** o subdiretório precisa estar vazio.
- **Pendrive não reconhecido:** formate no PC em FAT32 (ou FAT16
  para pendrives pequenos) e copie `MSCDOS.SYS` e `COMMAND.COM`
  para a raiz.
