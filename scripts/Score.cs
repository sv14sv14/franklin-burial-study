// The scoring grid for the land-burial ranking. Compiled by scripts\build_scores.ps1 together with GeoTiff.cs. C# 5.
// It turns the 10 m terrain rasters into coarse cells, and works out for each cell what the scoring needs:
// shares of each kind of ground, distance from the shore, what can be seen from the sea ice, distances to places and lines.
using System; using System.Collections.Generic; using System.Drawing; using System.Drawing.Imaging; using System.Runtime.InteropServices; using System.Threading.Tasks;
public class ScoreGrid
{
    public int W, H, F;                    // coarse cells across and down; 10 m cells along one side of a coarse cell
    public double X0, Y0, Px;              // EPSG:3413 outer corner of the top-left coarse cell; cell size in m
    public float[] Land, Vault, Low, Other, Steep, Wet, Hmax, ShoreKm; public double[] Lat, Lon; public int[] NObs;
    int w5, h5; float[] z5; byte[] sea5; int[] tx, ty;   // 50 m grid for lines of sight; per coarse cell its highest 50 m land cell

    static byte[] Bytes(Tif t) { var f = t.Read(0, 0, t.W, t.H); var b = new byte[f.Length]; for (int i = 0; i < f.Length; i++) b[i] = float.IsNaN(f[i]) ? (byte)0 : (byte)f[i]; return b; }

    // cls: terrain classes (0 sea or no data, 1 under water in 1847, 2 low, 3 other, 4-6 and 8 crest and high ground, 7 steep); fit: 1 = vault ground; hgt: m above the 1847 shore
    public ScoreGrid(Tif cls, Tif fit, Tif hgt, int f)
    {
        F = f; int fw = cls.W, fh = cls.H; W = fw / F; H = fh / F; X0 = cls.X0; Y0 = cls.Y0; Px = cls.Px * F; int n = W * H;
        Land = new float[n]; Vault = new float[n]; Low = new float[n]; Other = new float[n]; Steep = new float[n]; Wet = new float[n]; Hmax = new float[n]; ShoreKm = new float[n]; Lat = new double[n]; Lon = new double[n];
        w5 = fw / 5; h5 = fh / 5; z5 = new float[w5 * h5]; sea5 = new byte[w5 * h5]; var water = new int[w5 * h5];
        byte[] c = Bytes(cls); GC.Collect(); byte[] v = Bytes(fit); GC.Collect(); float[] z = hgt.Read(0, 0, fw, fh); GC.Collect();
        for (int y = 0; y < H * F; y++) for (int x = 0; x < W * F; x++)
            {
                int p = y * fw + x, k = (y / F) * W + x / F, q = (y / 5) * w5 + x / 5, cl = c[p];
                if (cl <= 1) { water[q]++; if (cl == 1) Wet[k]++; continue; }
                Land[k]++; if (v[p] == 1) Vault[k]++; else if (cl == 2) Low[k]++; else if (cl == 7) Steep[k]++; else Other[k]++;
                float hz = z[p]; if (!float.IsNaN(hz) && hz > z5[q]) z5[q] = hz;
            }
        c = null; v = null; z = null; GC.Collect();
        for (int q = 0; q < sea5.Length; q++) sea5[q] = (byte)(water[q] > 12 ? 1 : 0);
        // distance from the sea of 1847, on the 50 m grid (chamfer, good to a few per cent)
        var d = new float[w5 * h5]; for (int q = 0; q < d.Length; q++) d[q] = sea5[q] == 1 ? 0 : 1e9f; const float D1 = 1f, D2 = 1.41421f;
        for (int y = 0; y < h5; y++) for (int x = 0; x < w5; x++) { int q = y * w5 + x; float b = d[q]; if (x > 0) b = Math.Min(b, d[q - 1] + D1); if (y > 0) { b = Math.Min(b, d[q - w5] + D1); if (x > 0) b = Math.Min(b, d[q - w5 - 1] + D2); if (x < w5 - 1) b = Math.Min(b, d[q - w5 + 1] + D2); } d[q] = b; }
        for (int y = h5 - 1; y >= 0; y--) for (int x = w5 - 1; x >= 0; x--) { int q = y * w5 + x; float b = d[q]; if (x < w5 - 1) b = Math.Min(b, d[q + 1] + D1); if (y < h5 - 1) { b = Math.Min(b, d[q + w5] + D1); if (x < w5 - 1) b = Math.Min(b, d[q + w5 + 1] + D2); if (x > 0) b = Math.Min(b, d[q + w5 - 1] + D2); } d[q] = b; }
        tx = new int[n]; ty = new int[n]; int s = F / 5; float cells = F * F;
        for (int j = 0; j < H; j++) for (int i = 0; i < W; i++)
            {
                int k = j * W + i; Land[k] /= cells; Vault[k] /= cells; Low[k] /= cells; Other[k] /= cells; Steep[k] /= cells; Wet[k] /= cells;
                var ll = Tif.ToLL(X0 + (i + .5) * Px, Y0 - (j + .5) * Px); Lat[k] = ll[0]; Lon[k] = ll[1];
                float top = -1; double sum = 0; int cnt = 0; tx[k] = i * s + s / 2; ty[k] = j * s + s / 2;
                for (int b = 0; b < s; b++) for (int a = 0; a < s; a++) { int q = (j * s + b) * w5 + i * s + a; if (sea5[q] == 1) continue; sum += d[q]; cnt++; if (z5[q] > top) { top = z5[q]; tx[k] = i * s + a; ty[k] = j * s + b; } }
                Hmax[k] = Math.Max(0, top); ShoreKm[k] = cnt > 0 ? (float)(sum / cnt * 0.05) : 0;
            }
    }

