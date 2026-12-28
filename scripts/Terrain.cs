// Terrain classes for north-west King William Island from ArcticDEM. Called by scripts\build_terrain.ps1, which holds the settings.
// Memory is kept low on purpose: 10 m grids for the whole area, 2 m data only in small windows.
using System;
using System.Collections.Generic;
using System.Threading.Tasks;

public class Terrain
{
    public double X0, Y0; public int W, H;                 // 10 m output grid, outer corner of the top left cell
    public float[] Z;                                      // height above the DEM's own sea level, m
    public byte[] Cls, Slope, Relief, Sea;                 // class; slope in quarter degrees; ridge relief in 5 cm steps; 1 = sea
    public double A, B, C, SeaRms; public int SeaBlocks;   // sea level = EGM96 + A + B*x + C*y (x, y in 100 km from the corner)
    Tif geoid; float[] gg; const int GS = 100;             // geoid nodes every 100 cells (1 km)
    int gw, gh;

    public Terrain(double x0, double y0, int w, int h, Tif geoidGrid) { X0 = x0; Y0 = y0; W = w; H = h; geoid = geoidGrid; }

    double Geoid96(double lat, double lon)
    {
        double fx = (lon - geoid.X0) / geoid.Px - 0.5, fy = (geoid.Y0 - lat) / geoid.Py - 0.5; int x = (int)Math.Floor(fx), y = (int)Math.Floor(fy);
        var v = geoid.Read(x, y, 2, 2); fx -= x; fy -= y;
        return v[0] * (1 - fx) * (1 - fy) + v[1] * fx * (1 - fy) + v[2] * (1 - fx) * fy + v[3] * fx * fy;
    }
    // EGM96 + fitted plane at a map position
    public double SeaLevel(double x, double y)
    {
        double fx = (x - X0) / (GS * 10), fy = (Y0 - y) / (GS * 10); int i = Math.Max(0, Math.Min(gw - 2, (int)fx)), j = Math.Max(0, Math.Min(gh - 2, (int)fy)); fx -= i; fy -= j;
        double g = gg[j * gw + i] * (1 - fx) * (1 - fy) + gg[j * gw + i + 1] * fx * (1 - fy) + gg[(j + 1) * gw + i] * (1 - fx) * fy + gg[(j + 1) * gw + i + 1] * fx * fy;
        return g + A + B * (x - X0) / 1e5 + C * (y - Y0) / 1e5;
    }
    public static float[] Mosaic(Tif[] t, double x0, double y0, int w, int h, double px)
    {
        float[] o = null;
        foreach (var f in t)
        {
            int dx = (int)Math.Round((x0 - f.X0) / px), dy = (int)Math.Round((f.Y0 - y0) / px);
            if (dx + w <= 0 || dy + h <= 0 || dx >= f.W || dy >= f.H) continue;
            var v = f.Read(dx, dy, w, h); if (o == null) o = v; else for (int i = 0; i < o.Length; i++) if (float.IsNaN(o[i])) o[i] = v[i];
        }
        if (o == null) { o = new float[w * h]; for (int i = 0; i < o.Length; i++) o[i] = float.NaN; }
        return o;
    }

