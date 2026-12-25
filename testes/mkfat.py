#!/usr/bin/env python3
# Cria imagens FAT12/16/32 de teste para o harness do MSC-DOS.
# Preparado por Marcelo Coelho Silva.
import struct


def nome83(nome):
    if nome in (".", ".."):
        return nome.ljust(11).encode()
    if "." in nome:
        base, ext = nome.rsplit(".", 1)
    else:
        base, ext = nome, ""
    return base.upper().ljust(8)[:8].encode() + \
        ext.upper().ljust(3)[:3].encode()


class No:
    def __init__(self, nome, dados=None):
        self.nome = nome
        self.dados = dados  # None = diretorio
        self.filhos = {}
        self.cluster = 0

    @property
    def eh_dir(self):
        return self.dados is None


class ImagemFAT:
    """Volume FAT sem particao (superfloppy), setor de 512 bytes."""

    def __init__(self, tipo, total_setores):
        self.tipo = tipo
        self.total = total_setores
        self.raiz = No("")
        if tipo == 12:
            self.spc = 1
            self.reservados = 1
            self.entradas_raiz = 224
            self.setores_fat = 9
            self.midia = 0xF0
        elif tipo == 16:
            self.spc = 2 if total_setores <= 65536 else 4
            self.reservados = 1
            self.entradas_raiz = 512
            self.midia = 0xF8
            clusters = total_setores // self.spc
            self.setores_fat = clusters * 2 // 512 + 2
        else:
            self.spc = 1
            self.reservados = 32
            self.entradas_raiz = 0
            self.midia = 0xF8
            clusters = total_setores // self.spc
            self.setores_fat = clusters * 4 // 512 + 2
        self.fats = 2
        self.setores_raiz = self.entradas_raiz * 32 // 512
        self.inicio_dados = (self.reservados + self.fats *
                             self.setores_fat + self.setores_raiz)
        self.clusters = (self.total - self.inicio_dados) // self.spc
        self.img = bytearray(self.total * 512)
        self.proximo_cluster = 2
        self.cadeias = {}  # cluster inicial -> lista de clusters

    # -- arvore ---------------------------------------------------------
    def _navega(self, caminho, criar=False):
        no = self.raiz
        partes = [p for p in caminho.replace("\\", "/").split("/") if p]
        for parte in partes:
            chave = parte.upper()
            if chave not in no.filhos:
                if not criar:
                    raise KeyError(caminho)
                no.filhos[chave] = No(parte.upper())
            no = no.filhos[chave]
        return no

    def mkdir(self, caminho):
        self._navega(caminho, criar=True)

    def arquivo(self, caminho, dados):
        partes = [p for p in caminho.replace("\\", "/").split("/") if p]
        pai = self._navega("/".join(partes[:-1]), criar=True)
        pai.filhos[partes[-1].upper()] = No(partes[-1].upper(), bytes(dados))

    # -- alocacao ---------------------------------------------------------
    def _aloca(self, nbytes):
        n = max(1, (nbytes + self.spc * 512 - 1) // (self.spc * 512))
        cadeia = list(range(self.proximo_cluster,
                            self.proximo_cluster + n))
        self.proximo_cluster += n
        if cadeia[-1] >= self.clusters + 2:
            raise ValueError("imagem cheia")
        self.cadeias[cadeia[0]] = cadeia
        return cadeia

    def _offset_cluster(self, cluster):
        return (self.inicio_dados + (cluster - 2) * self.spc) * 512

    def _grava_dados(self, cadeia, dados):
        for i, cluster in enumerate(cadeia):
            trecho = dados[i * self.spc * 512:(i + 1) * self.spc * 512]
            off = self._offset_cluster(cluster)
            self.img[off:off + len(trecho)] = trecho

    def _entrada(self, no, cluster):
        e = bytearray(32)
        e[0:11] = nome83(no.nome)
        e[11] = 0x10 if no.eh_dir else 0x20
        # data 2026-12-25, hora 12:00
        struct.pack_into("<H", e, 14, (12 << 11))
        struct.pack_into("<H", e, 16, ((2026 - 1980) << 9) | (12 << 5) | 25)
        struct.pack_into("<H", e, 18, ((2026 - 1980) << 9) | (12 << 5) | 25)
        struct.pack_into("<H", e, 20, (cluster >> 16) & 0xFFFF)
        struct.pack_into("<H", e, 22, (12 << 11))
        struct.pack_into("<H", e, 24, ((2026 - 1980) << 9) | (12 << 5) | 25)
        struct.pack_into("<H", e, 26, cluster & 0xFFFF)
        struct.pack_into("<I", e, 28, 0 if no.eh_dir else len(no.dados))
        return bytes(e)

    def _monta_dir(self, no, cluster_pai):
        entradas = []
        if no is not self.raiz:
            entradas.append(self._entrada(No("."), no.cluster))
            pai = cluster_pai if self.tipo == 32 or cluster_pai else 0
            entradas.append(self._entrada(No(".."), pai))
        for filho in no.filhos.values():
            entradas.append(self._entrada(filho, filho.cluster))
        return b"".join(entradas)

    def _prepara(self, no):
        for filho in no.filhos.values():
            if filho.eh_dir:
                cadeia = self._aloca(self.spc * 512)
                filho.cluster = cadeia[0]
                self._prepara(filho)
            elif len(filho.dados) > 0:
                cadeia = self._aloca(len(filho.dados))
                filho.cluster = cadeia[0]
                self._grava_dados(cadeia, filho.dados)
            else:
                filho.cluster = 0

    def _grava_dirs(self, no, cluster_pai):
        dados = self._monta_dir(no, cluster_pai)
        if no is self.raiz and self.tipo != 32:
            off = (self.reservados + self.fats * self.setores_fat) * 512
            self.img[off:off + len(dados)] = dados
        else:
            cadeia = self.cadeias[no.cluster]
            # diretorio pode precisar de mais clusters
            necessario = max(1, (len(dados) + self.spc * 512 - 1) //
                             (self.spc * 512))
            while len(cadeia) < necessario:
                extra = self._aloca(self.spc * 512)
                cadeia.extend(extra)
                self.cadeias[no.cluster] = cadeia
            self._grava_dados(cadeia, dados)
        for filho in no.filhos.values():
            if filho.eh_dir:
                self._grava_dirs(filho, no.cluster)

    def _grava_fat(self):
        fat = bytearray(self.setores_fat * 512)
        fim = {12: 0xFFF, 16: 0xFFFF, 32: 0x0FFFFFFF}[self.tipo]
        valores = {0: (0xFF00 | self.midia) if self.tipo != 32
                   else (0x0FFFFF00 | self.midia), 1: fim}
        for cadeia in self.cadeias.values():
            for i, cluster in enumerate(cadeia):
                valores[cluster] = (cadeia[i + 1]
                                    if i + 1 < len(cadeia) else fim)
        for cluster, valor in valores.items():
            if self.tipo == 12:
                off = cluster * 3 // 2
                if cluster % 2 == 0:
                    fat[off] = valor & 0xFF
                    fat[off + 1] = (fat[off + 1] & 0xF0) | \
                        ((valor >> 8) & 0x0F)
                else:
                    fat[off] = (fat[off] & 0x0F) | ((valor << 4) & 0xF0)
                    fat[off + 1] = (valor >> 4) & 0xFF
            elif self.tipo == 16:
                struct.pack_into("<H", fat, cluster * 2, valor)
            else:
                struct.pack_into("<I", fat, cluster * 4, valor)
        for i in range(self.fats):
            off = (self.reservados + i * self.setores_fat) * 512
            self.img[off:off + len(fat)] = fat

    def _boot(self):
        b = bytearray(512)
        b[0:3] = b"\xEB\x3C\x90"
        b[3:11] = b"MSCDOS  "
        struct.pack_into("<H", b, 11, 512)
        b[13] = self.spc
        struct.pack_into("<H", b, 14, self.reservados)
        b[16] = self.fats
        struct.pack_into("<H", b, 17, self.entradas_raiz)
        if self.total < 65536 and self.tipo != 32:
            struct.pack_into("<H", b, 19, self.total)
        struct.pack_into("<I", b, 32, self.total)
        b[21] = self.midia
        if self.tipo == 32:
            struct.pack_into("<I", b, 36, self.setores_fat)
            struct.pack_into("<I", b, 44, 2)      # cluster da raiz
            struct.pack_into("<H", b, 48, 1)      # FSInfo
            struct.pack_into("<H", b, 50, 6)      # boot reserva
            b[66] = 0x29
            b[71:82] = b"MSC-DOS    "
            b[82:90] = b"FAT32   "
        else:
            struct.pack_into("<H", b, 22, self.setores_fat)
            b[38] = 0x29
            b[43:54] = b"MSC-DOS    "
            b[54:62] = ("FAT%d   " % self.tipo).encode()[:8]
        struct.pack_into("<H", b, 24, 63)
        struct.pack_into("<H", b, 26, 255)
        b[510:512] = b"\x55\xAA"
        self.img[0:512] = b
        if self.tipo == 32:
            fsinfo = bytearray(512)
            struct.pack_into("<I", fsinfo, 0, 0x41615252)
            struct.pack_into("<I", fsinfo, 484, 0x61417272)
            struct.pack_into("<I", fsinfo, 488, 0xFFFFFFFF)
            struct.pack_into("<I", fsinfo, 492, 0xFFFFFFFF)
            fsinfo[510:512] = b"\x55\xAA"
            self.img[512:1024] = fsinfo
            self.img[6 * 512:7 * 512] = b

    def gera(self):
        if self.tipo == 32:
            cadeia = self._aloca(self.spc * 512)
            self.raiz.cluster = cadeia[0]
            assert self.raiz.cluster == 2
        self._prepara(self.raiz)
        self._grava_dirs(self.raiz, 0)
        self._grava_fat()
        self._boot()
        return bytes(self.img)
