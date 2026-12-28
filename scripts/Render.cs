// Draws shaded relief with the terrain classes on top, north up (longitude and latitude, longitude squeezed by the cosine of the middle latitude).
using System; using System.Drawing; using System.Drawing.Imaging; using System.Runtime.InteropServices; using System.Threading.Tasks;
public static class Render
{
    public static uint[] Pal(string s) { var a = s.Split(' '); var o = new uint[a.Length]; for (int i = 0; i < a.Length; i++) o[i] = Convert.ToUInt32(a[i], 16); return o; }
    // colour per class, ARGB; shade = strength of the relief shading; dem may be null (classes only, transparent background)
    public static int[] Picture(string path, Tif[] dem, double px, Tif cls, uint[] pal, double latS, double latN, double lonW, double lonE, int width, double zf)
    {
        double k = Math.Cos((latS + latN) / 2 * Math.PI / 180); int w = width, h = (int)Math.Round(width * (latN - latS) / ((lonE - lonW) * k));
        double x0 = 1e18, x1 = -1e18, y0 = 1e18, y1 = -1e18;
        for (int i = 0; i <= 20; i++) foreach (var c in new[] { Tif.ToXY(latS, lonW + (lonE - lonW) * i / 20), Tif.ToXY(latN, lonW + (lonE - lonW) * i / 20), Tif.ToXY(latS + (latN - latS) * i / 20, lonW), Tif.ToXY(latS + (latN - latS) * i / 20, lonE) }) { x0 = Math.Min(x0, c[0]); x1 = Math.Max(x1, c[0]); y0 = Math.Min(y0, c[1]); y1 = Math.Max(y1, c[1]); }
        float[] z = null; int zw = 0, zh = 0; double zx = 0, zy = 0;
        if (dem != null) { zx = dem[0].X0 + Math.Floor((x0 - dem[0].X0) / px - 3) * px; zy = dem[0].Y0 - Math.Floor((dem[0].Y0 - y1) / px - 3) * px; zw = (int)((x1 - x0) / px) + 8; zh = (int)((y1 - y0) / px) + 8; z = Terrain.Mosaic(dem, zx, zy, zw, zh, px); }
        byte[] cl = null; int cw = 0, ch = 0; double cx = 0, cy = 0;
        if (cls != null) { cx = cls.X0 + Math.Floor((x0 - cls.X0) / cls.Px - 1) * cls.Px; cy = cls.Y0 - Math.Floor((cls.Y0 - y1) / cls.Px - 1) * cls.Px; cw = (int)((x1 - x0) / cls.Px) + 4; ch = (int)((y1 - y0) / cls.Px) + 4; var f = cls.Read((int)Math.Round((cx - cls.X0) / cls.Px), (int)Math.Round((cls.Y0 - cy) / cls.Px), cw, ch); cl = new byte[f.Length]; for (int i = 0; i < f.Length; i++) cl[i] = float.IsNaN(f[i]) ? (byte)0 : (byte)f[i]; }
        var o = new int[w * h];
        Parallel.For(0, h, new ParallelOptions { MaxDegreeOfParallelism = 3 }, j =>
        {
            for (int i = 0; i < w; i++)
            {
                double lat = latN - (j + .5) * (latN - latS) / h, lon = lonW + (i + .5) * (lonE - lonW) / w; var q = Tif.ToXY(lat, lon); double g = 235; bool have = dem == null;
                if (z != null)
                {
                    int a = (int)((q[0] - zx) / px), b = (int)((zy - q[1]) / px); if (a > 1 && b > 1 && a < zw - 2 && b < zh - 2)
                    {
                        int p = b * zw + a; double dx = (z[p + 1] - z[p - 1]) / (2 * px) * zf, dy = (z[p - zw] - z[p + zw]) / (2 * px) * zf;
                        if (!double.IsNaN(dx + dy)) { have = true; double t = (lon + 45) * Math.PI / 180, de = dx * Math.Cos(t) + dy * Math.Sin(t), dn = -dx * Math.Sin(t) + dy * Math.Cos(t); g = 255 * Math.Max(0, Math.Min(1, (0.72 + (de - dn) * 0.5) / Math.Sqrt(1 + de * de + dn * dn))); }
                    }
                }
                uint c = 0; if (cl != null) { int a = (int)((q[0] - cx) / cls.Px), b = (int)((cy - q[1]) / cls.Px); if (a >= 0 && b >= 0 && a < cw && b < ch && q[0] >= cls.X0 && q[0] < cls.X0 + cls.W * cls.Px && q[1] <= cls.Y0 && q[1] > cls.Y0 - cls.H * cls.Px) c = pal[cl[b * cw + a]]; }
                double al = (c >> 24) / 255.0;
                if (dem == null) { o[j * w + i] = (int)c; continue; }
                Func<int, int> m = s => (int)(g * (1 - al) + ((c >> s) & 255) * al * (0.45 + 0.55 * g / 200)); int R = Math.Min(255, m(16)), G = Math.Min(255, m(8)), B = Math.Min(255, m(0));
                o[j * w + i] = have ? unchecked((int)0xFF000000) | R << 16 | G << 8 | B : unchecked((int)0xFFECEAE4);
            }
        });
        using (var bm = new Bitmap(w, h, PixelFormat.Format32bppArgb)) { var d = bm.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb); Marshal.Copy(o, 0, d.Scan0, o.Length); bm.UnlockBits(d); bm.Save(path, ImageFormat.Png); }
        return new[] { w, h };
    }
}