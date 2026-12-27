#!/bin/bash
# Called inside a new private directory with a fixed input path and no app settings.
set -euo pipefail
umask 077
export LC_ALL=C TMPDIR="$PWD" OMP_THREAD_LIMIT=1
ulimit -c 0 -t 15 -v 524288 -f 32768
root=$1
cp "$root/ld-linux-x86-64.so.2" ./loader
chmod 700 ./loader
run() {
    local name=$1
    shift
    ./loader --library-path "$root" "$root/$name" "$@"
}
check_text() {
    if grep -Eq '(^|[^0-9])([0-9][[:space:]-]*){11}[0-9]([^0-9]|$)' "$1"; then exit 22; else [[ $? == 1 ]]; fi
}
ocr() {
    # A failed OCR engine is a service failure, distinct from rejected content.
    run tesseract pixels.pnm stdout --tessdata-dir "$root" -l eng > words || exit 23
    check_text words
}
case "$2" in
    pdf)
        run pdfinfo source > info || exit 22
        grep -Eq '^Encrypted: +no' info || exit 22
        count=$(awk '/^Pages:/ {print $2}' info)
        [[ $count =~ ^[0-9]+$ ]] && (( count >= 1 && count <= 50 )) || exit 22
        run pdftotext source text || exit 22
        check_text text
        total=0
        for ((i=1; i<=count; i++)); do
            run pdftoppm -singlefile -f "$i" -l "$i" -scale-to 2048 source pixels || exit 22
            mv pixels.ppm pixels.pnm
            sed -n '2{p;q;}' pixels.pnm >> dimensions
            ocr
            run pnmtojpeg -quality=85 pixels.pnm > "page-$i.jpg"
            total=$((total + $(stat -c %s "page-$i.jpg")))
            (( total <= 10485760 )) || exit 22
        done
        ;;
    png|jpg|jpeg)
        if [[ $2 == png ]]; then
            run pngtopam source > pixels.pnm || exit 22
        else
            run jpegtopnm source > pixels.pnm || exit 22
        fi
        ocr
        if [[ $2 == png ]]; then
            run pnmtopng pixels.pnm > clean
        else
            run pnmtojpeg -quality=90 pixels.pnm > clean
        fi
        [[ $(stat -c %s clean) -le 10485760 ]] || exit 22
        ;;
    *) exit 22 ;;
esac
