#!/usr/bin/env python3
# Simulacao do CH376S sobre uma imagem FAT, para o harness do MSC-DOS.
# Preparado por Marcelo Coelho Silva.
#
# Implementa o protocolo de comandos do datasheet (portas de dados e
# comando/status) com o gerenciamento FAT12/16/32 que o chip faz no
# firmware: abrir/criar/apagar/enumerar, subdiretorios nivel a nivel,
# leitura/escrita por bytes, DIR_INFO, capacidade/consulta e escrita
# de setor. E uma simulacao para teste local, nao o chip: tempos,
# blocos internos e casos de borda do firmware real nao sao imitados.
import struct

OK = 0x14
CONNECT = 0x15
DISCON = 0x16
DISK_READ = 0x1D
DISK_WRITE = 0x1E
ERR_DIR = 0x41
ERR_MISS = 0x42
ERR_EXIST = 0x43
ERR_DISCON = 0x82
ERR_BPB = 0xA1
ERR_FULL = 0xB1


class Volume:
    def __init__(self, img):
        self.img = bytearray(img)
        self.base = 0
        # particao MBR?
        if self.img[510:512] == b"\x55\xAA" and \
                struct.unpack_from("<H", self.img, 11)[0] != 512:
            for i in range(4):
                off = 446 + i * 16
                tipo = self.img[off + 4]
                if tipo in (0x01, 0x04, 0x06, 0x0B, 0x0C, 0x0E):
                    self.base = struct.unpack_from("<I", self.img,
                                                   off + 8)[0] * 512
                    break
        b = self.base
        self.bytes_setor = struct.unpack_from("<H", self.img, b + 11)[0]
        if self.bytes_setor != 512:
            raise ValueError("BPB invalido")
        self.spc = self.img[b + 13]
        self.reservados = struct.unpack_from("<H", self.img, b + 14)[0]
        self.fats = self.img[b + 16]
        self.entradas_raiz = struct.unpack_from("<H", self.img, b + 17)[0]
        total16 = struct.unpack_from("<H", self.img, b + 19)[0]
        total32 = struct.unpack_from("<I", self.img, b + 32)[0]
        self.total_setores = total16 or total32
        fat16 = struct.unpack_from("<H", self.img, b + 22)[0]
        fat32 = struct.unpack_from("<I", self.img, b + 36)[0]
        self.setores_fat = fat16 or fat32
        self.setores_raiz = self.entradas_raiz * 32 // 512
        self.inicio_fat = b + self.reservados * 512
        self.inicio_raiz = self.inicio_fat + \
            self.fats * self.setores_fat * 512
        self.inicio_dados = self.inicio_raiz + self.setores_raiz * 512
        dados_setores = self.total_setores - \
            (self.inicio_dados - b) // 512
        self.clusters = dados_setores // self.spc
        if self.clusters < 4085:
            self.tipo = 12
        elif self.clusters < 65525:
            self.tipo = 16
        else:
            self.tipo = 32
        self.cluster_raiz = struct.unpack_from("<I", self.img,
                                               b + 44)[0] \
            if self.tipo == 32 else 0

    # -- FAT --------------------------------------------------------------
    def fat_le(self, cluster):
        if self.tipo == 12:
            off = self.inicio_fat + cluster * 3 // 2
            valor = struct.unpack_from("<H", self.img, off)[0]
            return (valor >> 4) if cluster % 2 else (valor & 0xFFF)
        if self.tipo == 16:
            return struct.unpack_from(
                "<H", self.img, self.inicio_fat + cluster * 2)[0]
        return struct.unpack_from(
            "<I", self.img, self.inicio_fat + cluster * 4)[0] & 0x0FFFFFFF

    def fat_grava(self, cluster, valor):
        for i in range(self.fats):
            base = self.inicio_fat + i * self.setores_fat * 512
            if self.tipo == 12:
                off = base + cluster * 3 // 2
                atual = struct.unpack_from("<H", self.img, off)[0]
                if cluster % 2:
                    atual = (atual & 0x000F) | ((valor & 0xFFF) << 4)
                else:
                    atual = (atual & 0xF000) | (valor & 0xFFF)
                struct.pack_into("<H", self.img, off, atual)
            elif self.tipo == 16:
                struct.pack_into("<H", self.img, base + cluster * 2,
                                 valor & 0xFFFF)
            else:
                atual = struct.unpack_from("<I", self.img,
                                           base + cluster * 4)[0]
                struct.pack_into("<I", self.img, base + cluster * 4,
                                 (atual & 0xF0000000) |
                                 (valor & 0x0FFFFFFF))

    def fim_cadeia(self, valor):
        return valor >= {12: 0xFF8, 16: 0xFFF8, 32: 0x0FFFFFF8}[self.tipo]

    def cadeia(self, cluster):
        resultado = []
        while cluster >= 2 and not self.fim_cadeia(cluster) and \
                cluster < self.clusters + 2:
            resultado.append(cluster)
            cluster = self.fat_le(cluster)
        return resultado

    def aloca(self):
        for cluster in range(2, self.clusters + 2):
            if self.fat_le(cluster) == 0:
                fim = {12: 0xFFF, 16: 0xFFFF,
                       32: 0x0FFFFFFF}[self.tipo]
                self.fat_grava(cluster, fim)
                off = self.offset_cluster(cluster)
                tamanho = self.spc * 512
                self.img[off:off + tamanho] = b"\x00" * tamanho
                return cluster
        return None

    def libera_cadeia(self, cluster):
        for c in self.cadeia(cluster):
            self.fat_grava(c, 0)

    def offset_cluster(self, cluster):
        return self.inicio_dados + (cluster - 2) * self.spc * 512

    def livres(self):
        return sum(1 for c in range(2, self.clusters + 2)
                   if self.fat_le(c) == 0) * self.spc

    # -- diretorios ---------------------------------------------------------
    def setores_dir(self, cluster):
        """Lista de offsets de setor do diretorio (0 = raiz FAT12/16)."""
        if cluster == 0:
            return [self.inicio_raiz + i * 512
                    for i in range(self.setores_raiz)]
        offsets = []
        for c in self.cadeia(cluster):
            base = self.offset_cluster(c)
            offsets.extend(base + i * 512 for i in range(self.spc))
        return offsets

    def entradas(self, cluster):
        """(offset_absoluto, bytes32) de cada entrada, incl. apagadas."""
        resultado = []
        for setor in self.setores_dir(cluster):
            for i in range(16):
                off = setor + i * 32
                entrada = bytes(self.img[off:off + 32])
                if entrada[0] == 0x00:
                    return resultado
                resultado.append((off, entrada))
        return resultado

    def procura(self, cluster, nome11):
        for off, entrada in self.entradas(cluster):
            if entrada[0] == 0xE5 or entrada[11] == 0x0F:
                continue
            if entrada[0:11] == nome11:
                return off, entrada
        return None

    def entrada_livre(self, cluster):
        for setor in self.setores_dir(cluster):
            for i in range(16):
                off = setor + i * 32
                if self.img[off] in (0x00, 0xE5):
                    return off
        # estende diretorio (nao raiz)
        if cluster != 0:
            cadeia = self.cadeia(cluster)
            novo = self.aloca()
            if novo is None:
                return None
            self.fat_grava(cadeia[-1], novo)
            return self.offset_cluster(novo)
        return None


