#!/usr/bin/env python3
# Suite formal de testes do MSC-DOS em harness local.
# Preparado por Marcelo Coelho Silva.
#
# Executa o sistema montado sobre Z80 emulado, CH376S simulado e
# imagens FAT12/16/32 criadas por testes/mkfat.py. Nao e teste em
# hardware: PL48, CH376S real, ROM B, tempos eletricos, interrupcao
# periodica do 555 (cursor/TICKS) e semantica real dos comandos de
# setor continuam exigindo bancada.
#
# Dependencia de teste: pacote Python "z80" (MIT), procurado em
# .tools/ pelo harness ou no ambiente Python. Ele nao entra nos
# binarios do sistema.
import os
import re
import struct
import subprocess
import sys
import traceback
import zlib

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(RAIZ, "testes"))
sys.path.insert(0, os.path.join(RAIZ, "ferramentas"))

from harness import Maquina, carrega_sistema  # noqa: E402
from mkfat import ImagemFAT  # noqa: E402
import z80asm  # noqa: E402

TMP = os.path.join(RAIZ, ".tmp", "testes")
os.makedirs(TMP, exist_ok=True)


class Placar:
    def __init__(self):
        self.ok = 0
        self.falhas = []

    def confere(self, nome, condicao, detalhe=""):
        if condicao:
            self.ok += 1
            print("OK    %s" % nome)
        else:
            self.falhas.append((nome, detalhe))
            print("FALHA %s%s" % (nome, (" -- " + detalhe) if detalhe else ""))
        return bool(condicao)

    def secao(self, nome, funcao):
        print("\n== %s ==" % nome)
        try:
            funcao(self)
        except Exception:
            detalhe = traceback.format_exc(limit=8)
            self.falhas.append((nome + " (excecao)", detalhe))
            print("FALHA %s (excecao)\n%s" % (nome, detalhe))

    def resumo(self):
        total = self.ok + len(self.falhas)
        print("\nPLACAR: %d/%d conferencias OK, %d falha(s)" %
              (self.ok, total, len(self.falhas)))
        for nome, detalhe in self.falhas:
            print("- %s: %s" % (nome, detalhe[:500]))
        return 1 if self.falhas else 0


def le_pendrive(nome):
    with open(os.path.join(RAIZ, "pendrive", nome), "rb") as f:
        return f.read()


def monta_programa(nome, fonte):
    caminho = os.path.join(TMP, nome + ".asm")
    with open(caminho, "w", encoding="utf-8") as f:
        f.write(fonte)
    asm = z80asm.assemble(caminho)
    return bytes(asm.data)


OLA_FONTE = r"""
        org $0100
        ld hl, $005C
        ld de, $2000
        ld bc, 36
        ldir
        ld hl, $006C
        ld de, $2024
        ld bc, 36
        ldir
        ld hl, $0080
        ld de, $2048
        ld bc, 128
        ldir
        ld de, MSG
        ld c, 9
        call $0005
        ret
MSG:    db "OLA COM", 13, 10, "$"
"""

APIEXT_FONTE = r"""
        org $0100
        ld ix, $3000
        ld c, $53
        call $0005
        call GRAVA_AHL
        ld de, BUF_CWD
        ld c, $40
        call $0005
        ld (ix+0), a
        inc ix
        ld de, P_JOGOS
        ld c, $41
        call $0005
        ld (ix+0), a
        inc ix
        ld de, BUF_CWD2
        ld c, $40
        call $0005
        ld (ix+0), a
        inc ix
        ld de, P_NOVO
        ld c, $42
        call $0005
        ld (ix+0), a
        inc ix
        ld de, P_NOVO
        ld c, $43
        call $0005
        ld (ix+0), a
        inc ix
        ld de, P_NOTAS
        ld c, $4E
        call $0005
        ld (ix+0), a
        ld (ix+1), b
        ld (ix+2), l
        ld (ix+3), h
        ld (ix+4), e
        ld (ix+5), d
        ld bc, 6
        add ix, bc
        ld de, BUF_DISCO
        ld c, $4D
        call $0005
        ld (ix+0), a
        inc ix
        ld de, BLOCO_ENUM
        ld c, $4B
        call $0005
        ld (ix+0), a
        inc ix
        call COPIA_DIRENT
        ld c, $4C
        call $0005
        ld (ix+0), a
        inc ix
        ld de, P_RAIZ
        ld c, $41
        call $0005
        ld (ix+0), a
        inc ix
        ld de, P_API
        ld c, $47
        call $0005
        ld (ix+0), a
        inc ix
        ld de, BLOCO_ESCREVE
        ld c, $48
        call $0005
        ld (ix+0), a
        inc ix
        ld c, $46
        call $0005
        ld (ix+0), a
        inc ix
        ld de, P_API
        ld c, $44
        call $0005
        ld (ix+0), a
        inc ix
        ld de, BLOCO_LE
        ld c, $45
        call $0005
        ld (ix+0), a
        ld (ix+1), l
        ld (ix+2), h
        ld bc, 3
        add ix, bc
        ld c, $46
        call $0005
        ld (ix+0), a
        inc ix
        ld de, BLOCO_LE_AT
        ld c, $4F
        call $0005
        ld (ix+0), a
        ld (ix+1), l
        ld (ix+2), h
        ld bc, 3
        add ix, bc
        ld de, BLOCO_ESCREVE_AT
        ld c, $50
        call $0005
        ld (ix+0), a
        inc ix
        ld de, BLOCO_REN
        ld c, $4A
        call $0005
        ld (ix+0), a
        inc ix
        ld de, P_API2
        ld c, $49
        call $0005
        ld (ix+0), a
        inc ix
        ld de, DATA_ZERO
        ld c, $51
        call $0005
        ld (ix+0), a
        inc ix
        ld de, DATA_NOVA
        ld c, $51
        call $0005
        ld (ix+0), a
        inc ix
        ld de, DATA_ZERO2
        ld c, $51
        call $0005
        ld (ix+0), a
        inc ix
        ld de, DATA_PADRAO
        ld c, $51
        call $0005
        ld (ix+0), a
        inc ix
        ld de, MSG
        ld c, 9
        call $0005
        ret
GRAVA_AHL:
        ld (ix+0), a
        ld (ix+1), l
        ld (ix+2), h
        ld bc, 3
        add ix, bc
        ret
COPIA_DIRENT:
        push ix
        pop de
        ld hl, BUF_DIRENT
        ld bc, 11
        ldir
        push de
        pop ix
        ret
P_JOGOS: db "\JOGOS", 0
P_NOVO: db "NOVO", 0
P_NOTAS: db "\JOGOS\NOTAS.TXT", 0
P_RAIZ: db "\", 0
P_API: db "\API.TXT", 0
P_API2: db "\API2.TXT", 0
N_API2: db "API2.TXT", 0
PADRAO: db "\*.TXT", 0
BLOCO_ENUM: dw PADRAO, BUF_DIRENT
BLOCO_ESCREVE: dw DADOS, 10
BLOCO_LE: dw $3200, 64
BLOCO_LE_AT: dw P_API, $3240, 4, 6, 0
BLOCO_ESCREVE_AT: dw P_API, DADOS2, 4, 6, 0
BLOCO_REN: dw P_API, N_API2
DADOS: db "0123456789"
DADOS2: db "WXYZ"
DATA_ZERO: dw 0, 0
DATA_NOVA: dw $6000, $5D99
DATA_ZERO2: dw 0, 0
DATA_PADRAO: dw 0, $5D99
BUF_CWD: ds 65
BUF_CWD2: ds 65
BUF_DISCO: ds 9
BUF_DIRENT: ds 32
MSG: db "APIEXT OK", 13, 10, "$"
"""

