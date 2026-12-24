using System.Globalization;
using System.Text;
using Hrms.Application;
using Hrms.Application.Features.Documents;

namespace Hrms.Infrastructure.Documents;

// Only image streams produced by the isolated inspector enter the new PDF.
internal static class SafePages
{
    public static byte[] Render(byte[] pages, bool pdf)
    {
        using var reader = new BinaryReader(new MemoryStream(pages));
        using var result = new MemoryStream();
        var offsets = new List<long>();
        void Text(string text) => result.Write(Encoding.ASCII.GetBytes(text));
        void Object(int number, string value)
        {
            offsets.Add(result.Position);
            Text($"{number} 0 obj\n{value}");
        }

        Text("%PDF-1.4\n");
        Object(1, "<< /Type /Catalog /Pages 2 0 R >>\nendobj\n");
        var ids = new List<int>();
        offsets.Add(0);
        while (reader.BaseStream.Position < pages.Length)
        {
            int w = reader.ReadInt32(), h = reader.ReadInt32(), length = reader.ReadInt32();
            if (w <= 0 || h <= 0 || length < 1 || length > DocumentService.Limit || ids.Count >= 50)
                throw new RequestFailure(422);
            byte[] data = reader.ReadBytes(length);
            if (data.Length != length) throw new RequestFailure(422);
            if (!pdf) return data;
            int id = offsets.Count + 1;
            ids.Add(id);
            string width = (w * .75m).ToString(CultureInfo.InvariantCulture);
            string height = (h * .75m).ToString(CultureInfo.InvariantCulture);
            Object(id, $"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {width} {height}] " +
                $"/Resources << /XObject << /PageImage {id + 1} 0 R >> >> /Contents {id + 2} 0 R >>\nendobj\n");
            Object(id + 1, $"<< /Type /XObject /Subtype /Image /Width {w} /Height {h} /ColorSpace /DeviceRGB " +
                $"/BitsPerComponent 8 /Filter /DCTDecode /Length {length} >>\nstream\n");
            result.Write(data);
            Text("\nendstream\nendobj\n");
            string draw = $"q {width} 0 0 {height} 0 0 cm /PageImage Do Q\n";
            Object(id + 2, $"<< /Length {draw.Length} >>\nstream\n{draw}endstream\nendobj\n");
        }
        if (ids.Count == 0) throw new RequestFailure(422);
        offsets[1] = result.Position;
        Text($"2 0 obj\n<< /Type /Pages /Count {ids.Count} /Kids [{string.Join(" ", ids.Select(i => $"{i} 0 R"))}] >>\nendobj\n");
        long xref = result.Position;
        Text($"xref\n0 {offsets.Count + 1}\n0000000000 65535 f \n");
        foreach (var offset in offsets) Text($"{offset:D10} 00000 n \n");
        Text($"trailer\n<< /Size {offsets.Count + 1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n");
        if (result.Length > DocumentService.Limit) throw new RequestFailure(413);
        return result.ToArray();
    }
}
