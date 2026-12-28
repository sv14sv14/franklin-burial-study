// Minimal reader and writer for the GeoTIFFs this project uses (no GDAL on this machine).
// Reads: classic and BigTIFF, tiled or stripped, one band, 8/16-bit integer or 32-bit float, uncompressed, LZW or Deflate,
//        predictor 1, 2 or 3. Writes: classic TIFF, one band, float32 or uint8, uncompressed, with EPSG:3413 georeferencing.
// Written for C# 5 (the compiler in Windows PowerShell 5.1). Compiled by scripts\build_terrain.ps1.
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;

public class Tif
{
    public string Path; public int W, H, TW, TH, Bits = 8, Fmt = 1, Comp = 1, Pred = 1;
    public double X0, Y0, Px, Py; public float NoData = float.NaN;
    long[] off, cnt; int across; bool big;

    static readonly int[] Size = { 0, 1, 1, 2, 4, 8, 1, 1, 2, 4, 8, 4, 8, 0, 0, 0, 8, 8, 8 };

    public Tif(string path)
    {
        Path = path;
        using (var f = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read))
        using (var r = new BinaryReader(f))
        {
            if (r.ReadUInt16() != 0x4949) throw new Exception("not a little-endian TIFF: " + path);
            big = r.ReadUInt16() == 43; long ifd;
            if (big) { r.ReadUInt32(); ifd = r.ReadInt64(); } else ifd = r.ReadUInt32();
            f.Position = ifd; long n = big ? r.ReadInt64() : r.ReadUInt16(); long p = f.Position;
            int rps = 0; bool tiled = false;
            for (long i = 0; i < n; i++)
            {
                f.Position = p + i * (big ? 20 : 12);
                int tag = r.ReadUInt16(), ty = r.ReadUInt16(); long c = big ? r.ReadInt64() : r.ReadUInt32();
                if (ty >= Size.Length || c < 1) continue;
                if (Size[ty] * c > (big ? 8 : 4)) f.Position = big ? r.ReadInt64() : r.ReadUInt32();
                switch (tag)
                {
                    case 256: W = (int)Num(r, ty); break;
                    case 257: H = (int)Num(r, ty); break;
                    case 258: Bits = (int)Num(r, ty); break;
                    case 259: Comp = (int)Num(r, ty); break;
                    case 278: rps = (int)Math.Min(int.MaxValue, Num(r, ty)); break;
                    case 317: Pred = (int)Num(r, ty); break;
                    case 322: TW = (int)Num(r, ty); tiled = true; break;
                    case 323: TH = (int)Num(r, ty); break;
                    case 339: Fmt = (int)Num(r, ty); break;
                    case 273: case 324: off = Arr(r, ty, c); break;
                    case 279: case 325: cnt = Arr(r, ty, c); break;
                    case 33550: Px = r.ReadDouble(); Py = r.ReadDouble(); break;
                    case 33922: r.ReadDouble(); r.ReadDouble(); r.ReadDouble(); X0 = r.ReadDouble(); Y0 = r.ReadDouble(); break;
                    case 42113:
                        var s = new string(r.ReadChars((int)c)).Trim('\0', ' '); float v;
                        if (float.TryParse(s, System.Globalization.NumberStyles.Float, System.Globalization.CultureInfo.InvariantCulture, out v)) NoData = v; break;
                }
            }
            if (!tiled) { TW = W; TH = rps > 0 ? Math.Min(rps, H) : H; }
            across = (W + TW - 1) / TW;
        }
    }
    static double Num(BinaryReader r, int ty) { return ty == 3 ? r.ReadUInt16() : ty == 4 ? r.ReadUInt32() : ty == 16 ? r.ReadUInt64() : r.ReadByte(); }
    static long[] Arr(BinaryReader r, int ty, long c) { var a = new long[c]; for (long i = 0; i < c; i++) a[i] = ty == 3 ? r.ReadUInt16() : ty == 4 ? r.ReadUInt32() : (long)r.ReadUInt64(); return a; }

    // window in pixels of this file; anything outside the file or without data becomes NaN
    public float[] Read(int x, int y, int w, int h)
    {
        var o = new float[(long)w * h]; for (int i = 0; i < o.Length; i++) o[i] = float.NaN;
        int bx0 = Math.Max(0, x) / TW, by0 = Math.Max(0, y) / TH, bx1 = (Math.Min(W, x + w) - 1) / TW, by1 = (Math.Min(H, y + h) - 1) / TH;
        if (x >= W || y >= H || x + w <= 0 || y + h <= 0) return o;
        using (var f = new FileStream(Path, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 16))
            for (int by = by0; by <= by1; by++) for (int bx = bx0; bx <= bx1; bx++)
                {
                    int k = by * across + bx; if (cnt[k] == 0) continue;
                    var raw = new byte[cnt[k]]; f.Position = off[k]; int got = 0; while (got < raw.Length) { int g = f.Read(raw, got, raw.Length - got); if (g <= 0) throw new Exception("short read " + Path); got += g; }
                    float[] b = Decode(raw);
                    int xs = Math.Max(x, bx * TW), xe = Math.Min(Math.Min(x + w, W), (bx + 1) * TW), ys = Math.Max(y, by * TH), ye = Math.Min(Math.Min(y + h, H), (by + 1) * TH);
                    for (int yy = ys; yy < ye; yy++) Array.Copy(b, (yy - by * TH) * TW + xs - bx * TW, o, (long)(yy - y) * w + xs - x, xe - xs);
                }
        return o;
    }
    float[] Decode(byte[] raw)
    {
        int bp = Bits / 8, row = TW * bp, need = row * TH; byte[] d;
        if (Comp == 1) d = raw; else if (Comp == 5) d = Lzw(raw, need);
        else if (Comp == 8 || Comp == 32946) { d = new byte[need]; using (var z = new DeflateStream(new MemoryStream(raw, 2, raw.Length - 2), CompressionMode.Decompress)) { int g, at = 0; while (at < need && (g = z.Read(d, at, need - at)) > 0) at += g; } }
        else throw new Exception("compression " + Comp + " not supported");
        if (d.Length < need) Array.Resize(ref d, need);
        var o = new float[TW * TH]; var t = new byte[4];
        for (int y = 0; y < TH; y++)
        {
            int s = y * row;
            if (Pred == 3)
            {
                for (int i = 1; i < row; i++) d[s + i] += d[s + i - 1];
                for (int i = 0; i < TW; i++) { t[3] = d[s + i]; t[2] = d[s + TW + i]; t[1] = d[s + 2 * TW + i]; t[0] = d[s + 3 * TW + i]; o[y * TW + i] = BitConverter.ToSingle(t, 0); }
            }
            else
            {
                if (Pred == 2 && bp == 1) for (int i = 1; i < row; i++) d[s + i] += d[s + i - 1];
                else if (Pred == 2 && bp == 2) { int a = 0; for (int i = 0; i < TW; i++) { a = (a + (d[s + 2 * i] | d[s + 2 * i + 1] << 8)) & 0xFFFF; d[s + 2 * i] = (byte)a; d[s + 2 * i + 1] = (byte)(a >> 8); } }
                else if (Pred == 2) throw new Exception("predictor 2 on " + Bits + " bits");
                for (int i = 0; i < TW; i++) o[y * TW + i] = bp == 1 ? d[s + i] : bp == 2 ? (Fmt == 2 ? (float)BitConverter.ToInt16(d, s + 2 * i) : (float)BitConverter.ToUInt16(d, s + 2 * i)) : BitConverter.ToSingle(d, s + 4 * i);
            }
        }
        if (!float.IsNaN(NoData) && Bits > 8) for (int i = 0; i < o.Length; i++) if (o[i] == NoData) o[i] = float.NaN;
        return o;
    }
    static byte[] Lzw(byte[] s, int need)
    {
        var o = new byte[need]; int at = 0; var pre = new int[4097]; var ch = new byte[4097]; var len = new int[4097];
        for (int i = 0; i < 256; i++) { ch[i] = (byte)i; len[i] = 1; pre[i] = -1; }
        int next = 258, bits = 9, prev = -1, buf = 0, nb = 0, p = 0;
        while (at < need)
        {
            while (nb < bits) { if (p >= s.Length) return o; buf = (buf << 8) | s[p++]; nb += 8; }
            int code = (buf >> (nb - bits)) & ((1 << bits) - 1); nb -= bits; buf &= (1 << nb) - 1;
            if (code == 257) break;
            if (code == 256) { next = 258; bits = 9; prev = -1; continue; }
            int c = code < next ? code : prev, l = len[c] + (code < next ? 0 : 1), e = at + len[c] - 1, q = c; byte first = 0;
            while (q >= 0) { if (e < need) o[e] = ch[q]; first = ch[q]; e--; q = pre[q]; }
            if (code >= next && at + l - 1 < need) o[at + l - 1] = first;
            at += l;
            if (prev >= 0 && next < 4096) { pre[next] = prev; ch[next] = first; len[next] = len[prev] + 1; next++; }
            if (next == 511) bits = 10; else if (next == 1023) bits = 11; else if (next == 2047) bits = 12;
            prev = code;
        }
        return o;
    }

    // ---- writer: EPSG:3413, x0,y0 = outer corner of the top left pixel
    public static void Write(string path, float[] f, byte[] b, int w, int h, double x0, double y0, double px, string nodata)
    {
        int bp = f != null ? 4 : 1; long data = (long)w * h * bp; if (data > 4000000000L) throw new Exception("too large for classic TIFF");
        using (var s = new FileStream(path, FileMode.Create)) using (var r = new BinaryWriter(s))
        {
            r.Write((ushort)0x4949); r.Write((ushort)42); r.Write((uint)(8 + data));
            if (f != null) { var buf = new byte[w * 4]; for (int y = 0; y < h; y++) { Buffer.BlockCopy(f, y * w * 4, buf, 0, w * 4); r.Write(buf); } } else r.Write(b, 0, w * h);
            var nd = System.Text.Encoding.ASCII.GetBytes(nodata + "\0"); if (nd.Length < 5) Array.Resize(ref nd, 5);
            long ex = 8 + data + 2 + 14 * 12 + 4;
            Action<int, int, uint, uint> t = (tag, ty, c, v) => { r.Write((ushort)tag); r.Write((ushort)ty); r.Write(c); r.Write(v); };
            r.Write((ushort)14);
            t(256, 4, 1, (uint)w); t(257, 4, 1, (uint)h); t(258, 3, 1, (uint)(bp * 8)); t(259, 3, 1, 1); t(262, 3, 1, 1); t(273, 4, 1, 8); t(277, 3, 1, 1); t(278, 4, 1, (uint)h); t(279, 4, 1, (uint)data);
            t(339, 3, 1, (uint)(f != null ? 3 : 1)); t(33550, 12, 3, (uint)ex); t(33922, 12, 6, (uint)(ex + 24)); t(34735, 3, 16, (uint)(ex + 72)); t(42113, 2, (uint)nd.Length, (uint)(ex + 104));
            r.Write((uint)0);
            r.Write(px); r.Write(px); r.Write(0.0); r.Write(0.0); r.Write(0.0); r.Write(0.0); r.Write(x0); r.Write(y0); r.Write(0.0);
            foreach (var k in new ushort[] { 1, 1, 0, 3, 1024, 0, 1, 1, 1025, 0, 1, 1, 3072, 0, 1, 3413 }) r.Write(k);
            r.Write(nd);
        }
    }

    // ---- EPSG:3413 (WGS 84, north polar stereographic, true at 70 N, central meridian 45 W)
    const double A = 6378137.0, E = 0.0818191908426215;
    static double Ts(double p) { return Math.Tan(Math.PI / 4 - p / 2) / Math.Pow((1 - E * Math.Sin(p)) / (1 + E * Math.Sin(p)), E / 2); }
    static readonly double K = A * Math.Cos(70 * Math.PI / 180) / Math.Sqrt(1 - E * E * Math.Pow(Math.Sin(70 * Math.PI / 180), 2)) / Ts(70 * Math.PI / 180);
    public static double[] ToXY(double lat, double lon) { double r = K * Ts(lat * Math.PI / 180), l = (lon + 45) * Math.PI / 180; return new[] { r * Math.Sin(l), -r * Math.Cos(l) }; }
    public static double[] ToLL(double x, double y)
    {
        double t = Math.Sqrt(x * x + y * y) / K, p = Math.PI / 2 - 2 * Math.Atan(t);
        for (int i = 0; i < 6; i++) p = Math.PI / 2 - 2 * Math.Atan(t * Math.Pow((1 - E * Math.Sin(p)) / (1 + E * Math.Sin(p)), E / 2));
        return new[] { p * 180 / Math.PI, Math.Atan2(x, -y) * 180 / Math.PI - 45 };
    }
}
