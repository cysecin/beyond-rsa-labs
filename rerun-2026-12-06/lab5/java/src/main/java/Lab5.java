// Lab #5 (Java 21): can each JWT library verify the ML-DSA-65 token? The ES256 token is the control; a copy of the
// ML-DSA-65 token with one signature byte changed must be rejected. Bouncy Castle is registered so the ML-DSA public
// key itself can load on Java 21 (which has no ML-DSA of its own); each library then does the verifying.
import java.nio.file.*; import java.security.*; import java.security.spec.*; import java.util.*; import java.io.*;
import org.bouncycastle.jce.provider.BouncyCastleProvider;

public class Lab5 {
  static String read(String p) throws Exception { return Files.readString(Path.of(p)).trim(); }
  static PublicKey pub(String alg) throws Exception {
    String pem = read("../keys/" + alg + ".pub.pem").replaceAll("-----[A-Z ]+-----", "").replaceAll("\\s", "");
    byte[] der = Base64.getDecoder().decode(pem);
    return alg.equals("ES256") ? KeyFactory.getInstance("EC").generatePublic(new X509EncodedKeySpec(der))
                               : KeyFactory.getInstance("ML-DSA", "BC").generatePublic(new X509EncodedKeySpec(der));
  }
  static String tamper(String t) { String[] s = t.split("\\."); int i = s[2].length() / 2;
    s[2] = s[2].substring(0, i) + (s[2].charAt(i) != 'A' ? "A" : "B") + s[2].substring(i + 1); return String.join(".", s); }
  interface V { void run(String tok, PublicKey k, String alg) throws Exception; }
  static List<String[]> rows = new ArrayList<>();
  static String ver(Class<?> c, String fallback) { String v = c.getPackage().getImplementationVersion(); return v != null ? v : fallback; }
  static void t(String lib, String version, String label, String alg, boolean bad, V v) {
    String r; try { String tok = read("../keys/" + alg + ".jwt"); if (bad) tok = tamper(tok); v.run(tok, pub(alg), alg); r = "verified"; }
    catch (Throwable e) { String m = e.getClass().getSimpleName() + ": " + e.getMessage(); r = "failed: " + m.split("\n")[0].substring(0, Math.min(110, m.split("\n")[0].length())); }
    rows.add(new String[]{"Java " + System.getProperty("java.version"), lib, version, label, r});
  }
  public static void main(String[] a) throws Exception {
    Security.addProvider(new BouncyCastleProvider());
    Object[][] cases = {{"ES256", "ES256", false}, {"ML-DSA-65", "ML-DSA-65", false}, {"ML-DSA-65", "ML-DSA-65 tampered", true}};
    for (Object[] c : cases) {
      String alg = (String) c[0], label = (String) c[1]; boolean bad = (Boolean) c[2];
      t("nimbus-jose-jwt", "10.11", label, alg, bad, (tok, k, al) -> {
        var jwt = com.nimbusds.jwt.SignedJWT.parse(tok);
        var v = new com.nimbusds.jose.crypto.factories.DefaultJWSVerifierFactory().createJWSVerifier(jwt.getHeader(), k);
        if (!jwt.verify(v)) throw new Exception("signature did not verify"); });
      t("jose4j", "0.9.7", label, alg, bad, (tok, k, al) -> {
        var jws = new org.jose4j.jws.JsonWebSignature();
        jws.setAlgorithmConstraints(new org.jose4j.jwa.AlgorithmConstraints(org.jose4j.jwa.AlgorithmConstraints.ConstraintType.PERMIT, al));
        jws.setCompactSerialization(tok); jws.setKey(k);
        if (!jws.verifySignature()) throw new Exception("signature did not verify"); });
      t("jjwt", "0.13.0", label, alg, bad, (tok, k, al) -> io.jsonwebtoken.Jwts.parser().verifyWith(k).build().parseSignedClaims(tok));
      t("java-jwt (Auth0)", "4.6.2", label, alg, bad, (tok, k, al) -> {
        com.auth0.jwt.algorithms.Algorithm algo;
        if (al.equals("ES256")) algo = com.auth0.jwt.algorithms.Algorithm.ECDSA256((java.security.interfaces.ECPublicKey) k, null);
        else {   // the library builds verifiers only from its own Algorithm factory methods; list them and look for ML-DSA
          var names = new TreeSet<String>(); for (var m : com.auth0.jwt.algorithms.Algorithm.class.getMethods()) if (java.lang.reflect.Modifier.isStatic(m.getModifiers())) names.add(m.getName());
          if (names.stream().noneMatch(n -> n.toUpperCase().contains("DSA") && !n.startsWith("ECDSA"))) throw new Exception("no ML-DSA algorithm in the library's API (offers " + String.join(", ", names) + ")");
          throw new Exception("unexpected"); }
        com.auth0.jwt.JWT.require(algo).build().verify(tok); });
    }
    try (var w = new PrintWriter("../out/java.csv")) { for (var r : rows) w.println("\"" + String.join("\",\"", r) + "\""); }
    for (var r : rows) System.out.println(String.join(" | ", r));
  }
}
