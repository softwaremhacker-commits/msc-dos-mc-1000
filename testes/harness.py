#!/usr/bin/env python3
# Harness de teste do MSC-DOS: Z80 + CH376S simulado + MC-1000/PL48.
# Preparado por Marcelo Coelho Silva.
#
# Maquina: RAM de 64 KiB, janela de VRAM $8000-$9FFF pela porta $80,
# teclado pela matriz AY (registradores 14/15), CH376S nas portas
# $08/$09 sobre imagem FAT, Centronics $0C/$0D e UART $0E/$0F da
# PL48 registrados para conferencia. A tela 64x24 e lida do mapa de
# bits RG6 por casamento de glifos com a fonte do projeto.
# A interrupcao periodica do 555 nao e injetada: cursor piscante e
# TICKS nao sao exercitados aqui (declarado no placar).
import os
import sys

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(RAIZ, "testes"))
sys.path.insert(0, os.path.join(RAIZ, "ferramentas"))
for candidato in (os.path.join(RAIZ, ".tools"),):
    if os.path.isdir(candidato):
        sys.path.insert(0, candidato)

import z80  # noqa: E402
from ch376_sim import CH376Sim  # noqa: E402
import importlib.util  # noqa: E402

_spec = importlib.util.spec_from_file_location(
    "gera_fonte", os.path.join(RAIZ, "ferramentas", "gera-fonte.py"))
_gera = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_gera)
GLIFOS = _gera.GLIFOS

TECLAS = [
    "@HPX08", "AIQY19", "BJRZ2:", "CKS\r3;", "DLT 4,",
    "EMU\x08" + "5-", "FNV^6.", "GOW\x007/",
]
TECLAS_SHIFT = [
    "@HPX0(", "AIQY1)", "BJRZ2*", "CKS\r3+", "DLT 4<",
    "EMU\x08" + "5=", "FNV^6>", "GOW\x007?",
]


def tecla_para_matriz(ch):
    """(linha, coluna, shift, ctrl) ou None."""
    if ch == "\\":
        linha, coluna, _, _ = tecla_para_matriz("/")
        return linha, coluna, False, True
    if ch == "\n":
        ch = "\r"
    if "a" <= ch <= "z":
        ch = ch.upper()
    if ord(ch) < 32 and ch not in "\r\x08":
        # CTRL+letra
        letra = chr(ord(ch) + 64)
        pos = tecla_para_matriz(letra)
        if pos:
            return pos[0], pos[1], False, True
        return None
    for linha, fileira in enumerate(TECLAS):
        if ch in fileira:
            return linha, fileira.index(ch), False, False
    for linha, fileira in enumerate(TECLAS_SHIFT):
        if ch in fileira:
            return linha, fileira.index(ch), True, False
    return None


