#!/usr/bin/env python3
# Monta MSCDOS.SYS, COMMAND.COM e FORMAT.COM do MSC-DOS e valida a
# montagem do carregador de boot compartilhado.
# Preparado por Marcelo Coelho Silva.
#
# O carregador (src/carregador-boot.asm) vive num banco da flash da
# ROM B e depende de pontos de integracao ainda nao fechados
# (ROMB_PRINT/ROMB_TECLA). O build apenas o monta com enderecos de
# teste nao nulos e confere tamanho/residente: nenhum binario do
# carregador e gerado para nao parecer utilizavel antes da integracao.
#
# Layout gerado: COMMAND.COM residente em $DC00, nucleo logo depois,
# BIOS logo depois do nucleo, pilha do sistema no topo. Os enderecos
# exatos vao no cabecalho do MSCDOS.SYS e sao lidos pelo carregador
# de boot; a area de programas $0100-$DBFF nao muda.
#
# Cabecalho do MSCDOS.SYS (18 bytes):
#   0-7   assinatura "MSCDOS" + zeros
#   8     versao do formato (1)
#   9-10  endereco de carga (base do nucleo), LE
#   11-12 tamanho da imagem (nucleo+BIOS), LE
#   13-14 soma de 16 bits da imagem, LE
#   15-16 endereco de entrada (base da BIOS), LE
#   17    reservado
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
    imagem = nucleo + bios
    soma = sum(imagem) & 0xFFFF
    cabecalho = struct.pack("<8sBHHHHB", b"MSCDOS\x00\x00", 1,
                            nucleo_base, len(imagem), soma,
                            bios_base, 0)
    assert len(cabecalho) == 18, len(cabecalho)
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