FCB_FONTE = r"""
        org $0100
        ld ix, $3000
        ld hl, $3400
        ld b, 128
        ld a, $41
ENCHE1: ld (hl), a
        inc hl
        inc a
        djnz ENCHE1
        ld hl, $3700
        ld b, 128
        ld a, $61
ENCHE2: ld (hl), a
        inc hl
        inc a
        djnz ENCHE2
        ld de, $3400
        ld c, 26
        call $0005
        ld de, FCB
        ld c, 22
        call $0005
        ld (ix+0), a
        inc ix
        ld de, FCB
        ld c, 21
        call $0005
        ld (ix+0), a
        inc ix
        ld de, FCB
        ld c, 16
        call $0005
        ld (ix+0), a
        inc ix
        ld de, FCB
        ld c, 35
        call $0005
        ld (ix+0), a
        ld a, (FCB+33)
        ld (ix+1), a
        ld a, (FCB+34)
        ld (ix+2), a
        ld a, (FCB+35)
        ld (ix+3), a
        ld bc, 4
        add ix, bc
        ld de, $3600
        ld c, 26
        call $0005
        xor a
        ld (FCB+12), a
        ld (FCB+32), a
        ld de, FCB
        ld c, 15
        call $0005
        ld (ix+0), a
        ld a, (FCB+15)
        ld (ix+1), a
        ld bc, 2
        add ix, bc
        ld de, FCB
        ld c, 20
        call $0005
        ld (ix+0), a
        inc ix
        ld de, FCB
        ld c, 20
        call $0005
        ld (ix+0), a
        inc ix
        xor a
        ld (FCB+33), a
        ld (FCB+34), a
        ld (FCB+35), a
        ld de, FCB
        ld c, 36
        call $0005
        ld a, (FCB+33)
        ld (ix+0), a
        inc ix
        xor a
        ld (FCB+33), a
        ld (FCB+34), a
        ld (FCB+35), a
        ld de, FCB
        ld c, 33
        call $0005
        ld (ix+0), a
        inc ix
        ld de, $3700
        ld c, 26
        call $0005
        ld a, 1
        ld (FCB+33), a
        xor a
        ld (FCB+34), a
        ld (FCB+35), a
        ld de, FCB
        ld c, 34
        call $0005
        ld (ix+0), a
        inc ix
        ld de, FCB
        ld c, 35
        call $0005
        ld a, (FCB+33)
        ld (ix+0), a
        inc ix
        ld de, $3800
        ld c, 26
        call $0005
        ld de, FCBP
        ld c, 17
        call $0005
        ld (ix+0), a
        inc ix
        ld de, FCBP
        ld c, 18
        call $0005
        ld (ix+0), a
        inc ix
        ld de, FCB
        ld c, 23
        call $0005
        ld (ix+0), a
        inc ix
        ld de, FCB2
        ld c, 19
        call $0005
        ld (ix+0), a
        inc ix
        ld de, MSG
        ld c, 9
        call $0005
        ret
FCB: db 0, "FCBTEST TXT"
        ds 4
        db 0, "FCBNOVO TXT"
        ds 4
        db 0, 0, 0, 0
FCB2: db 0, "FCBNOVO TXT"
        ds 24
FCBP: db 0, "FCBTEST TXT"
        ds 24
MSG: db "FCB OK", 13, 10, "$"
"""