    public void Load(Tif[] t10)
    {
        gw = W / GS + 2; gh = H / GS + 2; gg = new float[gw * gh];
        for (int j = 0; j < gh; j++) for (int i = 0; i < gw; i++) { var ll = Tif.ToLL(X0 + i * GS * 10.0, Y0 - j * GS * 10.0); gg[j * gw + i] = (float)Geoid96(ll[0], ll[1]); }
        Z = new float[W * H]; const int S = 200;
        Parallel.For(0, (H + S - 1) / S, new ParallelOptions { MaxDegreeOfParallelism = 2 }, k => { int h = Math.Min(S, H - k * S); var v = Mosaic(t10, X0, Y0 - k * S * 10.0, W, h, 10); Array.Copy(v, 0, Z, (long)k * S * W, v.Length); });
        // sea level: flat 1 km blocks near the geoid; lakes stand higher, so blocks above the fit are dropped step by step
        var px = new List<double[]>(); var s = new float[GS * GS];
        for (int j = 0; j + GS <= H; j += GS) for (int i = 0; i + GS <= W; i += GS)
            {
                int n = 0; for (int y = 0; y < GS; y++) for (int x = 0; x < GS; x++) { float z = Z[(j + y) * W + i + x]; if (!float.IsNaN(z)) s[n++] = z; }
                if (n < GS * GS * 0.98) continue; Array.Sort(s, 0, n); if (s[(int)(n * .95)] - s[(int)(n * .05)] > 0.35) continue;
                double mx = X0 + (i + GS / 2) * 10.0, my = Y0 - (j + GS / 2) * 10.0, d = s[n / 2] - SeaLevel(mx, my); if (Math.Abs(d) < 3) px.Add(new[] { (mx - X0) / 1e5, (my - Y0) / 1e5, d });
            }
        for (int it = 0; it < 8; it++)
        {
            var m = new double[3, 4]; foreach (var q in px) { var r = new[] { 1, q[0], q[1] }; for (int a = 0; a < 3; a++) { for (int b = 0; b < 3; b++) m[a, b] += r[a] * r[b]; m[a, 3] += r[a] * q[2]; } }
            for (int a = 0; a < 3; a++) for (int k = 0; k < 3; k++) if (k != a) { double w = m[k, a] / m[a, a]; for (int b = a; b < 4; b++) m[k, b] -= w * m[a, b]; }
            A = m[0, 3] / m[0, 0]; B = m[1, 3] / m[1, 1]; C = m[2, 3] / m[2, 2];
            double ss = 0; foreach (var q in px) ss += Math.Pow(q[2] - A - B * q[0] - C * q[1], 2); SeaRms = Math.Sqrt(ss / px.Count); SeaBlocks = px.Count;
            double lim = Math.Max(0.25, 2 * SeaRms); if (it < 7) px.RemoveAll(q => Math.Abs(q[2] - A - B * q[0] - C * q[1]) > lim);
        }
        Parallel.For(0, H, y => { for (int x = 0; x < W; x++) Z[y * W + x] -= (float)SeaLevel(X0 + x * 10 + 5, Y0 - y * 10 - 5); });
    }

    // sea = everything joined to open water below 'top'; slope from the 10 m grid
    public void SeaAndSlope(float top, int seedX, int seedY)
    {
        Sea = new byte[W * H]; Slope = new byte[W * H]; Cls = new byte[W * H]; Relief = new byte[W * H];
        var q = new Queue<int>(); int s0 = seedY * W + seedX; if (!(Z[s0] < top)) throw new Exception("the seed is not in the sea: " + Z[s0]); Sea[s0] = 1; q.Enqueue(s0);
        while (q.Count > 0)
        {
            int p = q.Dequeue(), x = p % W, y = p / W;
            for (int k = 0; k < 4; k++) { int a = x + (k == 0 ? 1 : k == 1 ? -1 : 0), b = y + (k == 2 ? 1 : k == 3 ? -1 : 0); if (a < 0 || b < 0 || a >= W || b >= H) continue; int r = b * W + a; if (Sea[r] == 0 && (Z[r] < top || float.IsNaN(Z[r]))) { Sea[r] = 1; q.Enqueue(r); } }
        }
        Parallel.For(1, H - 1, y =>
        {
            for (int x = 1; x < W - 1; x++)
            {
                int p = y * W + x; float a = Z[p - W - 1], b = Z[p - W], c = Z[p - W + 1], d = Z[p - 1], f = Z[p + 1], g = Z[p + W - 1], h = Z[p + W], i = Z[p + W + 1];
                double dx = (c + 2 * f + i - a - 2 * d - g) / 80, dy = (g + 2 * h + i - a - 2 * b - c) / 80, sl = Math.Atan(Math.Sqrt(dx * dx + dy * dy)) * 180 / Math.PI;
                Slope[p] = double.IsNaN(sl) ? (byte)255 : (byte)Math.Min(254, Math.Round(sl * 4));
            }
        });
    }

