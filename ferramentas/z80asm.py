#!/usr/bin/env python3
# Montador Z80 minimo do projeto MSC-DOS.
# Preparado por Marcelo Coelho Silva.
#
# Suporta o subconjunto de instrucoes usado nas fontes do MSC-DOS:
# ORG/EQU/DB/DW/DS/INCLUDE/END, rotulos, expressoes com + - * / ( )
# e simbolos, literais $hex, %bin, 0xhex, decimal e 'c'.
# Uso: z80asm.py fonte.asm -o saida.bin [--org N] [--define NOME=VALOR]
#      [--simbolos saida.sym]
import argparse
import re
import sys

REGS = {"b": 0, "c": 1, "d": 2, "e": 3, "h": 4, "l": 5, "(hl)": 6, "a": 7}
RP = {"bc": 0, "de": 1, "hl": 2, "sp": 3}
RP2 = {"bc": 0, "de": 1, "hl": 2, "af": 3}
CONDS = {"nz": 0, "z": 1, "nc": 2, "c": 3, "po": 4, "pe": 5, "p": 6, "m": 7}
ALU = {"add": 0, "adc": 1, "sub": 2, "sbc": 3, "and": 4, "xor": 5, "or": 6, "cp": 7}
CBROT = {"rlc": 0, "rrc": 1, "rl": 2, "rr": 3, "sla": 4, "sra": 5, "sll": 6, "srl": 7}


class AsmError(Exception):
    pass


def strip_comment(line):
    out = []
    i = 0
    while i < len(line):
        ch = line[i]
        if ch == '"':
            j = line.find('"', i + 1)
            if j < 0:
                raise AsmError("aspas nao fechadas: " + line)
            out.append(line[i:j + 1])
            i = j + 1
        elif ch == "'":
            # literal de caractere 'c' (um so caractere)
            if i + 2 < len(line) and line[i + 2] == "'":
                out.append(line[i:i + 3])
                i += 3
            else:
                out.append(ch)
                i += 1
        elif ch == ";":
            break
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def split_operands(s):
    parts, depth, cur, in_str = [], 0, "", False
    i = 0
    while i < len(s):
        ch = s[i]
        if not in_str and ch == "'" and i + 2 < len(s) and s[i + 2] == "'":
            cur += s[i:i + 3]
            i += 3
            continue
        i += 1
        if ch == '"':
            in_str = not in_str
            cur += ch
        elif not in_str and ch == "(":
            depth += 1
            cur += ch
        elif not in_str and ch == ")":
            depth -= 1
            cur += ch
        elif not in_str and ch == "," and depth == 0:
            parts.append(cur.strip())
            cur = ""
        else:
            cur += ch
    if cur.strip() != "":
        parts.append(cur.strip())
    return parts