    public double CellX(int k) { return X0 + (k % W + .5) * Px; }
    public double CellY(int k) { return Y0 - (k / W + .5) * Px; }

    // Share of the sea ice within range from which the highest spot of each land cell can be seen (0 to 1). NObs = how many ice cells were in range.
    public float[] Visibility(double eye, double target, double rangeKm, double refraction)
    {
        int n = W * H; var o = new float[n]; var nobs = new int[n]; double reff = 6371000.0 / (1 - refraction), r2 = rangeKm * rangeKm * 1e6; int rc = (int)Math.Ceiling(rangeKm * 1000 / Px), s = F / 5;
        var obs = new bool[n]; for (int k = 0; k < n; k++) obs[k] = Land[k] == 0 && sea5[((k / W) * s + s / 2) * w5 + (k % W) * s + s / 2] == 1;
        Parallel.For(0, H, new ParallelOptions { MaxDegreeOfParallelism = 3 }, j =>
        {
            for (int i = 0; i < W; i++)
            {
                int k = j * W + i; if (Land[k] <= 0) continue; int seen = 0, tot = 0; double zt = Hmax[k] + target, txm = (tx[k] + .5) * 50, tym = (ty[k] + .5) * 50;
                for (int b = Math.Max(0, j - rc); b <= Math.Min(H - 1, j + rc); b++) for (int a = Math.Max(0, i - rc); a <= Math.Min(W - 1, i + rc); a++)
                    {
                        int m = b * W + a; if (!obs[m]) continue; double oxm = (a + .5) * Px, oym = (b + .5) * Px, dx = txm - oxm, dy = tym - oym, d2 = dx * dx + dy * dy; if (d2 > r2) continue;
                        tot++; double dist = Math.Sqrt(d2); int steps = (int)(dist / 50); bool ok = true;
                        for (int t = 1; t < steps; t++)
                        {
                            double p = (double)t / steps; int cx = (int)((oxm + p * dx) / 50), cy = (int)((oym + p * dy) / 50); if (cx == tx[k] && cy == ty[k]) break;
                            if (z5[cy * w5 + cx] + (p * dist) * ((1 - p) * dist) / (2 * reff) > eye + p * (zt - eye)) { ok = false; break; }
                        }
                        if (ok) seen++;
                    }
                nobs[k] = tot; o[k] = tot > 0 ? (float)seen / tot : 0;
            }
        });
        NObs = nobs; return o;
    }