CONSOLE_FONTE = r"""
        org $0100
        ld ix, $3000
        ld e, 'X'
        ld c, 2
        call $0005
        ld de, MSG
        ld c, 9
        call $0005
        ld e, 'P'
        ld c, 5
        call $0005
        ld e, 'S'
        ld c, 4
        call $0005
        ld c, 3
        call $0005
        ld (ix+0), a
        inc ix
        ld e, a
        ld c, 2
        call $0005
        ld e, 13
        ld c, 2
        call $0005
        ld e, 10
        ld c, 2
        call $0005
        ld e, $FF
        ld c, 6
        call $0005
        ld (ix+0), a
        inc ix
        ld c, 11
        call $0005
        ld (ix+0), a
        inc ix
        ld c, 12
        call $0005
        ld (ix+0), a
        ld (ix+1), l
        ld (ix+2), h
        ld bc, 3
        add ix, bc
        ld c, 25
        call $0005
        ld (ix+0), a
        inc ix
        ld c, 24
        call $0005
        ld (ix+0), l
        ld (ix+1), h
        ret
MSG: db "CONSOLE$", 13, 10, "$"
"""

OLA = monta_programa("ola", OLA_FONTE)
APIEXT = monta_programa("apiext", APIEXT_FONTE)
FCBPROG = monta_programa("fcbprog", FCB_FONTE)
CONSOLE = monta_programa("console", CONSOLE_FONTE)
GRANDE = bytes((i * 37 + 11) & 0xFF for i in range(9000))


def imagem(tipo, setores, extras=None, sistema=True):
    img = ImagemFAT(tipo, setores)
    if sistema:
        img.arquivo("MSCDOS.SYS", le_pendrive("MSCDOS.SYS"))
        img.arquivo("COMMAND.COM", le_pendrive("COMMAND.COM"))
        img.arquivo("FORMAT.COM", le_pendrive("FORMAT.COM"))
    for caminho, dados in (extras or {}).items():
        img.arquivo(caminho, dados)
    return img.gera()


def ultima_linha(m):
    for linha in range(23, -1, -1):
        texto = "".join(m._celula(linha, coluna) for coluna in range(64))
        texto = texto.rstrip()
        if texto:
            return texto
    return ""


def espera_prompt(m, tentativas=400):
    for _ in range(tentativas):
        if re.match(r"^A:\\.*>$", ultima_linha(m)):
            return True
        m.roda(100000)
    return bool(re.match(r"^A:\\.*>$", ultima_linha(m)))


def espera_texto(m, trecho, tentativas=400):
    for _ in range(tentativas):
        if trecho in m.tela():
            return True
        m.roda(100000)
    return trecho in m.tela()


def comando(m, texto):
    if not espera_prompt(m):
        raise RuntimeError("sem prompt antes de %r; tela:\n%s" %
                           (texto, m.tela()))
    m.digita(texto + "\r", 30000)
    if not espera_prompt(m):
        raise RuntimeError("sem prompt depois de %r; tela:\n%s" %
                           (texto, m.tela()))
    return m.tela()


def saida(tela, texto):
    """Trecho da tela depois do eco do ultimo comando dado."""
    linhas = tela.splitlines()
    for i in range(len(linhas) - 1, -1, -1):
        if linhas[i].endswith(">" + texto):
            return "\n".join(linhas[i + 1:])
    return tela


def boot(img):
    m = Maquina(img)
    carrega_sistema(m)
    if not espera_prompt(m):
        raise RuntimeError("boot nao chegou ao prompt; tela:\n%s" % m.tela())
    return m


def extras_base():
    return {
        "LEIA-ME.TXT": b"OLA DO MSC-DOS\r\nSEGUNDA LINHA\r\n\x1a",
        "JOGOS/XADREZ.COM": OLA,
        "JOGOS/NOTAS.TXT": b"NOTAS DOS JOGOS\r\n",
        "JOGOS/MSX/PROFUNDO.TXT": b"FUNDO DO DIRETORIO\r\n",
        "A1.TMP": b"um",
        "A2.TMP": b"dois",
        "GRANDE.BIN": GRANDE,
        "OLA.COM": OLA,
        "APIEXT.COM": APIEXT,
        "FCBPROG.COM": FCBPROG,
        "CONSOLE.COM": CONSOLE,
        "TESTE.BAT": b"TYPE LEIA-ME.TXT\r\nVER\r\n",
        "AUTOEXEC.BAT": b"VER\r\n",
    }


def teste_build(p):
    r = subprocess.run(
        [sys.executable, os.path.join(RAIZ, "ferramentas",
                                      "monta-sistema.py")],
        cwd=RAIZ, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, timeout=180)
    print(r.stdout.rstrip())
    p.confere("build reproduzivel termina sem erro", r.returncode == 0)
    sys_dados = le_pendrive("MSCDOS.SYS")
    cmd = le_pendrive("COMMAND.COM")
    fmt = le_pendrive("FORMAT.COM")
    carga, tamanho, soma = struct.unpack_from("<HHH", sys_dados, 9)
    imagem_sys = sys_dados[128:]
    p.confere("MSCDOS.SYS assinatura/versao",
              sys_dados[:8] == b"MSCDOS\x00\x00" and sys_dados[8] == 1)
    p.confere("MSCDOS.SYS cabecalho ROM B fecha com imagem",
              len(sys_dados) == 128 + tamanho and
              len(imagem_sys) == tamanho and
              (sum(imagem_sys) & 0xFFFF) == soma and
              carga == 0xDC00 and carga + tamanho <= 0x10000 and
              sys_dados[15:128] == bytes(113) and
              imagem_sys[0xF200 - carga:0xF200 - carga + 1] == b"\xC3",
              "carga=%04X tamanho=%d entrada=F200" % (carga, tamanho))
    p.confere("COMMAND.COM assinatura", cmd[3:10] == b"MSC-CMD")
    p.confere("FORMAT.COM assinatura", fmt[3:10] == b"MSC-FMT")
    p.confere("pendrive sem simbolos.txt",
              not os.path.exists(os.path.join(RAIZ, "pendrive",
                                              "simbolos.txt")))
    print("CRC32 MSCDOS.SYS %08x COMMAND.COM %08x FORMAT.COM %08x" %
          (zlib.crc32(sys_dados), zlib.crc32(cmd), zlib.crc32(fmt)))


