using System;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text.RegularExpressions;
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
        // se a propria pasta e um atalho (juncao), nada e apagado atraves dele
        if ((di.Attributes & FileAttributes.ReparsePoint) != 0) return 0;
        foreach (FileInfo f in SafeFiles(di))
        {
            if (Protecao.EhDiscoVirtual(f.Name) || Protecao.NomeEnganoso(f.Name)) continue; // nunca apagados
            try { long t = f.Length; f.Attributes = FileAttributes.Normal; f.Delete(); liberado += t; } catch { }
        }
        foreach (DirectoryInfo sub in SafeDirs(di))
        {
            if (Protecao.NomeEnganoso(sub.Name)) continue; // o caminho apontaria para outra pasta
            if ((sub.Attributes & FileAttributes.ReparsePoint) != 0) { try { sub.Delete(); } catch { } continue; }
            liberado += LimparConteudo(sub.FullName);
            try { sub.Attributes = sub.Attributes & ~FileAttributes.ReadOnly; sub.Delete(false); } catch { }
        }
        return liberado;
    }
    static FileInfo[] SafeFiles(DirectoryInfo d) { try { return d.GetFiles(); } catch { return new FileInfo[0]; } }
    static DirectoryInfo[] SafeDirs(DirectoryInfo d) { try { return d.GetDirectories(); } catch { return new DirectoryInfo[0]; } }
}