class Assembler:
    def __init__(self, defines=None):
        self.symbols = dict(defines or {})
        self.pc = 0
        self.origin = None
        self.data = bytearray()
        self.base = None
        self.pass_no = 1
        self.listing = []

    # ---------- expressoes ----------
    def eval_expr(self, expr, pc=None):
        expr = expr.strip()
        if not expr:
            raise AsmError("expressao vazia")
        # literais de caractere
        expr = re.sub(r"'(.)'", lambda m: str(ord(m.group(1))), expr)
        # $hex -> 0xhex ; $ sozinho = pc atual
        expr = re.sub(r"\$([0-9a-fA-F]+)",
                      lambda m: str(int(m.group(1), 16)), expr)
        expr = expr.replace("$", str(self.pc if pc is None else pc))
        expr = re.sub(r"%([01]+)", lambda m: str(int(m.group(1), 2)), expr)
        expr = re.sub(r"\b0[xX]([0-9a-fA-F]+)",
                      lambda m: str(int(m.group(1), 16)), expr)
        expr = re.sub(r"\b([0-9][0-9a-fA-F]*)[hH]\b",
                      lambda m: str(int(m.group(1), 16)), expr)
        # simbolos
        def repl(m):
            name = m.group(0)
            if name in self.symbols:
                return str(self.symbols[name])
            if self.pass_no < 4:
                return "0"
            raise AsmError("simbolo desconhecido: " + name)
        expr2 = re.sub(r"[A-Za-z_][A-Za-z0-9_]*", repl, expr)
        if not re.fullmatch(r"[0-9xXa-fA-F\+\-\*/\(\)<>&\|\^~ ]+", expr2):
            raise AsmError("expressao invalida: %r" % expr)
        return eval(expr2, {"__builtins__": {}}, {})

    def emit(self, *bs):
        for b in bs:
            if self.base is None:
                self.base = self.pc
                if self.origin is None:
                    self.origin = self.pc
            off = self.pc - self.base
            if off < 0:
                raise AsmError("ORG para tras nao suportado")
            while len(self.data) <= off:
                self.data.append(0)
            self.data[off] = b & 0xFF
            self.pc += 1

    def emit16(self, v):
        self.emit(v & 0xFF, (v >> 8) & 0xFF)

    # ---------- operandos ----------
    @staticmethod
    def norm(op):
        return re.sub(r"\s+", "", op.strip().lower())

    def is_mem(self, op):
        n = self.norm(op)
        return n.startswith("(") and n.endswith(")")

    def mem_inner(self, op):
        return op.strip()[1:-1].strip()

    def index_op(self, op):
        """(ix+d)/(iy-d) -> (prefixo, deslocamento) ou None."""
        n = self.norm(op)
        m = re.fullmatch(r"\((ix|iy)([+-].+)?\)", n)
        if not m:
            return None
        prefix = 0xDD if m.group(1) == "ix" else 0xFD
        disp = self.eval_expr(m.group(2)) if m.group(2) else 0
        return prefix, disp

    def rel8(self, destino, raw):
        desloc = destino - (self.pc + 2)
        if self.pass_no == 4 and not -128 <= desloc <= 127:
            raise AsmError("salto relativo fora de alcance: " + raw)
        return desloc & 0xFF

    # ---------- instrucoes ----------
    def assemble_instr(self, mnem, ops, raw):
        m = mnem.lower()
        nops = [self.norm(o) for o in ops]

        def val(o):
            return self.eval_expr(o)

        # sem operandos
        simple = {"nop": 0x00, "halt": 0x76, "di": 0xF3, "ei": 0xFB,
                  "exx": 0xD9, "rlca": 0x07, "rrca": 0x0F, "rla": 0x17,
                  "rra": 0x1F, "daa": 0x27, "cpl": 0x2F, "scf": 0x37,
                  "ccf": 0x3F, "neg": None, "reti": None, "retn": None,
                  "ldir": None, "lddr": None, "ldi": None, "ldd": None,
                  "cpir": None, "cpdr": None, "cpi": None, "cpd": None,
                  "inir": None, "otir": None, "indr": None, "otdr": None,
                  "ini": None, "outi": None, "ind": None, "outd": None}
        if m in simple and not ops:
            if m == "neg":
                self.emit(0xED, 0x44)
            elif m == "reti":
                self.emit(0xED, 0x4D)
            elif m == "retn":
                self.emit(0xED, 0x45)
            elif m in ("ldir", "lddr", "ldi", "ldd", "cpir", "cpdr",
                       "cpi", "cpd", "inir", "otir", "indr", "otdr",
                       "ini", "outi", "ind", "outd"):
                code = {"ldi": 0xA0, "ldir": 0xB0, "ldd": 0xA8, "lddr": 0xB8,
                        "cpi": 0xA1, "cpir": 0xB1, "cpd": 0xA9, "cpdr": 0xB9,
                        "ini": 0xA2, "inir": 0xB2, "ind": 0xAA, "indr": 0xBA,
                        "outi": 0xA3, "otir": 0xB3, "outd": 0xAB,
                        "otdr": 0xBB}[m]
                self.emit(0xED, code)
            else:
                self.emit(simple[m])
            return

        if m == "im" and len(ops) == 1:
            self.emit(0xED, {0: 0x46, 1: 0x56, 2: 0x5E}[val(ops[0])])
            return
        if m == "rst" and len(ops) == 1:
            v = val(ops[0])
            if v % 8 or v > 0x38:
                raise AsmError("rst invalido: " + raw)
            self.emit(0xC7 | v)
            return
        if m == "djnz" and len(ops) == 1:
            self.emit(0x10, self.rel8(val(ops[0]), raw))
            return
        if m == "jr":
            if len(ops) == 1:
                self.emit(0x18, self.rel8(val(ops[0]), raw))
            elif len(ops) == 2 and nops[0] in ("nz", "z", "nc", "c"):
                code = {"nz": 0x20, "z": 0x28, "nc": 0x30, "c": 0x38}[nops[0]]
                self.emit(code, self.rel8(val(ops[1]), raw))
            else:
                raise AsmError("jr invalido: " + raw)
            return
        if m in ("jp", "call"):
            base = 0xC3 if m == "jp" else 0xCD
            if m == "jp" and len(ops) == 1 and nops[0] in ("(hl)", "(ix)", "(iy)"):
                if nops[0] == "(hl)":
                    self.emit(0xE9)
                else:
                    self.emit(0xDD if nops[0] == "(ix)" else 0xFD, 0xE9)
                return
            if len(ops) == 1:
                self.emit(base)
                self.emit16(val(ops[0]))
            elif len(ops) == 2 and nops[0] in CONDS:
                self.emit((0xC2 if m == "jp" else 0xC4) | (CONDS[nops[0]] << 3))
                self.emit16(val(ops[1]))
            else:
                raise AsmError(m + " invalido: " + raw)
            return
        if m == "ret":
            if not ops:
                self.emit(0xC9)
            elif len(ops) == 1 and nops[0] in CONDS:
                self.emit(0xC0 | (CONDS[nops[0]] << 3))
            else:
                raise AsmError("ret invalido: " + raw)
            return
        if m in ("push", "pop") and len(ops) == 1:
            if nops[0] in RP2:
                self.emit((0xC5 if m == "push" else 0xC1) | (RP2[nops[0]] << 4))
            elif nops[0] in ("ix", "iy"):
                self.emit(0xDD if nops[0] == "ix" else 0xFD,
                          0xE5 if m == "push" else 0xE1)
            else:
                raise AsmError(m + " invalido: " + raw)
            return
        if m == "ex" and len(ops) == 2:
            pair = (nops[0], nops[1])
            if pair == ("de", "hl"):
                self.emit(0xEB)
            elif pair == ("af", "af'") or pair == ("af", "af"):
                self.emit(0x08)
            elif pair == ("(sp)", "hl"):
                self.emit(0xE3)
            elif pair == ("(sp)", "ix"):
                self.emit(0xDD, 0xE3)
            elif pair == ("(sp)", "iy"):
                self.emit(0xFD, 0xE3)
            else:
                raise AsmError("ex invalido: " + raw)
            return
        if m in ("inc", "dec") and len(ops) == 1:
            o = nops[0]
            idx = self.index_op(ops[0])
            if o in REGS:
                self.emit((0x04 if m == "inc" else 0x05) | (REGS[o] << 3))
            elif o in RP:
                self.emit((0x03 if m == "inc" else 0x0B) | (RP[o] << 4))
            elif o in ("ix", "iy"):
                self.emit(0xDD if o == "ix" else 0xFD,
                          0x23 if m == "inc" else 0x2B)
            elif idx:
                self.emit(idx[0], 0x34 if m == "inc" else 0x35, idx[1])
            elif o in ("ixh", "ixl", "iyh", "iyl"):
                pfx = 0xDD if o.startswith("ix") else 0xFD
                r = 4 if o.endswith("h") else 5
                self.emit(pfx, (0x04 if m == "inc" else 0x05) | (r << 3))
            else:
                raise AsmError(m + " invalido: " + raw)
            return
        if m == "add" and len(ops) == 2 and nops[0] in ("hl", "ix", "iy"):
            src = nops[1]
            if nops[0] == "hl" and src in RP:
                self.emit(0x09 | (RP[src] << 4))
            elif nops[0] in ("ix", "iy") and src in ("bc", "de", "sp", nops[0]):
                code = {"bc": 0, "de": 1, nops[0]: 2, "sp": 3}[src]
                self.emit(0xDD if nops[0] == "ix" else 0xFD, 0x09 | (code << 4))
            else:
                raise AsmError("add invalido: " + raw)
            return
        if m in ("adc", "sbc") and len(ops) == 2 and nops[0] == "hl" and nops[1] in RP:
            self.emit(0xED, (0x4A if m == "adc" else 0x42) | (RP[nops[1]] << 4))
            return
        if m in ALU:
            # add/adc/sbc com A explicito ou implicito; demais so fonte
            if len(ops) == 2:
                if nops[0] != "a":
                    raise AsmError(m + " invalido: " + raw)
                src, srcn = ops[1], nops[1]
            elif len(ops) == 1:
                src, srcn = ops[0], nops[0]
            else:
                raise AsmError(m + " invalido: " + raw)
            idx = self.index_op(src)
            if srcn in REGS:
                self.emit(0x80 | (ALU[m] << 3) | REGS[srcn])
            elif idx:
                self.emit(idx[0], 0x86 | (ALU[m] << 3), idx[1])
            elif srcn in ("ixh", "ixl", "iyh", "iyl"):
                pfx = 0xDD if srcn.startswith("ix") else 0xFD
                r = 4 if srcn.endswith("h") else 5
                self.emit(pfx, 0x80 | (ALU[m] << 3) | r)
            else:
                self.emit(0xC6 | (ALU[m] << 3), val(src))
            return
        if m in CBROT and len(ops) == 1:
            idx = self.index_op(ops[0])
            if nops[0] in REGS:
                self.emit(0xCB, (CBROT[m] << 3) | REGS[nops[0]])
            elif idx:
                self.emit(idx[0], 0xCB, idx[1], (CBROT[m] << 3) | 6)
            else:
                raise AsmError(m + " invalido: " + raw)
            return
        if m in ("bit", "res", "set") and len(ops) == 2:
            b = val(ops[0])
            idx = self.index_op(ops[1])
            base = {"bit": 0x40, "res": 0x80, "set": 0xC0}[m] | (b << 3)
            if nops[1] in REGS:
                self.emit(0xCB, base | REGS[nops[1]])
            elif idx:
                self.emit(idx[0], 0xCB, idx[1], base | 6)
            else:
                raise AsmError(m + " invalido: " + raw)
            return
        if m == "in" and len(ops) == 2:
            if nops[0] == "a" and self.is_mem(ops[1]):
                self.emit(0xDB, val(self.mem_inner(ops[1])))
            elif nops[0] in REGS and nops[0] != "(hl)" and nops[1] == "(c)":
                self.emit(0xED, 0x40 | (REGS[nops[0]] << 3))
            elif nops[0] == "f" and nops[1] == "(c)":
                self.emit(0xED, 0x70)
            else:
                raise AsmError("in invalido: " + raw)
            return
        if m == "out" and len(ops) == 2:
            if self.is_mem(ops[0]) and nops[1] == "a":
                self.emit(0xD3, val(self.mem_inner(ops[0])))
            elif nops[0] == "(c)" and nops[1] in REGS and nops[1] != "(hl)":
                self.emit(0xED, 0x41 | (REGS[nops[1]] << 3))
            elif nops[0] == "(c)" and nops[1] in ("0",):
                self.emit(0xED, 0x71)
            else:
                raise AsmError("out invalido: " + raw)
            return
        if m == "ld" and len(ops) == 2:
            self.assemble_ld(ops, nops, raw)
            return
        raise AsmError("instrucao nao suportada: " + raw)

    def assemble_ld(self, ops, nops, raw):
        dst, src = ops
        dn, sn = nops

        def val(o):
            return self.eval_expr(o)

        didx, sidx = self.index_op(dst), self.index_op(src)
        # ld r,r' / ld r,(hl) / ld (hl),r
        if dn in REGS and sn in REGS:
            if dn == "(hl)" and sn == "(hl)":
                raise AsmError("ld (hl),(hl) = halt: " + raw)
            self.emit(0x40 | (REGS[dn] << 3) | REGS[sn])
            return
        # ld r,(ix+d) ; ld (ix+d),r ; ld (ix+d),n
        if dn in REGS and dn != "(hl)" and sidx:
            self.emit(sidx[0], 0x46 | (REGS[dn] << 3), sidx[1])
            return
        if didx and sn in REGS and sn != "(hl)":
            self.emit(didx[0], 0x70 | REGS[sn], didx[1])
            return
        if didx:
            self.emit(didx[0], 0x36, didx[1], val(src))
            return
        # ld a,(bc)/(de)/(nn)
        if dn == "a" and self.is_mem(src):
            inn = self.norm(self.mem_inner(src))
            if inn == "bc":
                self.emit(0x0A)
            elif inn == "de":
                self.emit(0x1A)
            else:
                self.emit(0x3A)
                self.emit16(val(self.mem_inner(src)))
            return
        # ld r,n ; ld (hl),n
        if dn in REGS:
            self.emit(0x06 | (REGS[dn] << 3), val(src))
            return
        # ld ixh/ixl/iyh/iyl, r/n e inverso
        half = ("ixh", "ixl", "iyh", "iyl")
        if dn in half and sn in ("b", "c", "d", "e", "a") + half:
            pfx = 0xDD if dn.startswith("ix") else 0xFD
            r = 4 if dn.endswith("h") else 5
            s = REGS[sn] if sn in REGS else (4 if sn.endswith("h") else 5)
            self.emit(pfx, 0x40 | (r << 3) | s)
            return
        if dn in half:
            pfx = 0xDD if dn.startswith("ix") else 0xFD
            r = 4 if dn.endswith("h") else 5
            self.emit(pfx, 0x06 | (r << 3), val(src))
            return
        if sn in half and dn in ("b", "c", "d", "e", "a"):
            pfx = 0xDD if sn.startswith("ix") else 0xFD
            s = 4 if sn.endswith("h") else 5
            self.emit(pfx, 0x40 | (REGS[dn] << 3) | s)
            return
        if dn == "sp" and sn in ("hl", "ix", "iy"):
            if sn == "hl":
                self.emit(0xF9)
            else:
                self.emit(0xDD if sn == "ix" else 0xFD, 0xF9)
            return
        # ld rr,nn ; ld ix/iy,nn
        if dn in RP:
            if self.is_mem(src):
                inner = self.norm(self.mem_inner(src))
                if dn == "hl":
                    self.emit(0x2A)
                else:
                    self.emit(0xED, 0x4B | (RP[dn] << 4))
                self.emit16(val(self.mem_inner(src)))
            else:
                self.emit(0x01 | (RP[dn] << 4))
                self.emit16(val(src))
            return
        if dn in ("ix", "iy"):
            pfx = 0xDD if dn == "ix" else 0xFD
            if self.is_mem(src):
                self.emit(pfx, 0x2A)
                self.emit16(val(self.mem_inner(src)))
            else:
                self.emit(pfx, 0x21)
                self.emit16(val(src))
            return
        if dn == "sp" and sn in ("hl", "ix", "iy"):
            if sn == "hl":
                self.emit(0xF9)
            else:
                self.emit(0xDD if sn == "ix" else 0xFD, 0xF9)
            return
        # ld (nn),rr/ix/iy/a
        if self.is_mem(dst):
            inner = self.mem_inner(dst)
            inn = self.norm(inner)
            if inn in ("bc", "de"):
                if sn == "a":
                    self.emit(0x02 if inn == "bc" else 0x12)
                    return
                raise AsmError("ld invalido: " + raw)
            if inn == "hl":
                raise AsmError("ld (hl),... ja tratado: " + raw)
            if sn == "a":
                self.emit(0x32)
                self.emit16(val(inner))
            elif sn == "hl":
                self.emit(0x22)
                self.emit16(val(inner))
            elif sn in RP:
                self.emit(0xED, 0x43 | (RP[sn] << 4))
                self.emit16(val(inner))
            elif sn in ("ix", "iy"):
                self.emit(0xDD if sn == "ix" else 0xFD, 0x22)
                self.emit16(val(inner))
            else:
                raise AsmError("ld invalido: " + raw)
            return
        # ld a,(bc)/(de)/(nn)
        if dn == "a" and self.is_mem(src):
            inn = self.norm(self.mem_inner(src))
            if inn == "bc":
                self.emit(0x0A)
            elif inn == "de":
                self.emit(0x1A)
            else:
                self.emit(0x3A)
                self.emit16(val(self.mem_inner(src)))
            return
        if dn == "a" and sn == "i":
            self.emit(0xED, 0x57)
            return
        if dn == "a" and sn == "r":
            self.emit(0xED, 0x5F)
            return
        if dn == "i" and sn == "a":
            self.emit(0xED, 0x47)
            return
        if dn == "r" and sn == "a":
            self.emit(0xED, 0x4F)
            return
        raise AsmError("ld invalido: " + raw)

    # ---------- fonte ----------
    def process(self, lines, filename):
        for lineno, raw_line in lines:
            try:
                self.process_line(raw_line)
            except AsmError as e:
                raise AsmError("%s:%d: %s" % (filename, lineno, e))

    def process_line(self, raw_line):
        line = strip_comment(raw_line).rstrip()
        if not line.strip():
            return
        # rotulo(s)
        while True:
            m = re.match(r"^([A-Za-z_][A-Za-z0-9_]*):\s*(.*)$", line)
            if not m:
                break
            name, line = m.group(1), m.group(2)
            # rotulos sao recalculados em cada passagem: um DS cujo
            # tamanho depende de EQU futuro pode deslocar o que segue
            self.symbols[name] = self.pc
            if not line.strip():
                return
        # NOME EQU valor / NOME: EQU ja tratado acima sem dois pontos
        m = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)\s+(equ|=)\s+(.+)$",
                     line.strip(), re.IGNORECASE)
        if m:
            name = m.group(1)
            # define de linha de comando tem prioridade sobre EQU;
            # reavalia em todas as passagens (EQU pode citar rotulo futuro)
            if getattr(self, "defines", None) and name in self.defines:
                self.symbols[name] = self.defines[name]
            else:
                self.symbols[name] = self.eval_expr(m.group(3))
            return
        parts = line.strip().split(None, 1)
        mnem = parts[0].lower()
        rest = parts[1] if len(parts) > 1 else ""
        if mnem == "org":
            self.pc = self.eval_expr(rest)
            if self.origin is None:
                self.origin = self.pc
            return
        if mnem == "end":
            return
        if mnem == "db":
            for item in split_operands(rest):
                item = item.strip()
                if item.startswith('"') and item.endswith('"'):
                    for ch in item[1:-1]:
                        self.emit(ord(ch))
                else:
                    self.emit(self.eval_expr(item))
            return
        if mnem == "dw":
            for item in split_operands(rest):
                self.emit16(self.eval_expr(item))
            return
        if mnem == "ds":
            items = split_operands(rest)
            count = self.eval_expr(items[0])
            fill = self.eval_expr(items[1]) if len(items) > 1 else 0
            for _ in range(count):
                self.emit(fill)
            return
        ops = split_operands(rest) if rest else []
        self.assemble_instr(mnem, ops, raw_line.strip())