def teste_fat16_comandos(p):
    m = boot(imagem(16, 32768, extras_base()))
    tela = m.tela()
    p.confere("FAT16 boot + AUTOEXEC.BAT", "PENDRIVE FAT16" in tela and
              ultima_linha(m) == "A:\\>", tela)
    tela = comando(m, "DIR")
    p.confere("DIR raiz", "LEIA-ME" in tela and "JOGOS" in tela and
              "<DIR>" in tela and "25/12/2026" in tela, tela)
    tela = comando(m, "DIR *.TXT")
    trecho = saida(tela, "DIR *.TXT")
    p.confere("DIR curinga", "LEIA-ME" in trecho and
              "GRANDE" not in trecho, tela)
    tela = comando(m, "DIR JOGOS\\*.TXT")
    p.confere("DIR caminho+curinga", "NOTAS" in tela, tela)
    tela = comando(m, "DIR /JOGOS")
    p.confere("DIR barra normal", "NOTAS" in tela and "XADREZ" in tela, tela)
    comando(m, "CD JOGOS")
    p.confere("CD prompt", ultima_linha(m) == "A:\\JOGOS>", ultima_linha(m))
    comando(m, "CD MSX")
    tela = comando(m, "TYPE PROFUNDO.TXT")
    p.confere("subdiretorio aninhado + TYPE",
              "FUNDO DO DIRETORIO" in tela and
              ultima_linha(m) == "A:\\JOGOS\\MSX>", tela)
    comando(m, "CD..")
    comando(m, "CD..")
    p.confere("CD.. duas vezes", ultima_linha(m) == "A:\\>", ultima_linha(m))
    comando(m, "CD /JOGOS")
    comando(m, "CHDIR ..")
    comando(m, "CD \\")
    p.confere("CHDIR e CD raiz", ultima_linha(m) == "A:\\>", ultima_linha(m))
    comando(m, "MD TESTE")
    comando(m, "CD TESTE")
    tela = comando(m, "DIR")
    p.confere("MD/CD diretorio vazio",
              "LEIA-ME" not in saida(tela, "DIR") and
              ultima_linha(m) == "A:\\TESTE>", tela)
    comando(m, "CD..")
    tela = comando(m, "COPY LEIA-ME.TXT TESTE\\")
    p.confere("COPY para diretorio", "1 ARQUIVO COPIADO" in tela, tela)
    tela = comando(m, "DIR TESTE")
    p.confere("DIR do destino da copia", "LEIA-ME" in tela, tela)
    tela = comando(m, "RD TESTE")
    p.confere("RD recusa nao vazio", "DIRETORIO INVALIDO" in tela, tela)
    comando(m, "DEL TESTE\\LEIA-ME.TXT")
    comando(m, "RD TESTE")
    comando(m, "MKDIR OUTRO")
    comando(m, "RMDIR OUTRO")
    tela = comando(m, "TYPE LEIA-ME.TXT")
    p.confere("TYPE para em ^Z", "OLA DO MSC-DOS" in tela and
              "SEGUNDA LINHA" in tela, tela)
    tela = comando(m, "COPY LEIA-ME.TXT COPIA.TXT")
    p.confere("COPY arquivo", "1 ARQUIVO COPIADO" in tela, tela)
    comando(m, "REN COPIA.TXT NOVO.TXT")
    comando(m, "RENAME NOVO.TXT COPIA.TXT")
    tela = comando(m, "DIR COPIA.TXT")
    p.confere("REN/RENAME", "COPIA" in tela, tela)
    comando(m, "DEL COPIA.TXT")
    comando(m, "COPY LEIA-ME.TXT COPIA.TXT")
    comando(m, "ERASE COPIA.TXT")
    tela = comando(m, "DIR COPIA.TXT")
    p.confere("DEL/ERASE", "COPIA" not in saida(tela, "DIR COPIA.TXT"),
              tela)
    tela = comando(m, "COPY GRANDE.BIN GRANDE2.BIN")
    tela2 = comando(m, "DIR GRANDE*.BIN")
    p.confere("COPY maior que cluster e buffer de 4 KiB",
              "1 ARQUIVO COPIADO" in tela and tela2.count("9000") >= 2,
              tela + "\n" + tela2)
    tela = comando(m, "DEL *.TMP")
    p.confere("DEL curinga", "2 APAGADO(S)" in tela, tela)
    tela = comando(m, "VER")
    p.confere("VER FAT16", "MSC-DOS 1.0" in tela and
              "PENDRIVE FAT16" in tela, tela)
    tela = comando(m, "DATE")
    p.confere("DATE sessao", "25/12/2026" in tela, tela)
    tela = comando(m, "HELP")
    p.confere("HELP", "DIR CD MD RD TYPE COPY REN DEL" in tela, tela)
    comando(m, "A:")
    tela = comando(m, "A:OLA")
    p.confere("A: e A:PROG", "OLA COM" in tela, tela)
    tela = comando(m, "OLA ARG1.TXT *.TMP")
    fcb1 = m.le(0x2000, 36)
    fcb2 = m.le(0x2024, 36)
    cauda = m.le(0x2048, 128)
    p.confere("programa .COM com argumentos", "OLA COM" in tela, tela)
    p.confere("FCB1 do programa", fcb1[0] == 0 and
              fcb1[1:12] == b"ARG1    TXT", repr(fcb1[:16]))
    p.confere("FCB2 curinga do programa", fcb2[1:12] == b"????????TMP",
              repr(fcb2[:16]))
    p.confere("cauda de comando $0080",
              cauda[0] == len("ARG1.TXT *.TMP") and
              cauda[1:1 + cauda[0]] == b"ARG1.TXT *.TMP",
              repr(cauda[:32]))
    tela = comando(m, "TESTE")
    p.confere("arquivo .BAT", "OLA DO MSC-DOS" in tela and
              "PENDRIVE FAT16" in tela, tela)
    tela = comando(m, "CLS")
    p.confere("CLS deixa prompt", tela.strip() == "A:\\>", repr(tela))


