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
# Exercise the real bundled loader, PNG, JPEG, PDF and OCR before publishing.
testdir=$(mktemp -d)
cd "$testdir"
/usr/bin/python3 - <<'PY'
from PIL import Image, ImageDraw
im = Image.new('RGB', (500, 240), 'white')
ImageDraw.Draw(im).rectangle((10,10,90,90), fill='black')
for fmt in ('png', 'jpg', 'pdf'):
    im.save('test.' + fmt)
PY
for ext in png jpg pdf; do
    cp "test.$ext" source
    bash "$out/inspect.sh" "$out" "$ext"
    if [[ $ext == pdf ]]; then
        test -s page-1.jpg
        grep -Eq '^[0-9]+ [0-9]+$' dimensions
    else
        test -s clean
        mv clean "result.$ext"
    fi
done
printf 'invalid' > source
if bash "$out/inspect.sh" "$out" png; then exit 1; fi