    // The open water of ArcticDEM v4.1 is an artificial fill; the real surface shows only within about 1 km of the shore, and lies lower.
    // So the level is measured again in the strip 150-400 m off the shore, in blocks of 'blk' cells, and a plane through the block medians is taken off.
    public List<string> ShoreLevels = new List<string>(); public double ShoreRms; public int ShoreBlocks;
    public void FixSeaLevel(int blk, float top)
    {
        for (int round = 0; round < 3; round++)
        {
            var dist = new byte[W * H]; var q = new Queue<int>(); for (int p = 0; p < Sea.Length; p++) if (Sea[p] == 0) { int x = p % W; if ((x > 0 && Sea[p - 1] == 1) || (x < W - 1 && Sea[p + 1] == 1) || (p >= W && Sea[p - W] == 1) || (p < Sea.Length - W && Sea[p + W] == 1)) q.Enqueue(p); }
            var pts = new Dictionary<int, List<float>>();
            while (q.Count > 0)
            {
                int p = q.Dequeue(), x = p % W, y = p / W; if (dist[p] >= 40) continue;
                for (int k = 0; k < 4; k++) { int a = x + (k == 0 ? 1 : k == 1 ? -1 : 0), b = y + (k == 2 ? 1 : k == 3 ? -1 : 0); if (a < 0 || b < 0 || a >= W || b >= H) continue; int r = b * W + a; if (Sea[r] == 0 || dist[r] > 0) continue; dist[r] = (byte)(dist[p] + 1); q.Enqueue(r); if (dist[r] >= 15 && !float.IsNaN(Z[r])) { int key = (b / blk) * 1000 + a / blk; List<float> l; if (!pts.TryGetValue(key, out l)) pts[key] = l = new List<float>(); l.Add(Z[r]); } }
            }
            var m = new List<double[]>(); foreach (var e in pts) if (e.Value.Count >= 800) { e.Value.Sort(); m.Add(new[] { (e.Key % 1000 + .5) * blk / 1e4, -(e.Key / 1000 + .5) * blk / 1e4, e.Value[e.Value.Count / 2], e.Value.Count }); }
            double a0 = 0, a1 = 0, a2 = 0; var use = new List<double[]>(m); if (use.Count == 0) throw new Exception("no shore blocks");
            for (int it = 0; it < 5; it++)
            {
                if (use.Count < 8) { var v = new List<double>(); foreach (var e in use) v.Add(e[2]); v.Sort(); a0 = v[v.Count / 2]; a1 = a2 = 0; break; }
                var n = new double[3, 4]; foreach (var e in use) { var r = new[] { 1, e[0], e[1] }; for (int i = 0; i < 3; i++) { for (int j = 0; j < 3; j++) n[i, j] += r[i] * r[j]; n[i, 3] += r[i] * e[2]; } }
                for (int i = 0; i < 3; i++) for (int k = 0; k < 3; k++) if (k != i) { double w = n[k, i] / n[i, i]; for (int j = i; j < 4; j++) n[k, j] -= w * n[i, j]; }
                a0 = n[0, 3] / n[0, 0]; a1 = n[1, 3] / n[1, 1]; a2 = n[2, 3] / n[2, 2];
                double ss = 0; foreach (var e in use) ss += Math.Pow(e[2] - a0 - a1 * e[0] - a2 * e[1], 2); double lim = Math.Max(0.3, 2 * Math.Sqrt(ss / use.Count)); if (it < 4) use.RemoveAll(e => Math.Abs(e[2] - a0 - a1 * e[0] - a2 * e[1]) > lim);
            }
            { double ss = 0; foreach (var e in use) ss += Math.Pow(e[2] - a0 - a1 * e[0] - a2 * e[1], 2); ShoreRms = Math.Sqrt(ss / use.Count); ShoreBlocks = use.Count; }
            ShoreLevels.Add("round " + (round + 1) + ": " + use.Count + " of " + m.Count + " blocks, level " + a0.ToString("0.00") + " + " + a1.ToString("0.00") + "x + " + a2.ToString("0.00") + "y (x, y in 100 km), scatter " + ShoreRms.ToString("0.00") + " m");
            A += a0; B += a1; C += a2;
            Parallel.For(0, H, y => { for (int x = 0; x < W; x++) Z[y * W + x] -= (float)(a0 + a1 * (x * 10 + 5) / 1e5 - a2 * (y * 10 + 5) / 1e5); });
            // give back to the land what the first, too high, water line had covered: grow from the land over cells above 'top'
            var g = new Queue<int>(); var steps = new byte[W * H]; for (int p = 0; p < Sea.Length; p++) if (Sea[p] == 0) g.Enqueue(p);
            while (g.Count > 0) { int p = g.Dequeue(), x = p % W, y = p / W; if (steps[p] >= 100) continue; for (int k = 0; k < 4; k++) { int a = x + (k == 0 ? 1 : k == 1 ? -1 : 0), b = y + (k == 2 ? 1 : k == 3 ? -1 : 0); if (a < 0 || b < 0 || a >= W || b >= H) continue; int r = b * W + a; if (Sea[r] == 1 && Z[r] > top && !Smooth(a, b)) { Sea[r] = 0; steps[r] = (byte)(steps[p] + 1); g.Enqueue(r); } } }
        }
    }

