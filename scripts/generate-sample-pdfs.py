#!/usr/bin/env python3
"""Convert sample-data/*.txt into minimal text PDFs (pure Python, no dependencies)."""
import pathlib

def esc(s): return s.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")

def make_pdf(lines):
    content = "BT /F1 11 Tf 50 780 Td 14 TL\n" + "\n".join(f"({esc(l[:100])}) '" for l in lines) + "\nET"
    objs = ["<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>",
            f"<< /Length {len(content)} >>\nstream\n{content}\nendstream", "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"]
    out, offs = b"%PDF-1.4\n", []
    for i, o in enumerate(objs, 1):
        offs.append(len(out)); out += f"{i} 0 obj\n{o}\nendobj\n".encode()
    xref = len(out)
    out += f"xref\n0 {len(objs)+1}\n0000000000 65535 f \n".encode()
    for o in offs: out += f"{o:010d} 00000 n \n".encode()
    out += f"trailer\n<< /Size {len(objs)+1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode()
    return out

root = pathlib.Path(__file__).resolve().parent.parent / "sample-data"
for t in sorted(root.glob("*.txt")):
    (root / (t.stem + ".pdf")).write_bytes(make_pdf(t.read_text().splitlines()))
    print("wrote", t.stem + ".pdf")
