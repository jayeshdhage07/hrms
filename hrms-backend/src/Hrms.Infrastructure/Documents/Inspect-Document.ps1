# Windows PowerShell 5.1. Exit 0 clean, 2 rejected, 3 inspector unavailable.
# Only return an exit status. Never output recognized text or the file contents.
param([Parameter(Mandatory)][string] $Path)
$ErrorActionPreference = 'Stop'
try {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    Add-Type -AssemblyName System.Drawing
    $output = [IO.BinaryWriter]::new([IO.File]::Open("$Path.clean", [IO.FileMode]::CreateNew))
    $null = [Windows.Storage.StorageFile, Windows.Storage, ContentType=WindowsRuntime]
    $null = [Windows.Storage.Streams.InMemoryRandomAccessStream, Windows.Storage.Streams, ContentType=WindowsRuntime]
    $null = [Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType=WindowsRuntime]
    $null = [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics.Imaging, ContentType=WindowsRuntime]
    $null = [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType=WindowsRuntime]
    $asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.GetParameters().Length -eq 1 -and
        $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
    } | Select-Object -First 1
    function Wait-Operation($operation, [Type]$type) {
        $task = $asTask.MakeGenericMethod($type).Invoke($null, @($operation))
        return $task.GetAwaiter().GetResult()
    }
    $ocr = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
    if (!$ocr) { exit 3 }
    function Test-Page($stream) {
        $stream.Seek(0)
        $decoder = Wait-Operation ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($stream)) ([Windows.Graphics.Imaging.BitmapDecoder])
        if ($decoder.FrameCount -ne 1 -or $decoder.PixelHeight -gt [Windows.Media.Ocr.OcrEngine]::MaxImageDimension -or
            $decoder.PixelWidth -gt [Windows.Media.Ocr.OcrEngine]::MaxImageDimension) { exit 2 }
        $bitmap = Wait-Operation ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap])
        try {
            $result = Wait-Operation ($ocr.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult])
            if ($result.Text -match '(?<!\d)(?:\d[\s-]*){11}\d(?!\d)') { exit 2 }
        } finally { $bitmap.Dispose() }
        # Reconstruct pixels on a fresh opaque canvas. Never forward containers or original metadata.
        $stream.Seek(0)
        $source = [System.IO.WindowsRuntimeStreamExtensions]::AsStreamForRead($stream)
        $image = [Drawing.Image]::FromStream($source)
        $canvas = [Drawing.Bitmap]::new($image.Width, $image.Height, [Drawing.Imaging.PixelFormat]::Format24bppRgb)
        $graphics = [Drawing.Graphics]::FromImage($canvas)
        $buffer = [IO.MemoryStream]::new()
        try {
            $graphics.Clear([Drawing.Color]::White)
            $graphics.DrawImageUnscaled($image, 0, 0)
            $format = if ($item.FileType -eq '.png') { [Drawing.Imaging.ImageFormat]::Png } else { [Drawing.Imaging.ImageFormat]::Jpeg }
            $canvas.Save($buffer, $format)
            if ($buffer.Length + $output.BaseStream.Position -gt 10485760) { exit 2 }
            $output.Write([int]$canvas.Width)
            $output.Write([int]$canvas.Height)
            $output.Write([int]$buffer.Length)
            $output.Write($buffer.ToArray())
        } finally {
            $buffer.Dispose()
            $graphics.Dispose()
            $canvas.Dispose()
            $image.Dispose()
            $source.Dispose()
        }
    }
    $item = Wait-Operation ([Windows.Storage.StorageFile]::GetFileFromPathAsync($Path)) ([Windows.Storage.StorageFile])
    if ($item.FileType -eq '.pdf') {
        $pdf = Wait-Operation ([Windows.Data.Pdf.PdfDocument]::LoadFromFileAsync($item)) ([Windows.Data.Pdf.PdfDocument])
        if ($pdf.IsPasswordProtected -or !$pdf.PageCount -or $pdf.PageCount -gt 50) { exit 2 }
        $renderTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
            $_.Name -eq 'AsTask' -and $_.GetParameters().Length -eq 1 -and
            $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction'
        } | Select-Object -First 1
        for ($index = 0; $index -lt $pdf.PageCount; $index++) {
            $page = $pdf.GetPage($index)
            $stream = [Windows.Storage.Streams.InMemoryRandomAccessStream]::new()
            try {
                if ($page.Size.Width -gt 4096 -or $page.Size.Height -gt 4096) { exit 2 }
                $task = $renderTask.Invoke($null, @($page.RenderToStreamAsync($stream)))
                $task.Wait()
                Test-Page $stream
            } finally { $stream.Dispose(); $page.Dispose() }
        }
    } else {
        $stream = Wait-Operation ($item.OpenReadAsync()) ([Windows.Storage.Streams.IRandomAccessStreamWithContentType])
        try { Test-Page $stream } finally { $stream.Dispose() }
    }
    $output.Dispose()
    exit 0
} catch { exit 3 }