class Maquina:
    def __init__(self, imagem_fat=None):
        self.m = z80.Z80Machine()
        self.memoria = self.m.memory
        self.vram = bytearray(6144)
        self.janela_vram = False
        self.modo_video = 0
        self.ch376 = CH376Sim(imagem_fat)
        self.ay_reg = 0
        self.ay_latch = 0xFF
        self.tecla_atual = None       # (linha, coluna, shift, ctrl)
        self.fila_teclas = []
        self.centronics = bytearray()
        self.cent_dado = 0
        self.cent_strobe = 0
        self.uart_indice = 0
        self.uart_dlab = False
        self.uart_tx = bytearray()
        self.uart_rx = bytearray()
        self.banco = 0
        self.saiu_basic = False
        self.m.mark_addrs(0x8000, 0x2000,
                          z80.Z80Machine.READ_MARK |
                          z80.Z80Machine.WRITE_MARK)
        self.m.set_read_callback(self._le_memoria)
        self.m.set_write_callback(self._escreve_memoria)
        self.m.set_input_callback(self._le_porta)
        self.m.set_output_callback(self._escreve_porta)
        # Saida para o BASIC e um salto para $C000; sem breakpoint a
        # execucao atravessaria o endereco entre quadros de ticks.
        self.m.set_breakpoint(0xC000)

    # -- memoria ---------------------------------------------------------
    def _le_memoria(self, endereco):
        if self.janela_vram and 0x8000 <= endereco < 0x9800:
            return self.vram[endereco - 0x8000]
        return self.memoria[endereco]

    def _escreve_memoria(self, endereco, valor):
        if self.janela_vram and 0x8000 <= endereco < 0x9800:
            self.vram[endereco - 0x8000] = valor
        else:
            self.memoria[endereco] = valor

    def carrega(self, endereco, dados):
        self.m.set_memory_block(endereco, bytes(dados))

    def le(self, endereco, tamanho):
        return bytes(self.memoria[endereco:endereco + tamanho])

    # -- portas ------------------------------------------------------------
    def _le_porta(self, porta):
        porta &= 0xFF
        if porta == 0x08:
            return self.ch376.le_dado()
        if porta == 0x09:
            return self.ch376.le_status()
        if porta == 0x0C or porta == 0x0D:
            return 0x00            # Centronics livre, sem erro
        if porta == 0x0E:
            return 0x80 if self.uart_rx else 0x00
        if porta == 0x0F:
            if self.uart_indice == 5:
                return 0x60 | (0x01 if self.uart_rx else 0)
            if self.uart_indice == 0 and not self.uart_dlab and self.uart_rx:
                return self.uart_rx.pop(0)
            return 0
        if porta == 0x40:
            return self._ay_le()
        if porta == 0x04:
            return 0
        return 0xFF

    def _escreve_porta(self, porta, valor):
        porta &= 0xFF
        valor &= 0xFF
        if porta == 0x08:
            self.ch376.escreve_dado(valor)
        elif porta == 0x09:
            self.ch376.escreve_comando(valor)
        elif porta == 0x0A:
            self.banco = valor
        elif porta == 0x0C:
            self.cent_dado = valor
        elif porta == 0x0D:
            if valor & 1 and not self.cent_strobe & 1:
                self.centronics.append(self.cent_dado)
            self.cent_strobe = valor
        elif porta == 0x0E:
            self.uart_indice = valor & 7
        elif porta == 0x0F:
            if self.uart_indice == 3:
                self.uart_dlab = bool(valor & 0x80)
            elif self.uart_indice == 0 and not self.uart_dlab:
                self.uart_tx.append(valor)
        elif porta == 0x20:
            self.ay_reg = valor & 0x0F
        elif porta == 0x60:
            if self.ay_reg == 14:
                self.ay_latch = valor
        elif porta == 0x80:
            self.modo_video = valor
            self.janela_vram = bool(valor & 1)

    def _ay_le(self):
        if self.ay_reg != 15:
            return 0xFF
        resultado = 0xFF
        if self.tecla_atual:
            linha, coluna, shift, ctrl = self.tecla_atual
            if not (self.ay_latch >> linha) & 1:
                resultado &= ~(1 << coluna)
            if shift:
                resultado &= ~0x40
            if ctrl:
                resultado &= ~0x80
        return resultado & 0xFF

    # -- execucao ------------------------------------------------------------
    def roda(self, ticks=200000):
        # run() para no fim de cada quadro de 100 mil ticks
        restante = ticks
        while restante > 0:
            self.m.ticks_to_stop = min(restante, 100000)
            self.m.run()
            restante -= 100000
            if self.m.pc == 0xC000:
                self.saiu_basic = True
                break

    def digita(self, texto, ticks_por_tecla=60000):
        for ch in texto:
            pos = tecla_para_matriz(ch)
            if pos is None:
                raise ValueError("sem tecla para %r" % ch)
            self.tecla_atual = pos
            self.roda(ticks_por_tecla)
            self.tecla_atual = None
            self.roda(ticks_por_tecla // 3)

    def espera_prompt(self, trecho=">", tentativas=200):
        for _ in range(tentativas):
            if trecho in self.tela():
                return True
            self.roda(100000)
        return trecho in self.tela()

    # -- tela ------------------------------------------------------------------
    def tela(self):
        linhas = []
        for linha in range(24):
            texto = ""
            for coluna in range(64):
                texto += self._celula(linha, coluna)
            linhas.append(texto.rstrip())
        while linhas and not linhas[-1]:
            linhas.pop()
        return "\n".join(linhas)

    def _celula(self, linha, coluna):
        padrao = []
        for pixel in range(7):
            byte = self.vram[linha * 256 + pixel * 32 + coluna // 2]
            nibble = (byte >> 4) if coluna % 2 == 0 else (byte & 0x0F)
            padrao.append((nibble >> 1) & 0x07)
        for codigo in range(32, 96):
            glifo = GLIFOS.get(chr(codigo), GLIFOS["?"])
            esperado = []
            for linha_glifo in glifo:
                v = 0
                for i, px in enumerate(linha_glifo[:3]):
                    if px == "#":
                        v |= 1 << (2 - i)
                esperado.append(v)
            if padrao == esperado:
                return chr(codigo)
            if [p ^ 0x07 for p in padrao] == esperado:
                return chr(codigo)   # inverso/cursor
        return " " if not any(padrao) else "?"


def carrega_sistema(maquina):
    """Simula a ROM B: MSCDOS.SYS -> $DC00, entrada $F200/A=1."""
    caminho = os.path.join(RAIZ, "pendrive", "MSCDOS.SYS")
    with open(caminho, "rb") as f:
        dados = f.read()
    assert dados[0:8] == b"MSCDOS\x00\x00" and dados[8] == 1
    carga = dados[9] | (dados[10] << 8)
    tamanho = dados[11] | (dados[12] << 8)
    soma = dados[13] | (dados[14] << 8)
    assert carga == 0xDC00 and len(dados) == 128 + tamanho
    assert (sum(dados[128:]) & 0xFFFF) == soma
    assert dados[15:128] == bytes(113)
    maquina.carrega(carga, dados[128:128 + tamanho])
    maquina.carrega(0x00F1, b"\x00")       # PEEK(241)=0
    maquina.m.a = 1                         # 1 = MSC-DOS
    maquina.m.iff1 = 0                      # DI
    maquina.m.iff2 = 0
    maquina.m.pc = 0xF200
    maquina.m.sp = 0xBFE0
    return {"carga": carga, "tamanho": tamanho, "entrada": 0xF200}