    // artificial water is far smoother than any ground: less than 6 cm of relief in 50 m
    bool Smooth(int x, int y) { if (x < 2 || y < 2 || x >= W - 2 || y >= H - 2) return true; float lo = 1e9f, hi = -1e9f; for (int b = -2; b <= 2; b++) for (int a = -2; a <= 2; a++) { float q = Z[(y + b) * W + x + a]; if (q < lo) lo = q; if (q > hi) hi = q; } return !(hi - lo >= 0.06f); }

    public float[] Above(double shore) { var o = new float[Z.Length]; for (int i = 0; i < o.Length; i++) o[i] = Sea[i] == 1 ? float.NaN : Z[i] - (float)shore; return o; }
    // 1 = could carry a stone vault: crest, beach flight or high ground, gentle enough, and above the reach of the sea in 1847
    public byte[] Fit; public ushort[] Dist;                                  // Dist: metres/10 to the 1847 shore, in thirds of a cell
    public void Suit(double shore, double reach, double maxSlope)
    {
        Fit = new byte[W * H]; Dist = new ushort[W * H];
        for (int p = 0; p < Fit.Length; p++) { int c = Cls[p]; if ((c == 4 || c == 5 || c == 6 || c == 8) && Slope[p] / 4.0 <= maxSlope && Z[p] >= shore + reach) Fit[p] = 1; Dist[p] = (ushort)(Sea[p] == 1 || c == 1 ? 0 : 60000); }
        for (int y = 1; y < H; y++) for (int x = 1; x < W - 1; x++) { int p = y * W + x, d = Dist[p]; d = Math.Min(d, Math.Min(Dist[p - 1] + 3, Math.Min(Dist[p - W] + 3, Math.Min(Dist[p - W - 1] + 4, Dist[p - W + 1] + 4)))); Dist[p] = (ushort)d; }
        for (int y = H - 2; y >= 0; y--) for (int x = W - 2; x > 0; x--) { int p = y * W + x, d = Dist[p]; d = Math.Min(d, Math.Min(Dist[p + 1] + 3, Math.Min(Dist[p + W] + 3, Math.Min(Dist[p + W + 1] + 4, Dist[p + W - 1] + 4)))); Dist[p] = (ushort)d; }
    }
    // figures for the ground within hw metres of a line (or point): land km2, km2 of each class 1-8, fit km2, fit km2 within 1 km of the 1847 shore,
    // then of the fit ground: 10th, 50th, 90th percentile and top height above the 1847 shore, median slope
    public double[] Stats(double[] lx, double[] ly, double hw, double shore)
    {
        var o = new double[16]; var h = new List<float>(); var sl = new List<float>(); double top = double.NaN; int x0 = W, x1 = 0, y0 = H, y1 = 0;
        for (int i = 0; i < lx.Length; i++) { int a = (int)((lx[i] - X0) / 10), b = (int)((Y0 - ly[i]) / 10), r = (int)(hw / 10) + 2; x0 = Math.Min(x0, a - r); x1 = Math.Max(x1, a + r); y0 = Math.Min(y0, b - r); y1 = Math.Max(y1, b + r); }
        for (int y = Math.Max(0, y0); y < Math.Min(H, y1); y++) for (int x = Math.Max(0, x0); x < Math.Min(W, x1); x++)
            {
                int p = y * W + x; if (Sea[p] == 1 || float.IsNaN(Z[p])) continue; double X = X0 + x * 10 + 5, Y = Y0 - y * 10 - 5, best = 1e18;
                for (int i = 0; i < Math.Max(1, lx.Length - 1); i++) { int j = Math.Min(i + 1, lx.Length - 1); double vx = lx[j] - lx[i], vy = ly[j] - ly[i], L = vx * vx + vy * vy, t = L == 0 ? 0 : Math.Max(0, Math.Min(1, ((X - lx[i]) * vx + (Y - ly[i]) * vy) / L)), ex = X - lx[i] - t * vx, ey = Y - ly[i] - t * vy; best = Math.Min(best, ex * ex + ey * ey); }
                if (best > hw * hw) continue; o[0]++; if (Cls[p] > 0) o[Cls[p]]++; double z = Z[p] - shore; if (double.IsNaN(top) || z > top) top = z;
                if (Fit[p] == 1) { o[9]++; if (Dist[p] <= 300) o[10]++; h.Add((float)z); sl.Add(Slope[p] / 4f); }
            }
        for (int i = 0; i <= 10; i++) o[i] /= 1e4; h.Sort(); sl.Sort(); int n = h.Count; if (n > 0) { o[11] = h[n / 10]; o[12] = h[n / 2]; o[13] = h[n * 9 / 10]; o[15] = sl[n / 2]; } o[14] = top; return o;
    }

