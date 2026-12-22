#!/usr/bin/env python3
"""Tworzy dwa profile ICC dla Lenovo T24i-10: wierny (gamma 2.2) i OLED (te same biel i szarości, żywsze kolory)."""
import struct, sys, pathlib

BIEL = (0xF6D6, 0x10000, 0xD32D)
BARWY = [(0x7016, 0x3944, 0x03A3), (0x621A, 0xB763, 0x1909), (0x24A7, 0x0F58, 0xB680)]  # R, G, B wg EDID monitora
CHAD = bytes.fromhex("00010bb700000596fffff3570000072 90000fdd7fffffbb7fffffda6000003da0000c0f6".replace(" ", ""))

def tekst(t):
    b = t.encode("utf-16-be")
    return b"mluc" + struct.pack(">4I", 0, 1, 12, 0x656E5553) + struct.pack(">2I", len(b), 28) + b

def xyz(v): return b"XYZ " + bytes(4) + struct.pack(">3i", *v)

def nasyc(n):
    """Deklaruje węższe barwy podstawowe, więc macOS mocniej nasyca kolory. Suma (biel) się nie zmienia."""
    w = [sum(b[i] for b in BARWY) for i in range(3)]
    return [tuple(round(b[i] / n + (1 - 1 / n) * b[1] / w[1] * w[i]) for i in range(3)) for b in BARWY]

def profil(nazwa, barwy):
    gamma = b"para" + struct.pack(">IHHi", 0, 0, 0, round(2.2 * 65536))
    tagi = [(b"desc", tekst(nazwa)), (b"cprt", tekst("Public domain (CC0)")), (b"wtpt", xyz(BIEL)),
            *[(t, xyz(v)) for t, v in zip((b"rXYZ", b"gXYZ", b"bXYZ"), barwy)],
            *[(t, gamma) for t in (b"rTRC", b"gTRC", b"bTRC")], (b"chad", b"sf32" + bytes(4) + CHAD)]
    dane, tabela, baza = b"", b"", 132 + 12 * len(tagi)
    for t, v in tagi:
        tabela += struct.pack(">4sII", t, baza + len(dane), len(v))
        dane += v + bytes(-len(v) % 4)
    nagl = struct.pack(">I4sI4s4s4s6H4s4s", baza + len(dane), bytes(4), 0x04000000, b"mntr", b"RGB ", b"XYZ ",
                       2026, 1, 1, 0, 0, 0, b"acsp", b"APPL")
    nagl += bytes(68 - len(nagl)) + struct.pack(">3i", 0xF6D6, 0x10000, 0xD32D)
    return nagl.ljust(128, b"\0") + struct.pack(">I", len(tagi)) + tabela + dane

cel = pathlib.Path(sys.argv[1]).expanduser(); cel.mkdir(parents=True, exist_ok=True)
(cel / "T24i-10-jak-Mac.icc").write_bytes(profil("T24i-10 jak Mac (2.2)", BARWY))
(cel / "T24i-10-OLED.icc").write_bytes(profil("T24i-10 OLED", nasyc(1.15)))
