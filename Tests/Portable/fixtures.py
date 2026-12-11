"""Generate synthetic fixtures locally. No client or copyrighted plan data."""
import pathlib, sys, io, shutil
from reportlab.pdfgen import canvas
from reportlab.lib.utils import ImageReader
from PIL import Image, ImageDraw

root = pathlib.Path(sys.argv[1])
root.mkdir(parents=True, exist_ok=True)

def vector(path, order, version, *, extra_changes=False):
    c = canvas.Canvas(str(path), pagesize=(840,594), invariant=1)
    for sheet in order:
        c.setFont("Helvetica", 12)
        c.drawString(650, 37, "Sheet "+sheet)
        c.drawString(62, 37, "SYNTHETIC TEST PLAN")
        c.setLineWidth(4)
        c.rect(95,102,625,405)
        for x in ([261,439,592] if sheet == "A-101" else [316,515]):
            c.line(x,102,x,335)
        for y in ([232,335,419] if sheet == "A-101" else [201,306,442]):
            c.line(95,y,720,y)
        for row in range(3):
            for col in range(4):
                x, y = 116+145*col, 120+105*row
                c.setLineWidth(1)
                c.rect(x,y,46,24)
                c.drawString(x,y+30, f"{sheet[0]}{row+1}{col+1}")
        c.setLineWidth(2)
        if sheet == "A-101":
            if version == 1: c.rect(175,376,54,24)
            else: c.rect(175,376,75,24)
            if version == 2:
                c.line(477,355,477,405)
                if extra_changes:
                    for x, y in ((146, 264), (531, 444), (662, 188)):
                        c.rect(x, y, 22, 16)
        c.showPage()
    c.save()

vector(root/"Sample Plan REV-1.pdf", ["A-101","B-201"], 1)
vector(root/"Sample Plan REV-2.PDF", ["B-201","A-101"], 2)
if "--example-pair" in sys.argv[2:]:
    sys.exit(0)

sheets = [f"B-{n:03}" for n in range(1, 16)] + ["A-101"]
vector(root/"Drawing Set REV-1.pdf", sheets + ["B-201"], 1)
vector(root/"Drawing Set REV-2.pdf", sheets, 2, extra_changes=True)

# Thin pages keep the test for a generated report above 250 pages inexpensive.
bulk_old = root/"Long Set REV-1.pdf"
bulk = canvas.Canvas(str(bulk_old), pagesize=(840, 8), invariant=1)
for _ in range(234):
    bulk.showPage()
bulk.save()
shutil.copyfile(bulk_old, root/"Long Set REV-2.pdf")


def scan(path, changed):
    image = Image.new("L", (840,594),255)
    d = ImageDraw.Draw(image)
    d.rectangle((95,85,720,490),outline=0,width=5)
    for x in [220,360,540]:
        d.line((x,85,x,490),fill=0,width=4)
    for y in [202,318,420]:
        d.line((95,y,720,y),fill=0,width=4)
    for x in [125,255,425,586]:
        for y in [110,220,350,435]:
            d.rectangle((x,y,x+51,y+19),outline=5,width=2)
    if changed: d.rectangle((565,250,650,293),outline=0,width=5)
    b = io.BytesIO()
    image.save(b, "PNG"); b.seek(0)
    c = canvas.Canvas(str(path),pagesize=(840,594),invariant=1)
    c.drawString(670,46,"Sheet S-001")
    c.drawImage(ImageReader(b),0,59,840,535)
    c.save()

scan(root/"Scan REV-1.pdf", False)
scan(root/"Scan REV-2.pdf", True)
(root/"Invalid PDF.pdf").write_text("Invalid PDF", encoding="utf-8")
