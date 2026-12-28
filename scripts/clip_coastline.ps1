# Cuts the King William Island region out of the Natural Earth 1:10m land files (public domain).
#   in : gis\coastline\ne_10m_land.geojson, gis\coastline\ne_10m_minor_islands.geojson
#   out: gis\coastline\region_land.geojson   (used by build_search_map.ps1)
#        a report of how far each anchor point lies from the nearest shore
# Land edges along the cutting box are not shores; the box is larger than the map view.
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$dir = "$root\gis\coastline"
Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Globalization; using System.IO; using System.Text;
public static class Coast {
  static readonly CultureInfo I = CultureInfo.InvariantCulture;
  public const double W=-105.5,E=-92.0,S=66.8,N=71.2;
  // every innermost [[x,y],...] list is one ring
  public static List<List<double[]>> Rings(string path) {
    string t = File.ReadAllText(path); var all = new List<List<double[]>>(); int p = t.IndexOf("\"coordinates\"");
    while (p >= 0) {
      int stop = t.IndexOf('}', p); int i = p;
      while (true) {
        int end = t.IndexOf("]]", i); if (end < 0 || end > stop) break;
        int beg = t.LastIndexOf("[[", end); if (beg < i) { i = end + 1; continue; }
        var ring = new List<double[]>();
        foreach (string s in t.Substring(beg + 2, end - beg - 2).Split(new[]{"],["}, StringSplitOptions.None)) { string[] q = s.Split(','); ring.Add(new[]{double.Parse(q[0],I), double.Parse(q[1],I)}); }
        all.Add(ring); i = end + 2;
      }
      p = t.IndexOf("\"coordinates\"", stop);
    }
    return all;
  }
  static List<double[]> Cut(List<double[]> r, int ax, double v, bool keepAbove) {
    var o = new List<double[]>(); if (r.Count == 0) return o; double[] a = r[r.Count-1];
    foreach (double[] b in r) {
      bool ia = keepAbove ? a[ax] >= v : a[ax] <= v, ib = keepAbove ? b[ax] >= v : b[ax] <= v;
      if (ia != ib) { double f = (v - a[ax]) / (b[ax] - a[ax]); var c = new[]{a[0]+f*(b[0]-a[0]), a[1]+f*(b[1]-a[1])}; c[ax] = v; o.Add(c); }
      if (ib) o.Add(b); a = b;
    }
    return o;
  }
  public static List<List<double[]>> Clip(List<List<double[]>> rings) {
    var o = new List<List<double[]>>();
    foreach (var r0 in rings) { var r = Cut(Cut(Cut(Cut(r0,0,W,true),0,E,false),1,S,true),1,N,false); if (r.Count >= 3) o.Add(r); }
    return o;
  }
  static bool OnBox(double[] a, double[] b) { return (a[0]==W&&b[0]==W)||(a[0]==E&&b[0]==E)||(a[1]==S&&b[1]==S)||(a[1]==N&&b[1]==N); }
  // returns { km to nearest shore, 1 if on land, longitude and latitude of that shore point }
  public static double[] Near(List<List<double[]>> rings, double lon, double lat) {
    double kx = 111.2*Math.Cos(lat*Math.PI/180), ky = 111.2, best = 1e9, bx=0, by=0; bool inside = false;
    foreach (var r in rings) { double[] a = r[r.Count-1]; foreach (double[] b in r) {
      if ((a[1] > lat) != (b[1] > lat) && lon < (b[0]-a[0])*(lat-a[1])/(b[1]-a[1])+a[0]) inside = !inside;
      if (!OnBox(a,b)) { double dx=(b[0]-a[0])*kx, dy=(b[1]-a[1])*ky, px=(lon-a[0])*kx, py=(lat-a[1])*ky, L=dx*dx+dy*dy, f=L==0?0:Math.Max(0,Math.Min(1,(px*dx+py*dy)/L));
        double d=Math.Sqrt((px-f*dx)*(px-f*dx)+(py-f*dy)*(py-f*dy)); if (d<best) { best=d; bx=a[0]+f*(b[0]-a[0]); by=a[1]+f*(b[1]-a[1]); } }
      a = b; } }
    return new[]{best, inside?1:0, bx, by};
  }
  public static string Json(List<List<double[]>> rings) {
    var s = new StringBuilder("["); for (int i=0;i<rings.Count;i++) { if (i>0) s.Append(','); s.Append('['); var r=rings[i];
      for (int j=0;j<=r.Count;j++) { var p=r[j%r.Count]; if (j>0) s.Append(','); s.AppendFormat(I,"[{0:0.####},{1:0.####}]",p[0],p[1]); } s.Append(']'); }
    return s.Append(']').ToString();
  }
}
'@
$rings = [Coast]::Clip([Coast]::Rings("$dir\ne_10m_land.geojson"))
$n1 = $rings.Count
$rings.AddRange([Coast]::Clip([Coast]::Rings("$dir\ne_10m_minor_islands.geojson")))
$each = @($rings | ForEach-Object { $one = New-Object 'Collections.Generic.List[Collections.Generic.List[double[]]]'; $one.Add($_); '{"type":"Feature","properties":{},"geometry":{"type":"Polygon","coordinates":' + [Coast]::Json($one) + '}}' })
$out = '{"type":"FeatureCollection","source":"Natural Earth 1:10m land and minor islands, public domain, cut to the region","features":[' + ($each -join ",`n") + ']}'
[IO.File]::WriteAllText("$dir\region_land.geojson", $out, (New-Object Text.UTF8Encoding($false)))
"$n1 land pieces and $($rings.Count - $n1) minor islands kept; $(($rings | ForEach-Object { $_.Count } | Measure-Object -Sum).Sum) points; $([Math]::Round($out.Length/1kb)) KB"
$inv = [Globalization.CultureInfo]::InvariantCulture
Import-Csv "$root\gis\anchor_points.csv" -Encoding UTF8 | ForEach-Object {
    $q = [Coast]::Near($rings, [double]::Parse($_.lon, $inv), [double]::Parse($_.lat, $inv))
    [pscustomobject]@{ point = $_.name; kind = $_.kind; km_to_shore = [Math]::Round($q[0], 1); on_land = [bool]$q[1] }
} | Sort-Object km_to_shore -Descending | Format-Table -AutoSize | Out-String -Width 120
# western end of King William Island: the ring that holds the island's own gazetteer position
foreach ($r in $rings) {
    $one = New-Object 'Collections.Generic.List[Collections.Generic.List[double[]]]'; $one.Add($r)
    if ([Coast]::Near($one, -97.416667, 69.166667)[1] -eq 1) {
        $w = $r | Sort-Object { $_[0] } | Select-Object -First 1; $n = $r | Sort-Object { -$_[1] } | Select-Object -First 1
        "King William Island in Natural Earth: $($r.Count) points; westernmost $([Math]::Round($w[0],3)), $([Math]::Round($w[1],3)); northernmost $([Math]::Round($n[0],3)), $([Math]::Round($n[1],3))"
    }
}