def teste_api(p):
    m = boot(imagem(16, 32768, extras_base()))
    tela = comando(m, "APIEXT")
    r = m.le(0x3000, 80)
    # Sequencia gravada pelo programa; nomes/buffers conferidos abaixo.
    esperado = bytes([
        0, 0, 1,          # versao: A=0 L=0 H=1
        0,                # cwd raiz
        0,                # chdir jogos
        0,                # cwd jogos
        0,                # mkdir
        0,                # rmdir
        0, 0x20, 17, 0, 0, 0,  # stat notas (17 bytes)
        0,                # disco
        0,                # enum 1
    ])
    p.confere("API estendida inicio", "APIEXT OK" in tela and
              r[:len(esperado)] == esperado,
              "tela=%s r=%s" % (tela, r[:40].hex()))
    nomes = []
    pos = len(esperado)
    nomes.append(r[pos:pos + 11])
    pos += 11
    p.confere("F_ENUM primeiro *.TXT",
              nomes[0] == b"LEIA-ME TXT" and r[pos] == 7,
              "nomes=%r r=%s" % (nomes, r[:60].hex()))
    pos += 1
    esperado_resto = bytes([
        0,                # chdir raiz
        0, 0, 0,          # abre escreve, escreve, fecha
        0, 0, 10, 0, 0,   # abre le, le A/HL, fecha
        0, 4, 0,          # le_at
        0,                # escreve_at
        0,                # renomeia
        0,                # apaga
        0, 0, 0, 0,       # data le/grava/le/restaura
    ])
    resto = r[pos:pos + len(esperado_resto)]
    p.confere("API estendida arquivo/data", resto == esperado_resto,
              "nomes=%r resto=%s" % (nomes, resto.hex()))
    simbolos = z80asm.assemble(os.path.join(TMP, "apiext.asm")).symbols
    cwd_raiz = m.le(simbolos["BUF_CWD"], 8)
    cwd_jogos = m.le(simbolos["BUF_CWD2"], 8)
    disco = m.le(simbolos["BUF_DISCO"], 9)
    p.confere("F_CWD raiz/jogos",
              cwd_raiz[:2] == b"\\\x00" and
              cwd_jogos[:7] == b"\\JOGOS\x00",
              "raiz=%r jogos=%r" % (cwd_raiz, cwd_jogos))
    p.confere("F_DISCO total/livre/tipo FAT16",
              struct.unpack_from("<I", disco, 0)[0] == 32768 and
              struct.unpack_from("<I", disco, 4)[0] > 0 and
              disco[8] == 2,
              disco.hex())
    p.confere("F_LE conteudo", m.le(0x3200, 10) == b"0123456789",
              repr(m.le(0x3200, 16)))
    p.confere("F_LE_AT conteudo", m.le(0x3240, 4) == b"6789",
              repr(m.le(0x3240, 8)))

    tela = comando(m, "FCBPROG")
    r = m.le(0x3000, 32)
    esperado_fcb = bytes([
        0, 0, 0,          # cria, escreve seq, fecha
        0, 1, 0, 0,       # tamanho: A, r0,r1,r2 = 1 registro
        0, 1,             # abre, rc=1
        0, 1,             # le seq, EOF
        1,                # rand-from-seq apos EOF: cr=1
        0,                # le random r0
        0,                # escreve random r1
        2,                # tamanho r0=2 registros
        0, 0xFF,          # busca 1, busca N fim
        0, 0,             # renomeia, apaga
    ])
    p.confere("FCB criar/ler/escrever/buscar/renomear/apagar",
              "FCB OK" in tela and r[:len(esperado_fcb)] == esperado_fcb,
              "tela=%s r=%s" % (tela, r[:24].hex()))
    p.confere("FCB leitura sequencial conteudo",
              m.le(0x3600, 8) == bytes(range(0x41, 0x49)),
              repr(m.le(0x3600, 16)))

    m.uart_rx.extend(b"Z")
    tela = comando(m, "CONSOLE")
    r = m.le(0x3000, 16)
    p.confere("BDOS console/lista/auxiliar",
              "XCONSOLE" in tela and r[:9] == bytes(
                  [ord("Z"), 0, 0, 0x22, 0x22, 0, 0, 1, 0]),
              "tela=%s r=%s cent=%r uart=%r" %
              (tela, r[:12].hex(), bytes(m.centronics), bytes(m.uart_tx)))
    p.confere("Centronics registrou byte", bytes(m.centronics) == b"P",
              repr(bytes(m.centronics)))
    p.confere("UART TX registrou byte", bytes(m.uart_tx) == b"S",
              repr(bytes(m.uart_tx)))


