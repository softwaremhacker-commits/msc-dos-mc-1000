#!/usr/bin/env python3
# Monta MSCDOS.SYS, COMMAND.COM e FORMAT.COM do MSC-DOS e valida a
# montagem do carregador de boot compartilhado.
# Preparado por Marcelo Coelho Silva.
#
# Integracao com a ROM B fechada em 25/12/2026: CALL 49783 ($C277),
# entrada do sistema em $F200 com A=1 (MSC-DOS), PEEK(241)=0, DI e
# SP=$BFE0; HIMEM do modo 64 KiB nasce em $B7FF. A ROM B local nova
# (CRC32 be08421c, suites 1832/1832) ainda nao foi publicada.
# src/carregador-boot.asm e a referencia local desse contrato; o
# build o monta com enderecos de teste e nao gera binario dele.
#
# Layout gerado: COMMAND.COM residente em $DC00, nucleo logo depois,
# BIOS logo depois do nucleo, pilha do sistema no topo. A imagem do
# MSCDOS.SYS comeca em $DC00 e inclui COMMAND+nucleo+BIOS; a area
# de programas $0100-$DBFF nao muda.
#
# Cabecalho do MSCDOS.SYS (128 bytes, mesmo formato do MCS-CPM):
#   0-7   assinatura "MSCDOS" + zeros
#   8     versao do formato (1)
#   9-10  endereco de carga ($DC00), LE
#   11-12 tamanho da imagem, LE
#   13-14 soma de 16 bits da imagem, LE
#   15-127 reservado, zeros
# O arquivo tem tamanho exato 128 + tamanho da imagem. A entrada e
# fixa em $F200 (ENTRADA_ROMB no nucleo, conferida abaixo).
import os
import struct
import sys
import zlib

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(RAIZ, "ferramentas"))
import z80asm  # noqa: E402

CMD_BASE = 0xDC00
PILHA_TAM = 160


def monta(nome, defines):
    caminho = os.path.join(RAIZ, "src", nome)
    asm = z80asm.assemble(caminho, defines)
    return bytes(asm.data), asm.symbols


