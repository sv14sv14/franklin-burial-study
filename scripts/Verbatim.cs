// Finds wording copied from a source text. Used by build_public_tables.ps1 (to cut such wording
// out of rows whose quotation is withheld) and by check_repository.ps1 (to prove none is left).
// A text is indexed by the hash of every window of W characters, with white space squashed to
// single spaces, so a passage is found wherever it sits and however the source wraps its lines.
// Written for the C# 5 compiler that Windows PowerShell 5.1 carries.
using System;
using System.Collections.Generic;
using System.Text;

public static class Verbatim
{
    public class Index
    {
        public int W;
        public HashSet<long> Hashes = new HashSet<long>();
        public List<string> Texts = new List<string>();
    }

    public static string Squash(string s)
    {
        StringBuilder sb = new StringBuilder(s.Length);
        bool space = false;
        foreach (char c in s)
        {
            if (char.IsWhiteSpace(c)) { if (!space) sb.Append(' '); space = true; }
            else { sb.Append(c); space = false; }
        }
        return sb.ToString();
    }

    static long Hash(string s, int at, int w)
    {
        unchecked
        {
            long h = 1469598103934665603L;
            for (int i = 0; i < w; i++) { h ^= s[at + i]; h *= 1099511628211L; }
            return h;
        }
    }

    public static Index Build(string[] texts, int w)
    {
        Index ix = new Index();
        ix.W = w;
        foreach (string raw in texts)
        {
            string t = Squash(raw);
            ix.Texts.Add(t);
            for (int i = 0; i + w <= t.Length; i++) ix.Hashes.Add(Hash(t, i, w));
        }
        return ix;
    }

    // Length of the run starting at 'at' in 'text' that the index also holds (0 if none of W or more).
    static int RunAt(Index ix, string text, int at)
    {
        if (at + ix.W > text.Length) return 0;
        if (!ix.Hashes.Contains(Hash(text, at, ix.W))) return 0;
        string window = text.Substring(at, ix.W);
        int best = 0;
        foreach (string t in ix.Texts)
        {
            int from = 0;
            while (true)
            {
                int p = t.IndexOf(window, from, StringComparison.Ordinal);
                if (p < 0) break;
                int n = ix.W;
                while (at + n < text.Length && p + n < t.Length && text[at + n] == t[p + n]) n++;
                if (n > best) best = n;
                from = p + 1;
                if (best >= text.Length - at) break;
            }
        }
        return best;
    }

    public static Index BuildFromFiles(string[] paths, int w)
    {
        List<string> texts = new List<string>();
        foreach (string p in paths) texts.Add(System.IO.File.ReadAllText(p));
        return Build(texts.ToArray(), w);
    }

    // Texts only, no hashes: enough for Holds().
    public static Index TextsFromFiles(string[] paths)
    {
        Index ix = new Index();
        foreach (string p in paths) ix.Texts.Add(Squash(System.IO.File.ReadAllText(p)));
        return ix;
    }

    // Every run of minLen characters or more that 'text' shares with the index: start, length.
    // A run that 'allow' holds as well is let through (words that an open source also prints).
    public static List<int[]> Runs(Index ix, Index allow, string text, int minLen)
    {
        List<int[]> found = new List<int[]>();
        if (string.IsNullOrEmpty(text)) return found;
        int i = 0;
        while (i + ix.W <= text.Length)
        {
            int n = RunAt(ix, text, i);
            if (n >= minLen)
            {
                if (allow == null || !Holds(allow, text.Substring(i, n))) found.Add(new int[] { i, n });
                i += n;
            }
            else i++;
        }
        return found;
    }

    public static List<int[]> Runs(Index ix, string text, int minLen) { return Runs(ix, null, text, minLen); }

    public static int Longest(Index ix, Index allow, string text, int minLen)
    {
        int best = 0;
        foreach (int[] r in Runs(ix, allow, text, minLen)) if (r[1] > best) best = r[1];
        return best;
    }

    public static string Cut(Index ix, Index allow, string text, int minLen, int keep)
    {
        List<int[]> runs = Runs(ix, allow, text, minLen);
        if (runs.Count == 0) return text;
        StringBuilder sb = new StringBuilder(text.Length);
        int pos = 0;
        foreach (int[] r in runs)
        {
            sb.Append(text, pos, r[0] - pos);
            sb.Append(text, r[0], keep);
            sb.Append(" [...]");
            pos = r[0] + r[1];
        }
        sb.Append(text, pos, text.Length - pos);
        return sb.ToString();
    }

    public static int Longest(Index ix, string text)
    {
        int best = 0;
        foreach (int[] r in Runs(ix, text, ix.W)) if (r[1] > best) best = r[1];
        return best;
    }

    // The text with each shared run of minLen or more cut to its first 'keep' characters and marked.
    public static string Cut(Index ix, string text, int minLen, int keep)
    {
        List<int[]> runs = Runs(ix, text, minLen);
        if (runs.Count == 0) return text;
        StringBuilder sb = new StringBuilder(text.Length);
        int pos = 0;
        foreach (int[] r in runs)
        {
            sb.Append(text, pos, r[0] - pos);
            sb.Append(text, r[0], keep);
            sb.Append(" [...]");
            pos = r[0] + r[1];
        }
        sb.Append(text, pos, text.Length - pos);
        return sb.ToString();
    }

    // True if the passage is also in the index (used to let through words an open source prints too).
    public static bool Holds(Index ix, string passage)
    {
        foreach (string t in ix.Texts) if (t.IndexOf(passage, StringComparison.Ordinal) >= 0) return true;
        return false;
    }
}