// ---------------------------------------------------------------- O que nunca pode ir junto numa exclusao
public static class Protecao
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode, Pack = 4)]
    struct FIND_DATA
    {
        public uint attr; public long c, a, w; public uint sizeHigh, sizeLow, r0, r1;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string name;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)] public string alt;
    }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr FindFirstFileExW(string path, int infoLevel, out FIND_DATA data, int searchOp, IntPtr filter, int flags);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool FindNextFileW(IntPtr h, out FIND_DATA data);
    [DllImport("kernel32.dll")] static extern bool FindClose(IntPtr h);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern Microsoft.Win32.SafeHandles.SafeFileHandle CreateFileW(string path, uint access, uint share, IntPtr sec, uint disp, uint flags, IntPtr template);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern uint GetFinalPathNameByHandleW(Microsoft.Win32.SafeHandles.SafeFileHandle h, System.Text.StringBuilder path, uint len, uint flags);

    static readonly string[] Discos = { ".vhdx", ".vhd", ".avhdx", ".avhd", ".vmdk", ".vdi", ".qcow2", ".qcow", ".qed", ".hdd" };
    static readonly Regex JogoDeLauncher = new Regex(@"\\(steamapps\\common|Riot Games|Epic Games|EA Games|XboxGames)\\[^\\]+$|\\Riot Vanguard$", RegexOptions.IgnoreCase);

    public static bool EhDiscoVirtual(string nome)
    {
        foreach (string e in Discos) if (nome.EndsWith(e, StringComparison.OrdinalIgnoreCase)) return true;
        return false;
    }

    [DllImport("shell32.dll")] static extern int SHGetKnownFolderPath([MarshalAs(UnmanagedType.LPStruct)] Guid id, uint flags, IntPtr token, out IntPtr caminho);

    // Pasta onde ficam os perfis de todos os usuarios (normalmente C:\Users)
    public static string PastaDePerfis()
    {
        IntPtr p;
        int hr = SHGetKnownFolderPath(new Guid("0762D272-C50A-4BB0-A382-697DCD729B80"), 0x4000, IntPtr.Zero, out p);
        string r = hr == 0 ? Marshal.PtrToStringUni(p) : null;
        Marshal.FreeCoTaskMem(p);
        return r;
    }

    // Onde o Windows diz que ficam as pastas pessoais (mesmo redirecionadas para o OneDrive ou outro disco)
    public static string[] PastasPessoaisDoWindows()
    {
        string[] ids = {
            "33E28130-4E1E-4676-835A-98395C3BC3BB", // Imagens
            "18989B1D-99B5-455B-841C-AB7C74E4DDFC", // Videos
            "4BD8D571-6D19-48D3-BE97-422220080E43", // Musicas
            "FDD39AD0-238F-46AF-ADB4-6C85480369C7", // Documentos
            "B4BFCC3A-DB2C-424C-B029-7FE99A87C641", // Area de Trabalho
            "374DE290-123F-4565-9164-39C4925E467B", // Downloads
            "A52BBA46-E9E1-435F-B3D9-28DAA648C0F6"  // OneDrive
        };
        var r = new List<string>();
        foreach (string id in ids)
        {
            IntPtr p;
            int hr = SHGetKnownFolderPath(new Guid(id), 0x4000, IntPtr.Zero, out p); // 0x4000 = nao cria nem verifica
            if (hr == 0) r.Add(Marshal.PtrToStringUni(p));
            Marshal.FreeCoTaskMem(p);
        }
        return r.ToArray();
    }

    // O Windows corta ponto e espaco do fim do nome: "foo." viraria a vizinha "foo"
    public static bool NomeEnganoso(string nome) { return nome.EndsWith(".") || nome.EndsWith(" "); }

    // O item com este nome exato ainda existe? Na duvida (sem acesso), responde que sim.
    public static bool Existe(string caminho)
    {
        FIND_DATA d;
        IntPtr h = FindFirstFileExW(@"\\?\" + caminho.TrimEnd('\\'), 1, out d, 0, IntPtr.Zero, 0);
        if (h == new IntPtr(-1)) { int e = Marshal.GetLastWin32Error(); return e != 2 && e != 3; }
        FindClose(h); return true;
    }

    // Caminho verdadeiro: resolve juncoes, links, nomes curtos (8.3) e maiusculas. null = nao deu para resolver.
    public static string CaminhoReal(string caminho)
    {
        // 7 = compartilha tudo, 3 = OPEN_EXISTING, 0x02000000 = permite abrir pasta
        using (var h = CreateFileW(caminho, 0, 7, IntPtr.Zero, 3, 0x02000000, IntPtr.Zero))
        {
            if (h.IsInvalid) return null;
            var sb = new System.Text.StringBuilder(32768);
            uint n = GetFinalPathNameByHandleW(h, sb, (uint)sb.Capacity, 0);
            if (n == 0 || n >= sb.Capacity) return null;
            string r = sb.ToString();
            if (r.StartsWith(@"\\?\UNC\")) return @"\\" + r.Substring(8);
            if (r.StartsWith(@"\\?\")) return r.Substring(4);
            return r;
        }
    }

    // Procura em TODOS os niveis. Devolve { tipo, caminho } do primeiro item que impede a exclusao, ou null.
    // Atalhos de pasta nao sao seguidos: a exclusao remove so o atalho, nunca o destino.
    public static string[] Procurar(string raiz, bool temporario)
    {
        var fila = new Stack<string>();
        fila.Push(raiz.TrimEnd('\\'));
        while (fila.Count > 0)
        {
            string pasta = fila.Pop();
            bool dependencia = temporario || (pasta + "\\").IndexOf("\\node_modules\\", StringComparison.OrdinalIgnoreCase) >= 0;
            FIND_DATA d;
            IntPtr h = FindFirstFileExW(@"\\?\" + pasta + @"\*", 1, out d, 0, IntPtr.Zero, 2);
            if (h == new IntPtr(-1)) return new string[] { "acesso", pasta };
            try
            {
                do
                {
                    if (d.name == "." || d.name == "..") continue;
                    string c = pasta + "\\" + d.name;
                    bool ehPasta = (d.attr & 0x10) != 0;
                    if (NomeEnganoso(d.name)) return new string[] { "nome", c };
                    if (!dependencia && d.name.Equals(".git", StringComparison.OrdinalIgnoreCase)) return new string[] { "git", c };
                    if (ehPasta)
                    {
                        if (JogoDeLauncher.IsMatch(c)) return new string[] { "jogo", c };
                        if ((d.attr & 0x400) == 0) fila.Push(c);
                    }
                    else
                    {
                        if (EhDiscoVirtual(d.name)) return new string[] { "disco", c };
                        if (!dependencia && (d.name.Equals("Login Data", StringComparison.OrdinalIgnoreCase) || d.name.Equals("key4.db", StringComparison.OrdinalIgnoreCase)))
                            return new string[] { "senha", c };
                    }
                } while (FindNextFileW(h, out d));
                if (Marshal.GetLastWin32Error() != 18) return new string[] { "acesso", pasta }; // 18 = acabou a lista
            }
            finally { FindClose(h); }
        }
        return null;
    }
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
    public static long Itens()
    {
        SHQUERYRBINFO i = new SHQUERYRBINFO(); i.cbSize = Marshal.SizeOf(typeof(SHQUERYRBINFO));
        SHQueryRecycleBinW(null, ref i); return i.i64NumItems;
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