    // km from each cell centre to a point (one coordinate pair) or to a line through the points (EPSG:3413 metres)
    public float[] LineKm(double[] xs, double[] ys)
    {
        int n = W * H; var o = new float[n];
        for (int k = 0; k < n; k++)
        {
            double cx = CellX(k), cy = CellY(k), best = double.MaxValue;
            if (xs.Length == 1) best = (cx - xs[0]) * (cx - xs[0]) + (cy - ys[0]) * (cy - ys[0]);
            for (int i = 0; i + 1 < xs.Length; i++)
            {
                double ax = xs[i], ay = ys[i], bx = xs[i + 1] - ax, by = ys[i + 1] - ay, l2 = bx * bx + by * by, t = l2 > 0 ? Math.Max(0, Math.Min(1, ((cx - ax) * bx + (cy - ay) * by) / l2)) : 0;
                double ex = cx - ax - t * bx, ey = cy - ay - t * by; best = Math.Min(best, ex * ex + ey * ey);
            }
            o[k] = (float)(Math.Sqrt(best) / 1000);
        }
        return o;
    }
    public static double LengthKm(double[] xs, double[] ys) { double l = 0; for (int i = 0; i + 1 < xs.Length; i++) l += Math.Sqrt(Math.Pow(xs[i + 1] - xs[i], 2) + Math.Pow(ys[i + 1] - ys[i], 2)); return l / 1000; }

    public bool[] Inside(double[] xs, double[] ys)
    {
        int n = W * H, m = xs.Length; var o = new bool[n];
        for (int k = 0; k < n; k++) { double cx = CellX(k), cy = CellY(k); bool c = false; for (int i = 0, j = m - 1; i < m; j = i++) if ((ys[i] > cy) != (ys[j] > cy) && cx < (xs[j] - xs[i]) * (cy - ys[i]) / (ys[j] - ys[i]) + xs[i]) c = !c; o[k] = c; }
        return o;
    }

    // great-circle km from a position to each cell centre
    public float[] KmFrom(double lat, double lon)
    {
        int n = W * H; var o = new float[n]; double r = Math.PI / 180;
        for (int k = 0; k < n; k++) { double a = Math.Pow(Math.Sin((Lat[k] - lat) * r / 2), 2) + Math.Cos(lat * r) * Math.Cos(Lat[k] * r) * Math.Pow(Math.Sin((Lon[k] - lon) * r / 2), 2); o[k] = (float)(2 * 6371.0 * Math.Asin(Math.Sqrt(a))); }
        return o;
    }

    public int[] Disc(int centre, double radiusKm)
    {
        var l = new List<int>(); int ci = centre % W, cj = centre / W, rc = (int)Math.Ceiling(radiusKm * 1000 / Px); double r2 = radiusKm * radiusKm * 1e6 / (Px * Px);
        for (int b = Math.Max(0, cj - rc); b <= Math.Min(H - 1, cj + rc); b++) for (int a = Math.Max(0, ci - rc); a <= Math.Min(W - 1, ci + rc); a++) if ((a - ci) * (a - ci) + (b - cj) * (b - cj) <= r2) l.Add(b * W + a);
        return l.ToArray();
    }
    // The discs with the largest summed score, none overlapping: pairs of (centre cell, summed score)
    public double[] TopDiscs(float[] p, double radiusKm, int count)
    {
        int n = W * H; var sum = new double[n]; var idx = new List<int>();
        for (int k = 0; k < n; k++) { if (Land[k] <= 0) continue; double t = 0; foreach (int m in Disc(k, radiusKm)) t += p[m]; sum[k] = t; idx.Add(k); }
        idx.Sort((a, b) => sum[b].CompareTo(sum[a])); var o = new List<double>(); var got = new List<int>(); double sep = 2 * radiusKm * 1000 / Px; sep *= sep;
        foreach (int k in idx) { bool clear = true; foreach (int g in got) if (Math.Pow(k % W - g % W, 2) + Math.Pow(k / W - g / W, 2) < sep) { clear = false; break; } if (!clear) continue; got.Add(k); o.Add(k); o.Add(sum[k]); if (got.Count == count) break; }
        return o.ToArray();
    }