    // patches in the water that never rise above 'height' are water, not islands
    public int DropFalseIslands(double height)
    {
        var seen = new bool[W * H]; var l = new List<int>(); int n = 0;
        for (int s = 0; s < Sea.Length; s++)
        {
            if (Sea[s] == 1 || seen[s]) continue; l.Clear(); l.Add(s); seen[s] = true; bool up = false;
            for (int i = 0; i < l.Count; i++) { int p = l[i], x = p % W, y = p / W; if (Z[p] >= height) up = true; for (int k = 0; k < 4; k++) { int a = x + (k == 0 ? 1 : k == 1 ? -1 : 0), b = y + (k == 2 ? 1 : k == 3 ? -1 : 0); if (a < 0 || b < 0 || a >= W || b >= H) continue; int r = b * W + a; if (Sea[r] == 0 && !seen[r]) { seen[r] = true; l.Add(r); } } }
            if (!up) { n++; foreach (int p in l) Sea[p] = 1; }
        }
        return n;
    }

    static void Box(float[] v, float[] t, int w, int h, int r)
    {   // running mean, both directions; values outside the window are left out
        for (int y = 0; y < h; y++) { double s = 0; int n = 0, o = y * w; for (int x = 0; x < Math.Min(r, w); x++) { s += v[o + x]; n++; } for (int x = 0; x < w; x++) { if (x + r < w) { s += v[o + x + r]; n++; } if (x - r - 1 >= 0) { s -= v[o + x - r - 1]; n--; } t[o + x] = (float)(s / n); } }
        for (int x = 0; x < w; x++) { double s = 0; int n = 0; for (int y = 0; y < Math.Min(r, h); y++) { s += t[y * w + x]; n++; } for (int y = 0; y < h; y++) { if (y + r < h) { s += t[(y + r) * w + x]; n++; } if (y - r - 1 >= 0) { s -= t[(y - r - 1) * w + x]; n--; } v[y * w + x] = (float)(s / n); } }
    }

