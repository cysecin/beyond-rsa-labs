// CysecIn PQC research, Lab 4x: signatures per second on one core with .NET 10's own classes.
// On Linux, .NET calls the system OpenSSL underneath (ML-DSA needs OpenSSL 3.5 or newer), so this measures
// what a .NET app gets from the OpenSSL its Linux image ships. .NET has no built-in Ed25519.
// Usage: dotnet Bench.dll [seconds]   Prints CSV lines: library,version,algorithm,operation,ops_per_sec
// Fairness: every signing call signs a new message (a counter), as in the Java and Go harnesses.
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Security.Cryptography;

double secs = args.Length > 0 ? double.Parse(args[0], System.Globalization.CultureInfo.InvariantCulture) : 3;
string ossl = "no OpenSSL";
try { long v = SafeEvpPKeyHandle.OpenSslVersion; ossl = $"OpenSSL {(v >> 28) & 0xF}.{(v >> 20) & 0xFF}.{(v >> 4) & 0xFF}"; } catch { }
string ver = $"{RuntimeInformation.FrameworkDescription.Replace(".NET ", "")} on {RuntimeInformation.OSDescription.Replace(",", " ")} with {ossl}";
object? sink = null;
byte[] msg = new byte[32], vm = new byte[32];
ulong ctr = 0;
byte[] Vary() { ctr++; BitConverter.TryWriteBytes(vm.AsSpan(0, 8), ctr); return vm; }

double Rate(Action op)
{
    var warm = Stopwatch.StartNew();
    while (warm.Elapsed.TotalSeconds < 1) op();
    long n = 0; var sw = Stopwatch.StartNew();
    do { op(); n++; } while (sw.Elapsed.TotalSeconds < secs);
    return n / sw.Elapsed.TotalSeconds;
}
void Row(string alg, string opName, double r) =>
    Console.WriteLine($".NET,{ver},{alg},{opName},{r.ToString("F1", System.Globalization.CultureInfo.InvariantCulture)}");

if (!MLDsa.IsSupported) { Console.Error.WriteLine("ML-DSA not supported here (needs OpenSSL 3.5+)"); }
else
{
    foreach (var (name, a) in new[] { ("ML-DSA-44", MLDsaAlgorithm.MLDsa44), ("ML-DSA-65", MLDsaAlgorithm.MLDsa65), ("ML-DSA-87", MLDsaAlgorithm.MLDsa87) })
    {
        using var key = MLDsa.GenerateKey(a);
        byte[] good = key.SignData(msg);
        if (!key.VerifyData(msg, good)) throw new Exception("verify failed " + name);
        Row(name, "keygen", Rate(() => { using var k = MLDsa.GenerateKey(a); sink = k; }));
        Row(name, "sign", Rate(() => sink = key.SignData(Vary())));
        Row(name, "verify", Rate(() => { if (!key.VerifyData(msg, good)) throw new Exception("verify failed"); }));
    }
}
{
    using var ec = ECDsa.Create(ECCurve.NamedCurves.nistP256);
    byte[] good = ec.SignData(msg, HashAlgorithmName.SHA256);
    Row("ECDSA-P256", "keygen", Rate(() => { using var k = ECDsa.Create(ECCurve.NamedCurves.nistP256); k.ExportParameters(false); }));
    Row("ECDSA-P256", "sign", Rate(() => sink = ec.SignData(Vary(), HashAlgorithmName.SHA256)));
    Row("ECDSA-P256", "verify", Rate(() => { if (!ec.VerifyData(msg, good, HashAlgorithmName.SHA256)) throw new Exception("verify failed"); }));
}
{
    using var rsa = RSA.Create(2048);
    byte[] good = rsa.SignData(msg, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
    Row("RSA-2048", "keygen", Rate(() => { using var k = RSA.Create(2048); k.ExportParameters(false); }));
    Row("RSA-2048", "sign", Rate(() => sink = rsa.SignData(Vary(), HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1)));
    Row("RSA-2048", "verify", Rate(() => { if (!rsa.VerifyData(msg, good, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1)) throw new Exception("verify failed"); }));
}