    // ---- small helpers so that the per-cell arithmetic is not done in PowerShell
    // bell curve round a point or line, divided by the area it is spread over (per km2)
    public static float[] Kernel(float[] km, double sigma, double lengthKm) { var o = new float[km.Length]; double a = lengthKm * sigma * Math.Sqrt(2 * Math.PI) + 2 * Math.PI * sigma * sigma; for (int k = 0; k < o.Length; k++) o[k] = (float)(Math.Exp(-km[k] * km[k] / (2 * sigma * sigma)) / a); return o; }
    public static void Add(float[] acc, float[] x, double s) { for (int k = 0; k < acc.Length; k++) acc[k] += (float)(x[k] * s); }
    public float MaxOnLand(float[] x) { float m = 0; for (int k = 0; k < x.Length; k++) if (Land[k] > 0 && x[k] > m) m = x[k]; return m; }
    public float MinOnLand(float[] x) { float m = float.MaxValue; for (int k = 0; k < x.Length; k++) if (Land[k] > 0 && x[k] < m) m = x[k]; return m; }
    public static float[] Lift(float[] x, double floor, double max) { var o = new float[x.Length]; for (int k = 0; k < o.Length; k++) o[k] = (float)(floor + (1 - floor) * Math.Min(1, x[k] / max)); return o; }
    public float[] Terrain(double vault, double other, double low, double steep) { var o = new float[W * H]; for (int k = 0; k < o.Length; k++) o[k] = (float)(vault * Vault[k] + other * Other[k] + low * Low[k] + steep * Steep[k]); return o; }
    public static float[] Falloff(float[] km, double nearest, double efold, double floor) { var o = new float[km.Length]; for (int k = 0; k < o.Length; k++) o[k] = (float)Math.Max(floor, Math.Exp(-Math.Max(0, km[k] - nearest) / efold)); return o; }
    // One place of an account: a bell curve round its point or line, kept near the shore if the account says so, and scaled so that it sums to 1 over the land of the grid (per km2).
    // A place whose footprint lies outside the grid gives nothing.
    public float[] PlaceKernel(float[] km, double sigma, double shoreKm)
    {
        var o = new float[W * H]; double mass = 0, cell = Px * Px / 1e6;
        for (int k = 0; k < o.Length; k++) { if (Land[k] <= 0) continue; double v = Math.Exp(-km[k] * km[k] / (2 * sigma * sigma)); if (shoreKm > 0) v *= Math.Exp(-ShoreKm[k] * ShoreKm[k] / (2 * shoreKm * shoreKm)); o[k] = (float)v; mass += v * Land[k] * cell; }
        if (mass < 1) { Array.Clear(o, 0, o.Length); return o; }
        for (int k = 0; k < o.Length; k++) o[k] = (float)(o[k] / mass); return o;
    }
    // chance a vault is still unfound: footprints (km from each search line, its half width, or whole = an area where km is 0 inside); per expedition its footprints and detection chances
    public float[] Unfound(float[][] fpKm, double[] half, bool[] whole, int[][] eFp, double[][] eP, double efoldKm, double hidden)
    {
        var o = new float[W * H];
        for (int k = 0; k < o.Length; k++)
        {
            double s = 1; if (Land[k] <= 0) { o[k] = 1; continue; }
            for (int e = 0; e < eFp.Length; e++) { double best = 0; for (int i = 0; i < eFp[e].Length; i++) { int f = eFp[e][i]; if (fpKm[f][k] > half[f]) continue; best = Math.Max(best, eP[e][i] * (whole[f] ? 1 : Math.Exp(-ShoreKm[k] / efoldKm))); } s *= 1 - best; }
            o[k] = (float)(hidden + (1 - hidden) * s);   // hidden = chance that nothing shows at the surface, so that no walk-over could find it
        }
        return o;
    }
    // product of the factors, each raised to its weight, on land; scaled to sum to 1
    public float[] Combine(float[][] f, double[] w)
    {
        var o = new float[W * H]; double sum = 0;
        for (int k = 0; k < o.Length; k++) { if (Land[k] <= 0) continue; double v = 1; for (int i = 0; i < f.Length; i++) if (w[i] != 0) v *= Math.Pow(Math.Max(1e-9, f[i][k]), w[i]); o[k] = (float)v; sum += v; }
        for (int k = 0; k < o.Length; k++) o[k] = (float)(o[k] / sum); return o;
    }
    public static double[] SumBy(float[] p, int[] grp, int groups) { var o = new double[groups]; for (int k = 0; k < p.Length; k++) if (grp[k] >= 0) o[grp[k]] += p[k]; return o; }
    // sum of p times x for each group (score-weighted sums, from which the averages by area are taken)
    public static double[] SumProd(float[] p, float[] x, int[] grp, int groups) { var o = new double[groups]; for (int k = 0; k < p.Length; k++) if (grp[k] >= 0) o[grp[k]] += (double)p[k] * x[k]; return o; }
    // km2 of land of each group that lies inside any of the given search footprints
    public double[] LandInside(float[][] fpKm, double[] half, int[] fps, int[] grp, int groups) { var o = new double[groups]; double cell = Px * Px / 1e6; for (int k = 0; k < grp.Length; k++) { if (grp[k] < 0 || Land[k] <= 0) continue; foreach (int f in fps) if (fpKm[f][k] <= half[f]) { o[grp[k]] += Land[k] * cell; break; } } return o; }
    // index of the nearest line within its half width, else -1
    public static int[] Nearest(float[][] km, double[] half) { var o = new int[km[0].Length]; for (int k = 0; k < o.Length; k++) { o[k] = -1; float best = float.MaxValue; for (int z = 0; z < km.Length; z++) if (km[z][k] <= half[z] && km[z][k] < best) { best = km[z][k]; o[k] = z; } } return o; }