    // ridges from the 2 m data. minRelief: height above the ground within about 30 m; share: part of a 10 m cell that must be ridge
    public void Ridges(Tif[] t2, double minRelief, double minCurv, double share)
    {
        const int N = 300, M = 80; int bw = (W + N - 1) / N, bh = (H + N - 1) / N;
        Parallel.For(0, bw * bh, new ParallelOptions { MaxDegreeOfParallelism = 3 }, k =>
        {
            int cx = (k % bw) * N, cy = (k / bw) * N, cw = Math.Min(N, W - cx), ch = Math.Min(N, H - cy); bool land = false;
            for (int y = cy; y < cy + ch && !land; y++) for (int x = cx; x < cx + cw; x++) if (Sea[y * W + x] == 0) { land = true; break; }
            if (!land) return;
            int w = cw * 5 + 2 * M, h = ch * 5 + 2 * M; double ox = X0 + cx * 10 - M * 2, oy = Y0 - cy * 10 + M * 2;
            var z = Mosaic(t2, ox, oy, w, h, 2); bool any = false; double sl = SeaLevel(ox + w, oy - h);
            var bad = new bool[z.Length]; float last = 0; for (int i = 0; i < z.Length; i++) { if (float.IsNaN(z[i])) { bad[i] = true; z[i] = last; } else { z[i] -= (float)sl; last = z[i]; any = true; } }
            if (!any) return;
            var t = new float[z.Length]; Box(z, t, w, h, 2); Box(z, t, w, h, 2);                         // about 6-8 m smoothing
            var b = (float[])z.Clone(); Box(b, t, w, h, 15);                                              // mean of the 60 m square round it
            var g = (float[])b.Clone(); Box(g, t, w, h, 40);                                              // broad slope of the ground
            for (int y = 0; y < ch; y++) for (int x = 0; x < cw; x++)
                {
                    int cell = (cy + y) * W + cx + x; if (Sea[cell] == 1) continue; int beach = 0, other = 0; double top = 0;
                    for (int v = 0; v < 5; v++) for (int u = 0; u < 5; u++)
                        {
                            int p = (M + y * 5 + v) * w + M + x * 5 + u; if (bad[p]) continue; double rel = z[p] - b[p]; if (rel < minRelief) continue; const int D = 3; const double Q = 36;
                            double xx = (z[p + D] - 2 * z[p] + z[p - D]) / Q, yy = (z[p + D * w] - 2 * z[p] + z[p - D * w]) / Q, xy = (z[p + D * w + D] - z[p + D * w - D] - z[p - D * w + D] + z[p - D * w - D]) / (4 * Q);
                            double m = (xx + yy) / 2, q = Math.Sqrt((xx - yy) * (xx - yy) / 4 + xy * xy), l1 = m - q, l2 = m + q;      // l1: curvature across the crest
                            if (l1 > -minCurv || Math.Abs(l2) > 0.6 * -l1) continue;
                            double ex = xy, ey = l1 - xx; if (Math.Abs(ex) + Math.Abs(ey) < 1e-9) { ex = xx < yy ? 1 : 0; ey = 1 - ex; }
                            double gx = (g[p + 20] - g[p - 20]) / 80, gy = (g[p + 20 * w] - g[p - 20 * w]) / 80, gl = Math.Sqrt(gx * gx + gy * gy), el = Math.Sqrt(ex * ex + ey * ey);
                            if (gl > 0.002 && Math.Abs(gx * ex + gy * ey) / (gl * el) > 0.82) beach++; else other++;                    // crest runs along the contour, within 35 degrees
                            if (rel > top) top = rel;
                        }
                    if (beach + other >= share * 25) { Cls[cell] = (byte)(beach >= other ? 4 : 5); Relief[cell] = (byte)Math.Min(255, Math.Round(top * 20)); }
                }
        });
    }