def teste_fat12_32(p):
    for tipo, setores, rotulo in ((12, 2880, "FAT12"),
                                  (32, 68000, "FAT32")):
        extras = {
            "LEIA-ME.TXT": b"OLA %s\r\n" % rotulo.encode(),
            "JOGOS/NOTAS.TXT": b"NOTAS %s\r\n" % rotulo.encode(),
            "JOGOS/MSX/PROFUNDO.TXT": b"FUNDO %s\r\n" % rotulo.encode(),
            "GRANDE.BIN": GRANDE,
        }
        m = boot(imagem(tipo, setores, extras))
        tela = comando(m, "VER")
        ok = ("PENDRIVE " + rotulo) in saida(tela, "VER")
        tela = comando(m, "DIR")
        trecho = saida(tela, "DIR")
        ok = ok and "LEIA-ME" in trecho and "JOGOS" in trecho
        comando(m, "CD JOGOS\\MSX")
        tela = comando(m, "TYPE PROFUNDO.TXT")
        ok = ok and ("FUNDO " + rotulo) in saida(tela, "TYPE PROFUNDO.TXT")
        comando(m, "CD \\")
        comando(m, "MD TESTE")
        comando(m, "RD TESTE")
        tela = comando(m, "COPY GRANDE.BIN G2.BIN")
        ok = ok and "1 ARQUIVO COPIADO" in saida(tela, "COPY GRANDE.BIN G2.BIN")
        tela = comando(m, "DIR G2.BIN")
        ok = ok and "9000" in saida(tela, "DIR G2.BIN")
        comando(m, "DEL G2.BIN")
        tela = comando(m, "DIR G2.BIN")
        ok = ok and "G2" not in saida(tela, "DIR G2.BIN")
        p.confere("%s boot/DIR/CD/TYPE/MD/RD/COPY/DEL" % rotulo, ok, tela)


def teste_format(p):
    m = boot(imagem(16, 32768, {"LEIA-ME.TXT": b"apagar"}))
    m.digita("FORMAT\r", 30000)
    ok = espera_texto(m, "DIGITE SIM")
    tela = m.tela()
    p.confere("FORMAT pede confirmacao", ok and
              "FORMATAR APAGA TUDO" in tela, tela)
    m.roda(500000)
    m.digita("SIM\r", 20000)
    ok = espera_prompt(m, 800)
    tela = m.tela()
    p.confere("FORMAT termina e volta ao prompt",
              ok and "FORMATADO EM FAT16" in tela, tela)
    img = m.ch376.img_original
    p.confere("FORMAT imagem tem assinatura/BPB FAT16",
              img[510:512] == b"\x55\xaa" and
              struct.unpack_from("<H", img, 11)[0] == 512 and
              img[82:90] != b"FAT32   " and img[54:62].startswith(b"FAT16"),
              repr(img[54:62]))
    # O nucleo monta a imagem formatada: sem COMMAND.COM, a mensagem
    # esperada prova montagem FAT e raiz vazia legivel.
    m2 = Maquina(img)
    carrega_sistema(m2)
    ok = espera_texto(m2, "SEM COMMAND.COM")
    p.confere("imagem formatada remonta no nucleo", ok, m2.tela())


def teste_troca_e_falhas(p):
    m = boot(imagem(16, 32768, extras_base()))
    comando(m, "CD JOGOS")
    nova = imagem(16, 32768, {"NOVO.TXT": b"novo pendrive\r\n"})
    m.ch376.troca_pendrive(nova)
    tela = comando(m, "DIR")
    p.confere("troca de pendrive avisa e volta a raiz",
              "PENDRIVE TROCADO" in tela and ultima_linha(m) == "A:\\>",
              tela)
    tela = comando(m, "DIR")
    p.confere("pendrive novo lista apos troca", "NOVO" in tela, tela)

    m = Maquina(None)
    carrega_sistema(m)
    ok = espera_texto(m, "SEM PENDRIVE/FAT")
    tela = m.tela()
    m.digita("A", 30000)
    m.roda(200000)
    p.confere("sem pendrive cai para BASIC apos tecla",
              ok and m.saiu_basic and m.banco == 0, tela)

    img = ImagemFAT(16, 32768)
    img.arquivo("MSCDOS.SYS", le_pendrive("MSCDOS.SYS"))
    m = Maquina(img.gera())
    carrega_sistema(m)
    ok = espera_texto(m, "SEM COMMAND.COM")
    tela = m.tela()
    m.digita("A", 30000)
    m.roda(200000)
    p.confere("sem COMMAND.COM cai para BASIC apos tecla",
              ok and m.saiu_basic and m.banco == 0, tela)

    m = boot(imagem(16, 32768, extras_base()))
    m.digita("BASIC\r", 30000)
    for _ in range(50):
        if m.saiu_basic:
            break
        m.roda(100000)
    p.confere("BASIC volta ao topo em flash $C000",
              m.saiu_basic and m.banco == 0 and m.modo_video == 0,
              "pc=%04X banco=%02X video=%02X" %
              (m.m.pc, m.banco, m.modo_video))


