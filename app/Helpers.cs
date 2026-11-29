using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;

// ---------------------------------------------------------------- Analisador de disco
public class PastaNo
{
    public string Nome;
    public string Caminho;
    public long Tamanho;
    public long Arquivos;
    public PastaNo Pai;
    public List<PastaNo> Filhas = new List<PastaNo>();
    public bool SemAcesso;
}

public class ArquivoGrande
{
    public string Caminho { get; set; }
    public long Tamanho { get; set; }
    public string TamanhoTexto { get { return Disco.Fmt(Tamanho); } }
}

public static class Disco
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode, Pack = 4)]
    struct WIN32_FIND_DATA
    {
        public uint attr; public long c, a, w; public uint sizeHigh, sizeLow, r0, r1;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string name;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)] public string alt;
    }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr FindFirstFileExW(string path, int infoLevel, out WIN32_FIND_DATA data, int searchOp, IntPtr filter, int flags);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    static extern bool FindNextFileW(IntPtr h, out WIN32_FIND_DATA data);
    [DllImport("kernel32.dll")] static extern bool FindClose(IntPtr h);

    const uint DIR = 0x10, REPARSE = 0x400;
    static readonly IntPtr INVALID = new IntPtr(-1);

    public static volatile bool Cancelar;
    public static long ArquivosLidos;
    public static volatile string Atual = "";
    public static List<ArquivoGrande> Maiores = new List<ArquivoGrande>();
    const int MAX_MAIORES = 300;
    static long menorDosMaiores = 0;

    public static string Fmt(long b)
    {
        if (b >= 1L << 30) return string.Format("{0:N1} GB", b / 1073741824.0);
        if (b >= 1L << 20) return string.Format("{0:N0} MB", b / 1048576.0);
        if (b >= 1L << 10) return string.Format("{0:N0} KB", b / 1024.0);
        return b + " B";
    }

    public static PastaNo Analisar(string raiz)
    {
        Cancelar = false; ArquivosLidos = 0; Maiores = new List<ArquivoGrande>(); menorDosMaiores = 0;
        PastaNo no = new PastaNo { Nome = raiz, Caminho = raiz.TrimEnd('\\') };
        Ler(no, true);
        Maiores.Sort((x, y) => y.Tamanho.CompareTo(x.Tamanho));
        return no;
    }

    static void Ler(PastaNo no, bool coletar)
    {
        if (coletar && Cancelar) return;
        if (coletar) Atual = no.Caminho;
        WIN32_FIND_DATA d;
        // 1 = FindExInfoBasic, 2 = FIND_FIRST_EX_LARGE_FETCH
        IntPtr h = FindFirstFileExW(@"\\?\" + no.Caminho + @"\*", 1, out d, 0, IntPtr.Zero, 2);
        if (h == INVALID) { no.SemAcesso = true; return; }
        try
        {
            do
            {
                if (d.name == "." || d.name == "..") continue;
                if ((d.attr & DIR) != 0)
                {
                    if ((d.attr & REPARSE) != 0) continue; // nao segue atalhos de pasta (junctions)
                    PastaNo f = new PastaNo { Nome = d.name, Caminho = no.Caminho + "\\" + d.name, Pai = no };
                    no.Filhas.Add(f);
                }
                else
                {
                    long t = ((long)d.sizeHigh << 32) | d.sizeLow;
                    no.Tamanho += t; no.Arquivos++;
                    if (!coletar) continue;
                    Interlocked.Increment(ref ArquivosLidos);
                    if (t > menorDosMaiores || Maiores.Count < MAX_MAIORES) AddMaior(no.Caminho + "\\" + d.name, t);
                }
            } while (FindNextFileW(h, out d));
        }
        finally { FindClose(h); }

        foreach (PastaNo f in no.Filhas)
        {
            Ler(f, coletar);
            no.Tamanho += f.Tamanho; no.Arquivos += f.Arquivos;
        }
        no.Filhas.Sort((x, y) => y.Tamanho.CompareTo(x.Tamanho));
    }

    static void AddMaior(string caminho, long t)
    {
        if (t < 50L * 1024 * 1024) return; // so arquivos >= 50 MB
        Maiores.Add(new ArquivoGrande { Caminho = caminho, Tamanho = t });
        if (Maiores.Count > MAX_MAIORES * 2)
        {
            Maiores.Sort((x, y) => y.Tamanho.CompareTo(x.Tamanho));
            Maiores.RemoveRange(MAX_MAIORES, Maiores.Count - MAX_MAIORES);
            menorDosMaiores = Maiores[Maiores.Count - 1].Tamanho;
        }
    }

    // Tamanho total de uma pasta (para a limpeza rapida)
    public static long TamanhoPasta(string caminho)
    {
        if (!Directory.Exists(caminho)) return 0;
        PastaNo no = new PastaNo { Caminho = caminho.TrimEnd('\\') };
        Ler(no, false);
        return no.Tamanho;
    }

    // Apaga o CONTEUDO de uma pasta; pula o que estiver em uso. Retorna bytes liberados.
    public static long LimparConteudo(string caminho)
    {
        long liberado = 0;
        if (!Directory.Exists(caminho)) return 0;
        DirectoryInfo di = new DirectoryInfo(caminho);
        foreach (FileInfo f in SafeFiles(di))
        {
            try { long t = f.Length; f.Attributes = FileAttributes.Normal; f.Delete(); liberado += t; } catch { }
        }
        foreach (DirectoryInfo sub in SafeDirs(di))
        {
            if ((sub.Attributes & FileAttributes.ReparsePoint) != 0) { try { sub.Delete(); } catch { } continue; }
            liberado += LimparConteudo(sub.FullName);
            try { sub.Delete(false); } catch { }
        }
        return liberado;
    }
    static FileInfo[] SafeFiles(DirectoryInfo d) { try { return d.GetFiles(); } catch { return new FileInfo[0]; } }
    static DirectoryInfo[] SafeDirs(DirectoryInfo d) { try { return d.GetDirectories(); } catch { return new DirectoryInfo[0]; } }
}