def main():
    nucleo_base = 0xE580
    bios_base = 0xF800
    for _ in range(4):
        defines = {
            "NUCLEO_BASE": nucleo_base,
            "BIOS_BASE": bios_base,
            "PILHA_SISTEMA": 0,  # ajustado abaixo
            "CMD_TAM_MAX": nucleo_base - CMD_BASE,
        }
        command, _ = monta("command.asm", defines)
        novo_nucleo = CMD_BASE + len(command)
        defines["NUCLEO_BASE"] = novo_nucleo
        defines["CMD_TAM_MAX"] = len(command)
        nucleo, _ = monta("nucleo.asm", defines)
        novo_bios = novo_nucleo + len(nucleo)
        defines["BIOS_BASE"] = novo_bios
        pilha = novo_bios  # placeholder; BIOS nao depende do valor
        defines["PILHA_SISTEMA"] = 0xFFF0
        bios, _ = monta("bios.asm", defines)
        fim = novo_bios + len(bios)
        pilha = fim + PILHA_TAM
        if pilha > 0x10000:
            print("erro: sistema nao cabe: fim $%04X + pilha" % fim)
            return 1
        if (novo_nucleo, novo_bios) == (nucleo_base, bios_base):
            break
        nucleo_base, bios_base = novo_nucleo, novo_bios
    # remontagem final com a pilha certa (tamanho nao muda)
    defines = {
        "NUCLEO_BASE": nucleo_base,
        "BIOS_BASE": bios_base,
        "PILHA_SISTEMA": pilha,
        "CMD_TAM_MAX": len(command),
    }
    command, sym_cmd = monta("command.asm", defines)
    nucleo, sym_nuc = monta("nucleo.asm", defines)
    bios, sym_bios = monta("bios.asm", defines)
    formato, _ = monta("format.asm", defines)
    # Valida o carregador sem gerar binario: os defines abaixo sao
    # apenas enderecos nao nulos para a montagem de conferencia.
    carregador, sym_boot = monta("carregador-boot.asm", {
        "ROMB_PRINT": 0x4000,
        "ROMB_TECLA": 0x4100,
    })
    residente = sym_boot["FIM_RESIDENTE"] - sym_boot["RESIDENTE"]
    if len(carregador) > 0x4000 or residente > 0x600:
        print("erro: carregador nao cabe: modulo %d bytes, "
              "residente %d bytes" % (len(carregador), residente))
        return 1
    if sym_nuc.get("ENTRADA_ROMB") != 0xF200:
        print("erro: ENTRADA_ROMB fora de $F200: $%04X" %
              sym_nuc.get("ENTRADA_ROMB", 0))
        return 1
    imagem = command + nucleo + bios
    if CMD_BASE + len(imagem) > 0x10000:
        print("erro: imagem do MSCDOS.SYS passa de $FFFF")
        return 1
    soma = sum(imagem) & 0xFFFF
    cabecalho = bytearray(128)
    cabecalho[0:8] = b"MSCDOS\x00\x00"
    cabecalho[8] = 1
    struct.pack_into("<H", cabecalho, 9, CMD_BASE)
    struct.pack_into("<H", cabecalho, 11, len(imagem))
    struct.pack_into("<H", cabecalho, 13, soma)
    cabecalho = bytes(cabecalho)
    destino = os.path.join(RAIZ, "pendrive")
    os.makedirs(destino, exist_ok=True)
    arquivos = {
        "MSCDOS.SYS": cabecalho + imagem,
        "COMMAND.COM": command,
        "FORMAT.COM": formato,
    }
    for nome, dados in arquivos.items():
        with open(os.path.join(destino, nome), "wb") as f:
            f.write(dados)
    # Simbolos sao artefato de desenvolvimento/teste, nao arquivo do
    # pendrive: ficam em .tmp/ e fora da publicacao.
    tmp = os.path.join(RAIZ, ".tmp")
    os.makedirs(tmp, exist_ok=True)
    with open(os.path.join(tmp, "simbolos.txt"), "w") as f:
        for rotulo, syms in (("COMMAND", sym_cmd), ("NUCLEO", sym_nuc),
                             ("BIOS", sym_bios),
                             ("CARREGADOR", sym_boot)):
            for nome in sorted(syms):
                f.write("%s %s %04X\n" % (rotulo, nome,
                                          syms[nome] & 0xFFFF))
        f.write("LAYOUT CMD_BASE %04X\n" % CMD_BASE)
        f.write("LAYOUT NUCLEO_BASE %04X\n" % nucleo_base)
        f.write("LAYOUT BIOS_BASE %04X\n" % bios_base)
        f.write("LAYOUT PILHA %04X\n" % pilha)
    antigo = os.path.join(destino, "simbolos.txt")
    if os.path.exists(antigo):
        os.remove(antigo)
    print("COMMAND.COM %d bytes em $%04X (CRC32 %08x)" %
          (len(command), CMD_BASE, zlib.crc32(command)))
    print("nucleo      %d bytes em $%04X" % (len(nucleo), nucleo_base))
    print("BIOS        %d bytes em $%04X" % (len(bios), bios_base))
    print("pilha       $%04X (fim do sistema $%04X)" % (pilha, fim))
    print("MSCDOS.SYS  %d bytes (CRC32 %08x)" %
          (len(cabecalho) + len(imagem),
           zlib.crc32(cabecalho + imagem)))
    print("FORMAT.COM  %d bytes (CRC32 %08x)" %
          (len(formato), zlib.crc32(formato)))
    print("carregador  %d bytes montados p/ conferencia "
          "(residente %d bytes; sem binario gerado)" %
          (len(carregador), residente))
    print("sobra acima da pilha: %d bytes" % (0x10000 - pilha))
    return 0


if __name__ == "__main__":
    sys.exit(main())