# ---- Carregador de boot com stubs de integracao ----------------------

STUB_FONTE = r"""
        org $4000
; ROMB_PRINT em $4000: HL = string terminada em 0; anexa em $5000.
        push af
        push bc
        push de
        push hl
        ld de, ($4204)
PRINT1: ld a, (hl)
        or a
        jr z, PRINT_FIM
        ld (de), a
        inc hl
        inc de
        jr PRINT1
PRINT_FIM:
        xor a
        ld (de), a
        ld ($4204), de
        pop hl
        pop de
        pop bc
        pop af
        ret
        ds $4100-$
; ROMB_TECLA em $4100: fila de um byte em $4200. Se $4202=1, a
; primeira chamada devolve 0 (a tecla e do menu, nao da montagem).
        push bc
        push hl
        ld a, ($4202)
        or a
        jr z, TECLA_ENTREGA
        xor a
        ld ($4202), a
        jr TECLA_RET
TECLA_ENTREGA:
        ld a, ($4200)
        ld b, a
        xor a
        ld ($4200), a
        ld a, b
TECLA_RET:
        pop hl
        pop bc
        ret
"""


class MaquinaBoot(Maquina):
    def __init__(self, img=None, jp64=True):
        self.jp64 = jp64
        super().__init__(img)

    def _le_porta(self, porta):
        if (porta & 0xFF) == 0x0C:
            return 0x02 if self.jp64 else 0x00
        return super()._le_porta(porta)


def roda_livre(m, ticks):
    restante = ticks
    while restante > 0:
        m.m.ticks_to_stop = min(restante, 100000)
        m.m.run()
        restante -= 100000


def prepara_boot(img, jp64=True, tecla=0, tecla_no_menu=False):
    m = MaquinaBoot(img, jp64=jp64)
    m.m.clear_breakpoint(0xC000)  # aqui $C000 e o proprio carregador
    asm = z80asm.assemble(
        os.path.join(RAIZ, "src", "carregador-boot.asm"),
        {"ROMB_PRINT": 0x4000, "ROMB_TECLA": 0x4100})
    m.carrega(0xC000, asm.data)
    caminho = os.path.join(TMP, "boot-stubs.asm")
    with open(caminho, "w", encoding="utf-8") as f:
        f.write(STUB_FONTE)
    stubs = z80asm.assemble(caminho)
    m.carrega(0x4000, stubs.data)
    m.carrega(0x4300, b"\xC3\x00\x43")      # retorno: JP $
    m.carrega(0x4200, bytes([tecla, 0, 1 if tecla_no_menu else 0, 0]))
    m.carrega(0x4204, struct.pack("<H", 0x5000))
    m.carrega(0x5000, b"\x00")
    m.carrega(0x00F1, b"\xEE")              # PEEK(241) sentinela
    m.m.sp = 0xB7F0
    m.m.set_memory_block(0xB7F0, struct.pack("<H", 0x4300))
    return m


def roda_boot(m, entrada=0xC000, maximo=300):
    m.m.pc = entrada
    for _ in range(maximo):
        if m.m.pc == 0x4300:
            return "retornou"
        if re.match(r"^A:\\.*>$", ultima_linha(m)):
            return "prompt"
        if m.le(0x4400, 1) == b"\xA5":
            return "cpm"
        if "SEM COMMAND.COM" in m.tela():
            return "sem-command"
        roda_livre(m, 100000)
    if m.m.pc == 0x4300:
        return "retornou"
    if re.match(r"^A:\\.*>$", ultima_linha(m)):
        return "prompt"
    if m.le(0x4400, 1) == b"\xA5":
        return "cpm"
    return "timeout pc=%04X" % m.m.pc


def texto_boot(m):
    dados = m.le(0x5000, 1024)
    return dados.split(b"\x00")[0].decode("ascii", "replace")


def imagem_cpm():
    payload = bytearray(0x2400)
    # Entrada $F200 = deslocamento $1600 da imagem carregada em $DC00.
    payload[0x1600:0x1606] = b"\x3E\xA5\x32\x00\x44\xC3\x00\x16"[:6]
    payload[0x1600:0x1608] = bytes([0x3E, 0xA5, 0x32, 0x00, 0x44,
                                    0xC3, 0x05, 0xF2])
    soma = sum(payload) & 0xFFFF
    cab = bytearray(128)
    cab[0:8] = b"MCS-CPM\x00"
    cab[8] = 1
    struct.pack_into("<H", cab, 9, 0xDC00)
    struct.pack_into("<H", cab, 11, 0x2400)
    struct.pack_into("<H", cab, 13, soma)
    dados = bytes(cab) + bytes(payload)
    return dados + bytes(4 * 1024 * 1024 - len(dados))


