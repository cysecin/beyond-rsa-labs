// CysecIn PQC research, Lab 4x: signatures per second on one core, Java's own provider or Bouncy Castle.
// Usage: java -cp .:bcprov.jar Bench JDK|BC [seconds]   Prints CSV lines: library,version,algorithm,operation,ops_per_sec
// Fairness: ML-DSA signing loops until a candidate passes, so one fixed message can be lucky or unlucky every
// time; each signing call signs a new message (a counter in the first 8 bytes), for every algorithm alike.
import java.security.*;
import java.security.spec.ECGenParameterSpec;

public class Bench {
    static volatile Object sink;
    static Provider prov;
    interface Op { void run() throws Exception; }

    static double rate(Op op, double secs) throws Exception {
        long warm = System.nanoTime() + 1_000_000_000L;            // 1 s warm-up so the JIT has compiled the code
        while (System.nanoTime() < warm) op.run();
        long t0 = System.nanoTime(), stop = t0 + (long) (secs * 1e9), n = 0, t;
        do { op.run(); n++; t = System.nanoTime(); } while (t < stop);
        return n / ((t - t0) / 1e9);
    }
    static KeyPairGenerator kpg(String a) throws Exception { return prov == null ? KeyPairGenerator.getInstance(a) : KeyPairGenerator.getInstance(a, prov); }
    static Signature sig(String a) throws Exception { return prov == null ? Signature.getInstance(a) : Signature.getInstance(a, prov); }

    static void one(String lib, String ver, String name, String kpAlg, Object param, String sigAlg, double secs) throws Exception {
        KeyPairGenerator g = kpg(kpAlg);
        if (param instanceof Integer) g.initialize((Integer) param);
        else if (param instanceof ECGenParameterSpec) g.initialize((ECGenParameterSpec) param);
        KeyPair kp = g.generateKeyPair();
        byte[] msg = new byte[32];
        Signature s = sig(sigAlg); s.initSign(kp.getPrivate());
        Signature v = sig(sigAlg); v.initVerify(kp.getPublic());
        s.update(msg); byte[] good = s.sign();
        double kg = rate(() -> sink = g.generateKeyPair(), secs);
        byte[] vm = new byte[32]; long[] ctr = {0};
        double sg = rate(() -> {
            long c = ++ctr[0];
            for (int i = 0; i < 8; i++) vm[i] = (byte) (c >>> (8 * i));
            s.update(vm); sink = s.sign();
        }, secs);
        double vf = rate(() -> { v.update(msg); if (!v.verify(good)) throw new IllegalStateException("verify failed"); }, secs);
        System.out.printf("%s,%s,%s,keygen,%.1f%n", lib, ver, name, kg);
        System.out.printf("%s,%s,%s,sign,%.1f%n", lib, ver, name, sg);
        System.out.printf("%s,%s,%s,verify,%.1f%n", lib, ver, name, vf);
    }

    public static void main(String[] a) throws Exception {
        String which = a.length > 0 ? a[0] : "JDK";
        double secs = a.length > 1 ? Double.parseDouble(a[1]) : 3;
        String lib, ver;
        boolean bc = which.equals("BC");
        if (bc) {
            prov = (Provider) Class.forName("org.bouncycastle.jce.provider.BouncyCastleProvider").getDeclaredConstructor().newInstance();
            lib = "Bouncy Castle"; ver = prov.getVersionStr() + " (Java " + Runtime.version() + ")";
        } else { lib = "Java"; ver = Runtime.version().toString(); }
        for (String m : new String[] {"ML-DSA-44", "ML-DSA-65", "ML-DSA-87"})
            one(lib, ver, m, m, null, bc ? m : "ML-DSA", secs);
        one(lib, ver, "ECDSA-P256", "EC", new ECGenParameterSpec("secp256r1"), "SHA256withECDSA", secs);
        one(lib, ver, "Ed25519", "Ed25519", null, "Ed25519", secs);
        one(lib, ver, "RSA-2048", "RSA", 2048, "SHA256withRSA", secs);
    }
}
