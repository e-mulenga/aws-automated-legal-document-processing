# Synthetic sample data

All files are **fictional and synthetic**. Names, case numbers and amounts are invented. They contain no real
personal or legal information. Do not upload real client documents to a development environment.

| File | Intended classification |
|---|---|
| `synthetic-contract.txt` | NDA (rule set scores NDA above CONTRACT) |
| `synthetic-affidavit.txt` | AFFIDAVIT |
| `synthetic-court-filing.txt` | COURT_FILING |
| `synthetic-invoice.txt` | INVOICE_OR_FEE_NOTE |

Textract needs PDF/PNG/JPEG/TIFF. Convert with `python3 scripts/generate-sample-pdfs.py` (pure Python, no dependencies).
