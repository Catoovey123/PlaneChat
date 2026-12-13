// EncryptedStore.cs — PlaneChat at-rest encryption.
// Random 256-bit data key -> AES-256-GCM over JSON state (fresh 96-bit
// nonce/save; file = magic|nonce|tag|ciphertext). Data key wrapped with
// Windows DPAPI (CryptProtectData, current-user scope) via crypt32 P/Invoke
// (no NuGet needed), stored as key.dpapi beside state.enc under
// %LocalAppData%\PlaneChat. Copying the folder to another user/PC will not
// decrypt. At-rest only: BLE traffic is plaintext, identity self-asserted.
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace PlaneChat.Storage
{
    public sealed class EncryptedStore
    {
        private static readonly byte[] Magic = Encoding.ASCII.GetBytes("PCW2");
        private const int KeyBytes = 32, NonceBytes = 12, TagBytes = 16;
        private readonly string _dir;
        private string DataPath => Path.Combine(_dir, "state.enc");
        private string KeyPath => Path.Combine(_dir, "key.dpapi");
        public string DirectoryPath => _dir;

        public EncryptedStore(string dir = null)
        {
            _dir = dir ?? Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "PlaneChat");
            Directory.CreateDirectory(_dir);
        }

        public AppState Load()
        {
            if (!File.Exists(DataPath)) return null;
            byte[] blob = File.ReadAllBytes(DataPath);
            if (blob.Length < Magic.Length + NonceBytes + TagBytes)
                throw new InvalidDataException("state file too short");
            for (int i = 0; i < Magic.Length; i++)
                if (blob[i] != Magic[i]) throw new InvalidDataException("bad state magic");
            byte[] nonce = Slice(blob, Magic.Length, NonceBytes);
            byte[] tag = Slice(blob, Magic.Length + NonceBytes, TagBytes);
            byte[] ct = Slice(blob, Magic.Length + NonceBytes + TagBytes,
                              blob.Length - Magic.Length - NonceBytes - TagBytes);
            byte[] key = LoadOrCreateKey();
            try
            {
                var plain = new byte[ct.Length];
                using (var aes = new AesGcm(key, TagBytes))
                    aes.Decrypt(nonce, ct, tag, plain);
                return JsonSerializer.Deserialize<AppState>(Encoding.UTF8.GetString(plain));
            }
            finally { CryptographicOperations.ZeroMemory(key); }
        }

        public void Save(AppState state)
        {
            byte[] plain = Encoding.UTF8.GetBytes(JsonSerializer.Serialize(state));
            byte[] key = LoadOrCreateKey();
            try
            {
                byte[] nonce = RandomNumberGenerator.GetBytes(NonceBytes);
                var ct = new byte[plain.Length];
                var tag = new byte[TagBytes];
                using (var aes = new AesGcm(key, TagBytes))
                    aes.Encrypt(nonce, plain, ct, tag);
                using (var ms = new MemoryStream())
                {
                    ms.Write(Magic, 0, Magic.Length);
                    ms.Write(nonce, 0, nonce.Length);
                    ms.Write(tag, 0, tag.Length);
                    ms.Write(ct, 0, ct.Length);
                    string tmp = DataPath + ".tmp";
                    File.WriteAllBytes(tmp, ms.ToArray());
                    File.Copy(tmp, DataPath, overwrite: true);
                    File.Delete(tmp);
                }
            }
            finally { CryptographicOperations.ZeroMemory(key); }
        }

        private byte[] LoadOrCreateKey()
        {
            if (File.Exists(KeyPath)) return Dpapi.Unprotect(File.ReadAllBytes(KeyPath));
            byte[] key = RandomNumberGenerator.GetBytes(KeyBytes);
            File.WriteAllBytes(KeyPath, Dpapi.Protect(key));
            return key;
        }
        private static byte[] Slice(byte[] src, int off, int len)
        { var d = new byte[len]; Buffer.BlockCopy(src, off, d, 0, len); return d; }
    }

    internal static class Dpapi
    {
        [StructLayout(LayoutKind.Sequential)]
        private struct DataBlob { public int cbData; public IntPtr pbData; }

        [DllImport("crypt32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern bool CryptProtectData(ref DataBlob pDataIn, string szDataDescr,
            IntPtr pOptionalEntropy, IntPtr pvReserved, IntPtr pPromptStruct, int dwFlags,
            ref DataBlob pDataOut);
        [DllImport("crypt32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
        private static extern bool CryptUnprotectData(ref DataBlob pDataIn, IntPtr ppszDataDescr,
            IntPtr pOptionalEntropy, IntPtr pvReserved, IntPtr pPromptStruct, int dwFlags,
            ref DataBlob pDataOut);
        [DllImport("kernel32.dll")] private static extern IntPtr LocalFree(IntPtr hMem);
        private const int CryptProtectUiForbidden = 0x1;

        public static byte[] Protect(byte[] p) => Call(p, true);
        public static byte[] Unprotect(byte[] c) => Call(c, false);
        private static byte[] Call(byte[] input, bool protect)
        {
            IntPtr inPtr = Marshal.AllocHGlobal(input.Length);
            try
            {
                Marshal.Copy(input, 0, inPtr, input.Length);
                var inBlob = new DataBlob { cbData = input.Length, pbData = inPtr };
                var outBlob = new DataBlob();
                bool ok = protect
                    ? CryptProtectData(ref inBlob, "PlaneChat state key", IntPtr.Zero,
                        IntPtr.Zero, IntPtr.Zero, CryptProtectUiForbidden, ref outBlob)
                    : CryptUnprotectData(ref inBlob, IntPtr.Zero, IntPtr.Zero,
                        IntPtr.Zero, IntPtr.Zero, CryptProtectUiForbidden, ref outBlob);
                if (!ok) throw new CryptographicException(
                    "DPAPI " + (protect ? "protect" : "unprotect") + " failed, Win32 error " +
                    Marshal.GetLastWin32Error());
                try
                {
                    var result = new byte[outBlob.cbData];
                    Marshal.Copy(outBlob.pbData, result, 0, outBlob.cbData);
                    return result;
                }
                finally { LocalFree(outBlob.pbData); }
            }
            finally { Marshal.FreeHGlobal(inPtr); }
        }
    }
}