    // drop short pieces: a crest must join at least 'min' cells
    public int Clean(int min)
    {
        var seen = new byte[W * H]; var list = new List<int>(); int kept = 0;
        for (int s = 0; s < Cls.Length; s++)
        {
            if (seen[s] == 1 || (Cls[s] != 4 && Cls[s] != 5)) continue; list.Clear(); list.Add(s); seen[s] = 1; int minx = W, maxx = 0, miny = H, maxy = 0;
            for (int i = 0; i < list.Count; i++)
            {
                int p = list[i], x = p % W, y = p / W; if (x < minx) minx = x; if (x > maxx) maxx = x; if (y < miny) miny = y; if (y > maxy) maxy = y;
                for (int b = -1; b <= 1; b++) for (int a = -1; a <= 1; a++) { int xx = x + a, yy = y + b; if (xx < 0 || yy < 0 || xx >= W || yy >= H) continue; int r = yy * W + xx; if (seen[r] == 0 && (Cls[r] == 4 || Cls[r] == 5)) { seen[r] = 1; list.Add(r); } }
            }
            if (Math.Max(maxx - minx, maxy - miny) + 1 < min) foreach (int p in list) { Cls[p] = 0; Relief[p] = 0; } else kept++;
        }
        return kept;
    }

    // the remaining land: 1 under water in 1847, 2 low (within 'reach' of the 1847 shore level), 3 other, 6 high ground, 7 steep, 8 ground between beach crests
    public void Classify(double shore, double reach, double high, double high3, double steep, double flight)
    {
        const int F = 5; int w = W / F, h = H / F, R = 10; var s = new float[w * h]; var n = new float[w * h]; var t = new float[w * h];
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { double a = 0; int c = 0; for (int v = 0; v < F; v++) for (int u = 0; u < F; u++) { int p = (y * F + v) * W + x * F + u; if (Sea[p] == 0 && !float.IsNaN(Z[p])) { a += Z[p]; c++; } } s[y * w + x] = (float)a / 25; n[y * w + x] = c / 25f; }
        var s3 = (float[])s.Clone(); var n3 = (float[])n.Clone(); Box(s3, t, w, h, 3 * R); Box(n3, t, w, h, 3 * R);         // the same in the 3 km square: finds broad flat summits                                                           // mean land height in the 1 km square round each 50 m cell
        Box(s, t, w, h, R); Box(n, t, w, h, R);                                                           // mean land height in the 1 km square round each 50 m cell
        // share of beach crest in the 210 m square round each 50 m cell
        var cr = new float[w * h]; for (int y = 0; y < h * F; y++) for (int x = 0; x < w * F; x++) if (Cls[y * W + x] == 4) cr[(y / F) * w + x / F] += 1f / (F * F); Box(cr, t, w, h, 2);
        Parallel.For(1, H - 1, y =>
        {
            for (int x = 1; x < W - 1; x++)
            {
                int p = y * W + x; if (Sea[p] == 1) { Cls[p] = 0; Relief[p] = 0; continue; } if (float.IsNaN(Z[p])) { Cls[p] = 0; continue; }
                                int k = Math.Min(h - 1, y / F) * w + Math.Min(w - 1, x / F); double above = Z[p] - s[k] / Math.Max(0.02, n[k]), above3 = Z[p] - s3[k] / Math.Max(0.02, n3[k]);
                if (Z[p] < shore) { Cls[p] = 1; Relief[p] = 0; } else if (Slope[p] / 4.0 > steep && Slope[p] < 255) Cls[p] = 7; else if (Cls[p] == 4 || Cls[p] == 5) continue;
                else if (Z[p] < shore + reach) Cls[p] = 2; else if (above >= high || above3 >= high3) Cls[p] = 6; else if (cr[k] >= flight) Cls[p] = 8; else Cls[p] = 3;
            }
        });
    }
}
