#!/bin/bash
# Run only in the isolated x86-64 Ubuntu build job. Package the distro tools and matching loader.
set -euo pipefail
mkdir -p "$1"
out=$(realpath "$1")
cp "$(dirname "$0")/inspect.sh" "$out"
cp -L /lib64/ld-linux-x86-64.so.2 /usr/share/tesseract-ocr/*/tessdata/eng.traineddata "$out/"
for tool in pdfinfo pdftoppm pdftotext pngtopam jpegtopnm pnmtopng pnmtojpeg tesseract; do
    exe=$(command -v "$tool")
    cp -L "$exe" "$out/$tool"
    ldd "$exe" | awk '$2 == "=>" && $3 ~ /^\// {print $3}' | while read -r lib; do
        cp -L "$lib" "$out/"
    done
done
mkdir -p "$out/licenses"
dpkg-query -W > "$out/licenses/packages.txt"
for file in /usr/share/doc/*/copyright; do
    if [[ -f $file ]]; then cp -L "$file" "$out/licenses/$(basename "$(dirname "$file")").txt"; fi
done
# Match the API's fresh working directory, environment and process timeout.
# Require valid rebuilt pixels and an explicit rejection for bad input.
/usr/bin/python3 - "$out" <<'PY'
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from PIL import Image, ImageDraw, ImageFont

root = Path(sys.argv[1])
image = Image.new("RGB", (500, 240), "white")
ImageDraw.Draw(image).rectangle((10, 10, 90, 90), fill="black")

def verify_pixels(path, fmt, size):
    with Image.open(path) as rebuilt:
        rebuilt.load()
        if rebuilt.format != fmt or rebuilt.size != size:
            raise RuntimeError("Unexpected output format or size")
        low, high = rebuilt.convert("L").getextrema()
        if low >= 64 or high <= 192:
            raise RuntimeError("Rebuilt image lost the test pattern")

# Synthetic values only. The leading 1 keeps the unmasked fixture outside Aadhaar's range.
def identifier(masked):
    sample = Image.new("RGB", (1100, 260), "white")
    font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf", 86)
    digits = "XXXX XXXX 6789" if masked else "1234 5678 6789"
    ImageDraw.Draw(sample).text((100, 65), digits, fill="black", font=font)
    return sample

def inspect(case, ext, expected):
    with TemporaryDirectory() as directory:
        work = Path(directory)
        source = work / "source"
        bundle = root
        if case == "ocr-unavailable":
            # Represent an unavailable native engine without touching the packaged binaries.
            bundle = work / "incomplete"
            bundle.mkdir()
            for tool in root.iterdir():
                if tool.name != "tesseract":
                    (bundle / tool.name).symlink_to(tool)
        if case in ("unmasked", "masked", "ocr-unavailable"):
            sample = identifier(case == "masked")
            count = 1
            sample.save(source, format={"pdf": "PDF", "jpg": "JPEG", "png": "PNG"}[ext])
        elif case == "malformed":
            source.write_bytes(b"invalid")
        elif ext == "pdf":
            count = 51 if case == "over-limit" else 2
            image.save(source, format="PDF", save_all=True,
                       append_images=[image.copy() for _ in range(count - 1)])
        else:
            image.save(source, format="PNG" if ext == "png" else "JPEG")
        result = subprocess.run(
            ["/bin/bash", bundle / "inspect.sh", bundle, ext],
            cwd=work, env={"PATH": "/usr/bin:/bin"}, timeout=36, check=False)
        if result.returncode != expected:
            raise RuntimeError(f"{case} {ext} returned {result.returncode}, expected {expected}")
        if case in ("masked", "unmasked"):
            words = (work / "words").read_text()
            if "6789" not in words:
                raise RuntimeError("OCR did not recognize the synthetic suffix")
        if expected and ((work / "clean").exists() or list(work.glob("page-*.jpg"))):
            raise RuntimeError("Rejected fixture produced a publishable file")
        if expected == 0 and ext == "pdf":
            pages = (work / "dimensions").read_text().splitlines()
            if len(pages) != count:
                raise RuntimeError("Wrong page count")
            for index, line in enumerate(pages, start=1):
                width, height = map(int, line.split(" "))
                if not (0 < width <= 2048 and 0 < height <= 2048):
                    raise RuntimeError("Unsupported page dimensions")
                verify_pixels(work / f"page-{index}.jpg", "JPEG", (width, height))
        elif expected == 0:
            verify_pixels(work / "clean", "PNG" if ext == "png" else "JPEG",
                          sample.size if case == "masked" else image.size)
        print(f"PASS {case} {ext} exit {expected}", flush=True)

for extension in ("png", "jpg", "jpeg", "pdf"):
    inspect("valid", extension, 0)
    inspect("malformed", extension, 22)
inspect("over-limit", "pdf", 22)
for extension in ("png", "jpg", "pdf"):
    inspect("unmasked", extension, 22)
    inspect("masked", extension, 0)
inspect("ocr-unavailable", "png", 23)
PY