def teste_carregador(p):
    dos = {"MSCDOS.SYS": le_pendrive("MSCDOS.SYS"),
           "COMMAND.COM": le_pendrive("COMMAND.COM")}
    cpm = {"CPM-A.IMG": imagem_cpm()}

    m = prepara_boot(imagem(16, 32768, dos, sistema=False))
    r = roda_boot(m)
    p.confere("boot so MSC-DOS chega ao prompt",
              r == "prompt" and m.le(0x00F1, 1) == b"\x00" and
              "CARREGANDO MSC-DOS" in texto_boot(m),
              r + " " + texto_boot(m))

    m = prepara_boot(imagem(16, 32768, cpm, sistema=False))
    r = roda_boot(m)
    p.confere("boot so MCS-CPM entra na imagem",
              r == "cpm" and "CARREGANDO MCS-CPM" in texto_boot(m),
              r + " " + texto_boot(m))

    ambos = dict(dos)
    ambos.update(cpm)
    for tecla, esperado, nome in ((ord("1"), "cpm", "menu tecla 1"),
                                  (ord("2"), "prompt", "menu tecla 2")):
        m = prepara_boot(imagem(16, 32768, ambos, sistema=False),
                         tecla=tecla, tecla_no_menu=True)
        r = roda_boot(m)
        p.confere("boot ambos " + nome, r == esperado,
                  r + " " + texto_boot(m))

    m = prepara_boot(imagem(16, 32768, ambos, sistema=False),
                     tecla=3, tecla_no_menu=True)
    r = roda_boot(m)
    p.confere("boot ambos CTRL-C volta ao BASIC",
              r == "retornou" and m.le(0x00F1, 1) == b"\x05",
              r + " motivo=%r %s" % (m.le(0x00F1, 1), texto_boot(m)))

    for boot_txt, esperado, motivo, nome in (
            (b"dos\r\n", "prompt", None, "BOOT.TXT dos"),
            (b" CPM ", "cpm", None, "BOOT.TXT CPM"),
            (b"BASIC", "retornou", 7, "BOOT.TXT BASIC"),
            (b"lixo", "prompt", None, "BOOT.TXT invalido com so DOS")):
        extras = dict(dos if "invalido" in nome else ambos)
        extras["BOOT.TXT"] = boot_txt
        m = prepara_boot(imagem(16, 32768, extras, sistema=False))
        r = roda_boot(m)
        ok = r == esperado
        if motivo is not None:
            ok = ok and m.le(0x00F1, 1) == bytes([motivo])
        p.confere(nome, ok, r + " " + texto_boot(m))

    m = prepara_boot(None, tecla=3)
    r = roda_boot(m)
    p.confere("boot sem pendrive CTRL-C cancela",
              r == "retornou" and m.le(0x00F1, 1) == b"\x05",
              r + " " + texto_boot(m))

    m = prepara_boot(imagem(16, 32768, {"LEIA-ME.TXT": b"x"},
                            sistema=False))
    r = roda_boot(m)
    p.confere("boot sem sistema motivo 2",
              r == "retornou" and m.le(0x00F1, 1) == b"\x02",
              r + " " + texto_boot(m))

    invalido = bytearray(le_pendrive("MSCDOS.SYS"))
    invalido[200] ^= 0xFF
    m = prepara_boot(imagem(16, 32768,
                            {"MSCDOS.SYS": bytes(invalido),
                             "COMMAND.COM": le_pendrive("COMMAND.COM")},
                            sistema=False))
    r = roda_boot(m)
    p.confere("boot MSCDOS.SYS soma invalida motivo 9",
              r == "retornou" and m.le(0x00F1, 1) == b"\x09" and
              m.banco == 0,
              r + " banco=%02X %s" % (m.banco, texto_boot(m)))

    m = prepara_boot(imagem(16, 32768,
                            {"MSCDOS.SYS": le_pendrive("MSCDOS.SYS")},
                            sistema=False))
    r = roda_boot(m)
    p.confere("boot sem COMMAND.COM entra e o sistema avisa",
              r == "sem-command",
              r + " " + m.tela())

    m = prepara_boot(imagem(16, 32768,
                            {"CPM-A.IMG": imagem_cpm(),
                             "BOOT.TXT": b"DOS"},
                            sistema=False))
    r = roda_boot(m)
    p.confere("BOOT.TXT DOS sem MSCDOS.SYS motivo 8",
              r == "retornou" and m.le(0x00F1, 1) == b"\x08",
              r + " " + texto_boot(m))

    m = prepara_boot(imagem(16, 32768, dos, sistema=False), jp64=False)
    r = roda_boot(m, entrada=0xC000)
    p.confere("partida 48 KiB nao tenta",
              r == "retornou" and texto_boot(m) == "" and
              m.le(0x00F1, 1) == b"\xEE",
              r + " " + texto_boot(m))

    m = prepara_boot(imagem(16, 32768, dos, sistema=False), jp64=False)
    m.carrega(0x6000, b"PROGRAMA")
    r = roda_boot(m, entrada=0xC003)
    p.confere("CALL 48 KiB erro limpo motivo 6",
              r == "retornou" and m.le(0x00F1, 1) == b"\x06" and
              m.le(0x6000, 8) == b"PROGRAMA",
              r + " " + texto_boot(m))

    m = prepara_boot(imagem(16, 32768, {"LEIA-ME.TXT": b"x"},
                            sistema=False))
    m.carrega(0x6000, b"PROGRAMA")
    r = roda_boot(m, entrada=0xC003)
    p.confere("CALL 64 KiB falha preserva programa",
              r == "retornou" and m.le(0x00F1, 1) == b"\x02" and
              m.le(0x6000, 8) == b"PROGRAMA",
              r + " " + texto_boot(m))


def main():
    p = Placar()
    p.secao("build e artefatos", teste_build)
    p.secao("FAT16 comandos", teste_fat16_comandos)
    p.secao("API BDOS/FCB/estendida", teste_api)
    p.secao("FAT12 e FAT32", teste_fat12_32)
    p.secao("FORMAT.COM", teste_format)
    p.secao("troca e falhas", teste_troca_e_falhas)
    p.secao("carregador de boot", teste_carregador)
    return p.resumo()


if __name__ == "__main__":
    sys.exit(main())