def nome_para_11(nome):
    nome = nome.upper()
    if nome in (".", ".."):
        return nome.ljust(11).encode()
    if "." in nome:
        base, ext = nome.rsplit(".", 1)
    else:
        base, ext = nome, ""
    return base.ljust(8)[:8].encode() + ext.ljust(3)[:3].encode()


class CH376Sim:
    def __init__(self, img=None):
        self.img_original = img
        self.volume = None
        self.desconectado = img is None
        self.reset_estado()
        self.resposta = bytearray()   # bytes p/ leitura na porta dados
        self.comando = None
        self.entrada = bytearray()    # bytes escritos apos o comando
        self.esperando = 0            # quantos bytes de entrada faltam
        self.ao_completar = None

    def reset_estado(self):
        self.dir_atual = 0            # cluster (0 = raiz FAT12/16)
        self.nome = ""
        self.nome_novo = False
        self.aberto = None            # dict do arquivo/diretorio aberto
        self.enum = None
        self.leitura = None
        self.escrita = None
        self.dir_info = bytearray(32)
        self.status = OK
        self.int_pendente = False
        self.setor_lba = 0
        self.setor_escrita = None

    def troca_pendrive(self, img):
        self.img_original = img
        self.desconectado = True
        self.volume = None

    # -- portas -------------------------------------------------------------
    def le_status(self):
        return 0x00 if self.int_pendente else 0x80

    def le_dado(self):
        if self.resposta:
            return self.resposta.pop(0)
        return 0xFF

    def escreve_comando(self, cmd):
        self.comando = cmd
        self.entrada = bytearray()
        self.esperando = 0
        self.ao_completar = None
        if self.desconectado and cmd not in (
                0x06, 0x15, 0x30, 0x31, 0x22):
            self._interrompe(ERR_DISCON)
            return
        tratador = self.COMANDOS.get(cmd)
        if tratador:
            tratador(self)
        else:
            self._interrompe(0x1F)

    def escreve_dado(self, byte):
        if self.esperando > 0 or self.ao_completar is not None:
            self.entrada.append(byte)
            if self.esperando > 0:
                self.esperando -= 1
            if self.esperando == 0 and self.ao_completar:
                acao, self.ao_completar = self.ao_completar, None
                dados = bytes(self.entrada)
                self.entrada = bytearray()
                acao(dados)

    def _interrompe(self, status):
        self.status = status
        self.int_pendente = True

    def _responde(self, dados):
        self.resposta.extend(dados)

    def _bloco(self, dados):
        self._responde(bytes([len(dados)]) + dados)

    # -- comandos -------------------------------------------------------------
    def cmd_check_exist(self):
        self.esperando = 1
        self.ao_completar = lambda e: self._responde(
            bytes([e[0] ^ 0xFF]))

    def cmd_set_usb_mode(self):
        self.esperando = 1
        self.ao_completar = lambda e: self._responde(b"\x51")

    def cmd_get_status(self):
        self._responde(bytes([self.status]))
        self.int_pendente = False

    def cmd_disk_connect(self):
        if self.img_original is None:
            self._interrompe(ERR_DISCON)
        else:
            self.desconectado = False
            self._interrompe(OK)

    def cmd_disk_mount(self):
        if self.img_original is None or self.desconectado:
            self._interrompe(ERR_DISCON)
            return
        try:
            self.volume = Volume(self.img_original)
        except Exception:
            self._interrompe(ERR_BPB)
            return
        self.reset_estado()
        if self.volume.tipo == 32:
            self.dir_atual = self.volume.cluster_raiz
        self._interrompe(OK)
        self._bloco_pendente = bytes(36)

    def cmd_rd_data(self):
        dados = getattr(self, "_bloco_pendente", b"")
        self._bloco_pendente = b""
        self._bloco(dados)

    def cmd_set_file_name(self):
        self.esperando = 1
        self.ao_completar = self._nome_completo

    def _nome_completo(self, entrada):
        # chamado a cada byte ate o zero (esperando grande)
        if entrada[-1] != 0:
            self.entrada = bytearray(entrada)
            self.esperando = 1
            self.ao_completar = self._nome_completo
            return
        self.nome = entrada[:-1].decode("ascii", "replace")
        self.nome_novo = True

    def _resolve_nome(self):
        """(cluster_dir, nome_simples) a partir de self.nome."""
        nome = self.nome
        if nome.startswith("/"):
            dir_cluster = self.volume.cluster_raiz \
                if self.volume.tipo == 32 else 0
            return dir_cluster, nome[1:]
        return self.dir_atual, nome

    def cmd_file_open(self):
        vol = self.volume
        if vol is None:
            return self._interrompe(ERR_DISCON)
        if self.nome == "" or self.nome == "/":
            self.dir_atual = vol.cluster_raiz if vol.tipo == 32 else 0
            self.aberto = None
            return self._interrompe(ERR_DIR)
        dir_cluster, simples = self._resolve_nome()
        if "*" in simples:
            prefixo = simples.split("*")[0].upper()
            itens = []
            for off, entrada in vol.entradas(dir_cluster):
                if entrada[0] == 0xE5:
                    continue
                nome = entrada[0:11].decode("ascii", "replace")
                if nome.startswith(prefixo.replace(".", "")) or \
                        prefixo == "":
                    itens.append((off, entrada))
            self.enum = {"itens": itens, "i": 0}
            return self._enum_proximo()
        achado = vol.procura(dir_cluster, nome_para_11(simples))
        if not achado:
            return self._interrompe(ERR_MISS)
        off, entrada = achado
        cluster = struct.unpack_from("<H", entrada, 26)[0] | \
            (struct.unpack_from("<H", entrada, 20)[0] << 16)
        eh_dir = bool(entrada[11] & 0x10)
        self.aberto = {
            "off": off, "entrada": bytearray(entrada),
            "cluster": cluster, "eh_dir": eh_dir,
            "tamanho": struct.unpack_from("<I", entrada, 28)[0],
            "pos": 0, "dir_pai": dir_cluster,
        }
        self.nome_novo = False
        if eh_dir:
            self.dir_atual = cluster
            return self._interrompe(ERR_DIR)
        self._interrompe(OK)

    def _enum_proximo(self):
        if self.enum["i"] >= len(self.enum["itens"]):
            return self._interrompe(ERR_MISS)
        off, entrada = self.enum["itens"][self.enum["i"]]
        self.enum["i"] += 1
        self._bloco_pendente = entrada
        self._interrompe(DISK_READ)

    def cmd_file_enum_go(self):
        if self.enum is None:
            return self._interrompe(ERR_MISS)
        self._enum_proximo()

    def _cria_entrada(self, dir_cluster, simples, atributo):
        vol = self.volume
        achado = vol.procura(dir_cluster, nome_para_11(simples))
        if achado:
            return achado
        off = vol.entrada_livre(dir_cluster)
        if off is None:
            return None
        entrada = bytearray(32)
        entrada[0:11] = nome_para_11(simples)
        entrada[11] = atributo
        # data padrao do chip: 2004-01-01
        struct.pack_into("<H", entrada, 24, ((2004 - 1980) << 9) |
                         (1 << 5) | 1)
        vol.img[off:off + 32] = entrada
        return off, bytes(entrada)

    def cmd_file_create(self):
        vol = self.volume
        dir_cluster, simples = self._resolve_nome()
        achado = self._cria_entrada(dir_cluster, simples, 0x20)
        if not achado:
            return self._interrompe(ERR_FULL)
        off, entrada = achado
        cluster = struct.unpack_from("<H", entrada, 26)[0] | \
            (struct.unpack_from("<H", entrada, 20)[0] << 16)
        if cluster:
            vol.libera_cadeia(cluster)
        entrada = bytearray(entrada)
        struct.pack_into("<H", entrada, 20, 0)
        struct.pack_into("<H", entrada, 26, 0)
        struct.pack_into("<I", entrada, 28, 0)
        vol.img[off:off + 32] = entrada
        self.aberto = {"off": off, "entrada": entrada, "cluster": 0,
                       "eh_dir": False, "tamanho": 0, "pos": 0,
                       "dir_pai": dir_cluster}
        self.nome_novo = False
        self._interrompe(OK)

    def cmd_dir_create(self):
        vol = self.volume
        dir_cluster, simples = self._resolve_nome()
        achado = vol.procura(dir_cluster, nome_para_11(simples))
        if achado:
            off, entrada = achado
            if not entrada[11] & 0x10:
                return self._interrompe(ERR_EXIST)
            cluster = struct.unpack_from("<H", entrada, 26)[0] | \
                (struct.unpack_from("<H", entrada, 20)[0] << 16)
            self.dir_atual = cluster
            self.aberto = {"off": off, "entrada": bytearray(entrada),
                           "cluster": cluster, "eh_dir": True,
                           "tamanho": 0, "pos": 0,
                           "dir_pai": dir_cluster}
            return self._interrompe(OK)
        cluster = vol.aloca()
        if cluster is None:
            return self._interrompe(ERR_FULL)
        achado = self._cria_entrada(dir_cluster, simples, 0x10)
        off, entrada = achado
        entrada = bytearray(entrada)
        struct.pack_into("<H", entrada, 20, (cluster >> 16) & 0xFFFF)
        struct.pack_into("<H", entrada, 26, cluster & 0xFFFF)
        vol.img[off:off + 32] = entrada
        # "." e ".."
        base = vol.offset_cluster(cluster)
        for i, (nome, alvo) in enumerate(
                ((".", cluster), ("..", dir_cluster))):
            e = bytearray(32)
            e[0:11] = nome_para_11(nome)
            e[11] = 0x10
            struct.pack_into("<H", e, 20, (alvo >> 16) & 0xFFFF)
            struct.pack_into("<H", e, 26, alvo & 0xFFFF)
            vol.img[base + i * 32:base + (i + 1) * 32] = e
        self.dir_atual = cluster
        self.aberto = {"off": off, "entrada": entrada,
                       "cluster": cluster, "eh_dir": True,
                       "tamanho": 0, "pos": 0, "dir_pai": dir_cluster}
        self.nome_novo = False
        self._interrompe(OK)

    def cmd_file_erase(self):
        vol = self.volume
        if self.nome_novo and self.nome:
            dir_cluster, simples = self._resolve_nome()
            achado = vol.procura(dir_cluster, nome_para_11(simples))
            if not achado:
                return self._interrompe(ERR_MISS)
            off, entrada = achado
            cluster = struct.unpack_from("<H", entrada, 26)[0] | \
                (struct.unpack_from("<H", entrada, 20)[0] << 16)
        elif self.aberto:
            off = self.aberto["off"]
            entrada = bytes(self.aberto["entrada"])
            cluster = self.aberto["cluster"]
        else:
            return self._interrompe(ERR_MISS)
        if cluster:
            vol.libera_cadeia(cluster)
        vol.img[off] = 0xE5
        self.aberto = None
        self.nome_novo = False
        self._interrompe(OK)

    def cmd_file_close(self):
        self.esperando = 1
        self.ao_completar = self._fecha

    def _fecha(self, entrada):
        if self.aberto and entrada[0] == 1:
            self._grava_entrada_aberta()
        self.aberto = None
        self._interrompe(OK)

    def _grava_entrada_aberta(self):
        vol = self.volume
        a = self.aberto
        entrada = a["entrada"]
        struct.pack_into("<H", entrada, 20,
                         (a["cluster"] >> 16) & 0xFFFF)
        struct.pack_into("<H", entrada, 26, a["cluster"] & 0xFFFF)
        struct.pack_into("<I", entrada, 28, a["tamanho"])
        vol.img[a["off"]:a["off"] + 32] = entrada

    def cmd_get_file_size(self):
        self.esperando = 1

        def acao(e):
            tamanho = self.aberto["tamanho"] if self.aberto else 0
            self._responde(struct.pack("<I", tamanho))
        self.ao_completar = acao

    def cmd_dir_info_read(self):
        self.esperando = 1

        def acao(e):
            if self.aberto:
                self.dir_info = bytearray(self.aberto["entrada"])
                struct.pack_into("<I", self.dir_info, 28,
                                 self.aberto["tamanho"])
                cluster = self.aberto["cluster"]
                struct.pack_into("<H", self.dir_info, 20,
                                 (cluster >> 16) & 0xFFFF)
                struct.pack_into("<H", self.dir_info, 26,
                                 cluster & 0xFFFF)
            self._bloco_pendente = bytes(self.dir_info)
            self._interrompe(OK)
        self.ao_completar = acao

    def cmd_wr_ofs_data(self):
        self.esperando = 2

        def cabecalho(e):
            desloc, tamanho = e[0], e[1]
            self.esperando = tamanho

            def dados(d):
                self.dir_info[desloc:desloc + tamanho] = d
            self.ao_completar = dados
        self.ao_completar = cabecalho

    def cmd_dir_info_save(self):
        if self.aberto:
            self.aberto["entrada"] = bytearray(self.dir_info)
            self._grava_entrada_aberta()
        self._interrompe(OK)

    def cmd_byte_locate(self):
        self.esperando = 4

        def acao(e):
            offset = struct.unpack("<I", e)[0]
            if self.aberto:
                if offset == 0xFFFFFFFF:
                    self.aberto["pos"] = self.aberto["tamanho"]
                else:
                    self.aberto["pos"] = offset
                eof = self.aberto["pos"] >= self.aberto["tamanho"]
            else:
                eof = True
            self._bloco_pendente = struct.pack(
                "<I", 0xFFFFFFFF if eof else 0)
            self._interrompe(OK)
        self.ao_completar = acao

    def _le_bytes(self, pos, quantidade):
        vol = self.volume
        a = self.aberto
        dados = bytearray()
        cadeia = vol.cadeia(a["cluster"]) if a["cluster"] else []
        while quantidade > 0 and pos < a["tamanho"]:
            indice = pos // (vol.spc * 512)
            if indice >= len(cadeia):
                break
            dentro = pos % (vol.spc * 512)
            off = vol.offset_cluster(cadeia[indice]) + dentro
            trecho = min(quantidade, vol.spc * 512 - dentro,
                         a["tamanho"] - pos)
            dados.extend(vol.img[off:off + trecho])
            pos += trecho
            quantidade -= trecho
        return bytes(dados)

    def cmd_byte_read(self):
        self.esperando = 2

        def acao(e):
            quantidade = struct.unpack("<H", e)[0]
            self.leitura = {"restante": quantidade}
            self._leitura_proximo()
        self.ao_completar = acao

    def _leitura_proximo(self):
        a = self.aberto
        if not a or self.leitura["restante"] <= 0 or \
                a["pos"] >= a["tamanho"]:
            self.leitura = None
            return self._interrompe(OK)
        quantidade = min(64, self.leitura["restante"],
                         a["tamanho"] - a["pos"])
        dados = self._le_bytes(a["pos"], quantidade)
        a["pos"] += len(dados)
        self.leitura["restante"] -= len(dados)
        self._bloco_pendente = dados
        self._interrompe(DISK_READ)

    def cmd_byte_rd_go(self):
        if self.leitura:
            self._leitura_proximo()
        else:
            self._interrompe(OK)

    def cmd_byte_write(self):
        self.esperando = 2

        def acao(e):
            quantidade = struct.unpack("<H", e)[0]
            if quantidade == 0:
                if self.aberto:
                    self._grava_entrada_aberta()
                return self._interrompe(OK)
            self.escrita = {"restante": quantidade}
            self._interrompe(DISK_WRITE)
        self.ao_completar = acao

    def _escreve_bytes(self, dados):
        vol = self.volume
        a = self.aberto
        pos = a["pos"]
        while dados:
            indice = pos // (vol.spc * 512)
            cadeia = vol.cadeia(a["cluster"]) if a["cluster"] else []
            while len(cadeia) <= indice:
                novo = vol.aloca()
                if novo is None:
                    return False
                if cadeia:
                    vol.fat_grava(cadeia[-1], novo)
                else:
                    a["cluster"] = novo
                cadeia.append(novo)
            dentro = pos % (vol.spc * 512)
            off = vol.offset_cluster(cadeia[indice]) + dentro
            trecho = min(len(dados), vol.spc * 512 - dentro)
            vol.img[off:off + trecho] = dados[:trecho]
            dados = dados[trecho:]
            pos += trecho
        a["pos"] = pos
        if pos > a["tamanho"]:
            a["tamanho"] = pos
        return True

    def cmd_wr_req_data(self):
        if self.setor_escrita is not None:
            restante = 512 - len(self.setor_escrita)
            pedir = min(64, restante)
            self._responde(bytes([pedir]))
            self.esperando = pedir

            def acao(e):
                self.setor_escrita.extend(e)
            self.ao_completar = acao
            return
        if not self.escrita:
            self._responde(b"\x00")
            return
        pedir = min(64, self.escrita["restante"])
        self._responde(bytes([pedir]))
        self.esperando = pedir

        def acao(e):
            self._escreve_bytes(e)
            self.escrita["restante"] -= len(e)
        self.ao_completar = acao

    def cmd_byte_wr_go(self):
        if self.setor_escrita is not None:
            if len(self.setor_escrita) >= 512:
                vol = self.volume
                off = vol.base + self.setor_lba * 512
                vol.img[off:off + 512] = self.setor_escrita[:512]
                self.setor_escrita = None
                # volume pode ter sido reformatado: reler depois
                self.img_original = bytes(vol.img)
                self._interrompe(OK)
            else:
                self._interrompe(DISK_WRITE)
            return
        if self.escrita and self.escrita["restante"] > 0:
            self._interrompe(DISK_WRITE)
        else:
            self.escrita = None
            self._interrompe(OK)

    def cmd_disk_capacity(self):
        total = len(self.volume.img) // 512 if self.volume else 0
        self._bloco_pendente = struct.pack("<I", total)
        self._interrompe(OK)

    def cmd_disk_query(self):
        vol = self.volume
        self._bloco_pendente = struct.pack(
            "<IIB", vol.total_setores, vol.livres(),
            {12: 1, 16: 2, 32: 3}[vol.tipo])
        self._interrompe(OK)

    def cmd_sec_locate(self):
        self.esperando = 4

        def acao(e):
            self.setor_lba = struct.unpack("<I", e)[0]
            self._interrompe(OK)
        self.ao_completar = acao

    def cmd_sec_write(self):
        self.esperando = 1

        def acao(e):
            self.setor_escrita = bytearray()
            self._interrompe(DISK_WRITE)
        self.ao_completar = acao

    COMANDOS = {
        0x06: cmd_check_exist,
        0x0C: cmd_get_file_size,
        0x15: cmd_set_usb_mode,
        0x22: cmd_get_status,
        0x27: cmd_rd_data,
        0x2D: cmd_wr_req_data,
        0x2E: cmd_wr_ofs_data,
        0x2F: cmd_set_file_name,
        0x30: cmd_disk_connect,
        0x31: cmd_disk_mount,
        0x32: cmd_file_open,
        0x33: cmd_file_enum_go,
        0x34: cmd_file_create,
        0x35: cmd_file_erase,
        0x36: cmd_file_close,
        0x37: cmd_dir_info_read,
        0x38: cmd_dir_info_save,
        0x39: cmd_byte_locate,
        0x3A: cmd_byte_read,
        0x3B: cmd_byte_rd_go,
        0x3C: cmd_byte_write,
        0x3D: cmd_byte_wr_go,
        0x3E: cmd_disk_capacity,
        0x3F: cmd_disk_query,
        0x40: cmd_dir_create,
        0x4A: cmd_sec_locate,
        0x4C: cmd_sec_write,
    }