    // Draws shaded relief of the grid (north up, longitude squeezed by the cosine of the middle latitude) with the values painted on the land.
    // v: 0 to 1, below 0 = relief only. pal: 256 colours RRGGBB. Returns width and height.
    public int[] Paint(string outPng, float[] v, uint[] pal, double latS, double latN, double lonW, double lonE, int width, double alpha)
    {
        int w = width, h = (int)Math.Round(width * (latN - latS) / ((lonE - lonW) * Math.Cos((latS + latN) / 2 * Math.PI / 180))); var px = new int[w * h]; int s = F / 5;
        Parallel.For(0, h, new ParallelOptions { MaxDegreeOfParallelism = 3 }, j =>
        {
            for (int i = 0; i < w; i++)
            {
                double lon = lonW + (i + .5) * (lonE - lonW) / w; var q = Tif.ToXY(latN - (j + .5) * (latN - latS) / h, lon); double fx = (q[0] - X0) / 50, fy = (Y0 - q[1]) / 50; int a = (int)Math.Floor(fx), b = (int)Math.Floor(fy);
                if (a < 1 || b < 1 || a >= w5 - 1 || b >= h5 - 1) { px[j * w + i] = unchecked((int)0xFFF1EFEA); continue; }
                int p = b * w5 + a, k = (b / s) * W + a / s; if (sea5[p] == 1) { px[j * w + i] = unchecked((int)0xFFC9D6DF); continue; }
                double dx = (z5[p + 1] - z5[p - 1]) / 100.0 * 12, dy = (z5[p - w5] - z5[p + w5]) / 100.0 * 12, t = (lon + 45) * Math.PI / 180, de = dx * Math.Cos(t) + dy * Math.Sin(t), dn = -dx * Math.Sin(t) + dy * Math.Cos(t);
                double g = 255 * Math.Max(0, Math.Min(1, (0.78 + (de - dn) * 0.5) / Math.Sqrt(1 + de * de + dn * dn))); int r = (int)g, gr = (int)g, bl = (int)g;
                if (v != null && v[k] >= 0 && Land[k] > 0) { uint c = pal[Math.Max(0, Math.Min(255, (int)(v[k] * 255.999)))]; double sh = 0.6 + 0.4 * g / 200.0; r = (int)Math.Min(255, g * (1 - alpha) + ((c >> 16) & 255) * alpha * sh); gr = (int)Math.Min(255, g * (1 - alpha) + ((c >> 8) & 255) * alpha * sh); bl = (int)Math.Min(255, g * (1 - alpha) + (c & 255) * alpha * sh); }
                px[j * w + i] = unchecked((int)0xFF000000) | r << 16 | gr << 8 | bl;
            }
        });
        using (var bm = new Bitmap(w, h, PixelFormat.Format32bppArgb)) { var d = bm.LockBits(new Rectangle(0, 0, w, h), ImageLockMode.WriteOnly, PixelFormat.Format32bppArgb); Marshal.Copy(px, 0, d.Scan0, px.Length); bm.UnlockBits(d); bm.Save(outPng, ImageFormat.Png); }
        return new[] { w, h };
    }
}