def load_source(path, seen=None):
    """Le fonte expandindo INCLUDE (caminho relativo ao arquivo)."""
    import os
    seen = seen or set()
    lines = []
    with open(path, "r", encoding="utf-8") as f:
        for i, raw in enumerate(f, 1):
            m = re.match(r'\s*include\s+"([^"]+)"', raw, re.IGNORECASE)
            if m:
                inc = os.path.join(os.path.dirname(os.path.abspath(path)),
                                   m.group(1))
                if inc in seen:
                    continue
                seen.add(inc)
                lines.extend(load_source(inc, seen))
            else:
                lines.append((i, raw.rstrip("\n")))
    return lines


def assemble(path, defines=None):
    lines = load_source(path)
    asm = Assembler(defines)
    asm.defines = defines or {}
    for p in (1, 2, 3, 4):
        asm.pass_no = p
        asm.pc = 0
        asm.data = bytearray()
        asm.base = None
        asm.origin = None
        asm.process(lines, path)
    return asm


def main(argv=None):
    ap = argparse.ArgumentParser(description="Montador Z80 do MSC-DOS")
    ap.add_argument("fonte")
    ap.add_argument("-o", "--saida", required=True)
    ap.add_argument("--define", action="append", default=[],
                    help="NOME=VALOR (prioridade sobre EQU)")
    ap.add_argument("--simbolos", help="arquivo de simbolos a gravar")
    args = ap.parse_args(argv)
    defines = {}
    for d in args.define:
        name, _, value = d.partition("=")
        defines[name] = int(value, 0)
    try:
        asm = assemble(args.fonte, defines)
    except AsmError as e:
        print("erro: %s" % e, file=sys.stderr)
        return 1
    with open(args.saida, "wb") as f:
        f.write(asm.data)
    if args.simbolos:
        with open(args.simbolos, "w", encoding="utf-8") as f:
            for name in sorted(asm.symbols):
                f.write("%s %04X\n" % (name, asm.symbols[name] & 0xFFFF))
    print("%s: origem $%04X, %d bytes" % (args.saida, asm.origin or 0,
                                          len(asm.data)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