// ---------------------------------------------------------------- Lixeira
public static class Lixeira
{
    [StructLayout(LayoutKind.Sequential)]
    struct SHQUERYRBINFO { public int cbSize; public long i64Size; public long i64NumItems; }
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SHQueryRecycleBinW(string root, ref SHQUERYRBINFO info);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SHEmptyRecycleBinW(IntPtr hwnd, string root, uint flags);

    public static long Tamanho()
    {
        SHQUERYRBINFO i = new SHQUERYRBINFO(); i.cbSize = Marshal.SizeOf(typeof(SHQUERYRBINFO));
        SHQueryRecycleBinW(null, ref i); return i.i64Size;
    }
    public static void Esvaziar() { SHEmptyRecycleBinW(IntPtr.Zero, null, 0x1 | 0x2 | 0x4); }
}

// ---------------------------------------------------------------- CPU / RAM ao vivo
public static class Sistema
{
    [DllImport("kernel32.dll")] static extern bool GetSystemTimes(out long idle, out long kernel, out long user);
    [StructLayout(LayoutKind.Sequential)]
    class MEMSTATUS { public uint len = 64; public uint load; public ulong total, avail, tpf, apf, tv, av, ave; }
    [DllImport("kernel32.dll")] static extern bool GlobalMemoryStatusEx([In, Out] MEMSTATUS m);

    static long li, lk, lu;
    public static double Cpu()
    {
        long i, k, u; GetSystemTimes(out i, out k, out u);
        long di = i - li, dk = k - lk, du = u - lu; li = i; lk = k; lu = u;
        long tot = dk + du; if (tot <= 0) return 0;
        return Math.Max(0, Math.Min(100, (tot - di) * 100.0 / tot));
    }
    public static double[] Ram()
    {
        MEMSTATUS m = new MEMSTATUS(); GlobalMemoryStatusEx(m);
        return new double[] { m.load, m.total / 1073741824.0, (m.total - m.avail) / 1073741824.0 };
    }
}
