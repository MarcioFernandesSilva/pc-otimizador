using System;
using System.Runtime.InteropServices;

// Acesso minimo ao "Painel de Controle NVIDIA" (perfil global do driver) via nvapi64.dll.
// Mesmo mecanismo que o Painel NVIDIA e o NVIDIA Profile Inspector usam.
public static class NvDrs
{
    [DllImport("nvapi64.dll", EntryPoint = "nvapi_QueryInterface", CallingConvention = CallingConvention.Cdecl)]
    static extern IntPtr QueryInterface(uint id);

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int D0();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DSessOut(out IntPtr s);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DSess(IntPtr s);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DProfOut(IntPtr s, out IntPtr p);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DGet(IntPtr s, IntPtr p, uint id, [In, Out] byte[] setting);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DSet(IntPtr s, IntPtr p, [In] byte[] setting);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int DDel(IntPtr s, IntPtr p, uint id);

    static T F<T>(uint id) where T : class
    {
        IntPtr p = QueryInterface(id);
        if (p == IntPtr.Zero) throw new Exception(string.Format("NVAPI: funcao 0x{0:X8} indisponivel", id));
        return Marshal.GetDelegateForFunctionPointer(p, typeof(T)) as T;
    }

    // NVDRS_SETTING v1 = 0x3020 bytes
    const int SIZE = 0x3020;
    const int OFF_ID = 4100, OFF_TYPE = 4104, OFF_LOC = 4108, OFF_ISPRE = 4112, OFF_CUR = 8220;
    const int NOT_FOUND = -160;

    static bool inited;
    static void Init()
    {
        if (inited) return;
        int r = F<D0>(0x0150E828)();
        if (r != 0) throw new Exception("NVAPI Initialize falhou: " + r);
        inited = true;
    }

    public static bool Disponivel()
    {
        try { Init(); return true; } catch { return false; }
    }

    static void WithBase(Action<IntPtr, IntPtr> body, bool save)
    {
        Init();
        IntPtr s;
        Check(F<DSessOut>(0x0694D52E)(out s), "CreateSession");
        try
        {
            Check(F<DSess>(0x375DBD6B)(s), "LoadSettings");
            IntPtr p;
            Check(F<DProfOut>(0xDA8466A0)(s, out p), "GetBaseProfile");
            body(s, p);
            if (save) Check(F<DSess>(0xFCBC7E14)(s), "SaveSettings");
        }
        finally { F<DSess>(0xDAD9CFF8)(s); }
    }

    static void Check(int r, string what) { if (r != 0) throw new Exception("NVAPI " + what + " falhou: " + r); }

    // Retorna o valor atual (DWORD) e se e o padrao do driver (nao definido pelo usuario).
    public static uint Get(uint settingId, out bool padrao)
    {
        uint val = 0; bool pre = true;
        WithBase((s, p) =>
        {
            byte[] b = new byte[SIZE];
            BitConverter.GetBytes((uint)(SIZE | (1 << 16))).CopyTo(b, 0);
            int r = F<DGet>(0x73BF8338)(s, p, settingId, b);
            if (r == NOT_FOUND) { val = 0xFFFFFFFF; pre = true; return; }
            Check(r, "GetSetting");
            val = BitConverter.ToUInt32(b, OFF_CUR);
            pre = BitConverter.ToUInt32(b, OFF_ISPRE) != 0;
        }, false);
        padrao = pre;
        return val;
    }

    public static void Set(uint settingId, uint value)
    {
        WithBase((s, p) =>
        {
            byte[] b = new byte[SIZE];
            BitConverter.GetBytes((uint)(SIZE | (1 << 16))).CopyTo(b, 0);
            BitConverter.GetBytes(settingId).CopyTo(b, OFF_ID);
            BitConverter.GetBytes(0u).CopyTo(b, OFF_TYPE);          // NVDRS_DWORD_TYPE
            BitConverter.GetBytes(value).CopyTo(b, OFF_CUR);
            Check(F<DSet>(0x577DD202)(s, p, b), "SetSetting");
        }, true);
    }

    // Volta o ajuste para o padrao do driver
    public static void Reset(uint settingId)
    {
        WithBase((s, p) =>
        {
            int r = F<DDel>(0xE4A26362)(s, p, settingId);
            if (r != 0 && r != NOT_FOUND) Check(r, "DeleteProfileSetting");
        }, true);
    }
}
