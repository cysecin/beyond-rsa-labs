// Lab 8 Java client: N calls over one HTTP/2 connection (java.net.http.HttpClient), each with
// "Authorization: Bearer <token>" or no token, one after another (seq) or all at once (par). Prints one JSON line.
// Usage: java Client.java <base url ending in /> <token file|none> <n> <seq|par> <label>
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.security.cert.Certificate;
import java.security.cert.CertificateFactory;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.concurrent.CompletableFuture;
import javax.net.ssl.SSLContext;
import javax.net.ssl.TrustManagerFactory;

public class Client {
  public static void main(String[] a) throws Exception {
    String base = a[0], tokf = a[1], mode = a[3], label = a[4];
    int n = Integer.parseInt(a[2]);
    String tok = tokf.equals("none") ? "" : Files.readString(Path.of(tokf)).strip();
    Certificate ca;
    try (var in = Files.newInputStream(Path.of("/certs/ca.crt"))) { ca = CertificateFactory.getInstance("X.509").generateCertificate(in); }
    KeyStore ks = KeyStore.getInstance(KeyStore.getDefaultType());
    ks.load(null, null);
    ks.setCertificateEntry("lab8", ca);
    TrustManagerFactory tmf = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
    tmf.init(ks);
    SSLContext ssl = SSLContext.getInstance("TLS");
    ssl.init(null, tmf.getTrustManagers(), null);
    HttpClient c = HttpClient.newBuilder().version(HttpClient.Version.HTTP_2).sslContext(ssl).build();
    Map<String, Integer> codes = new TreeMap<>();
    String[] firstErr = {""};
    java.util.function.IntFunction<CompletableFuture<Void>> one = i -> {
      HttpRequest.Builder b = HttpRequest.newBuilder(URI.create(base + i)).GET();
      if (!tok.isEmpty()) b.header("Authorization", "Bearer " + tok);
      return c.sendAsync(b.build(), HttpResponse.BodyHandlers.ofString()).handle((r, e) -> {
        synchronized (codes) {
          String k = e != null ? "error" : String.valueOf(r.statusCode());
          if (e != null && firstErr[0].isEmpty()) firstErr[0] = String.valueOf(e);
          codes.merge(k, 1, Integer::sum);
        }
        return null;
      });
    };
    long t0 = System.nanoTime();
    one.apply(0).join(); // the first call opens the connection, as in the other clients
    if (mode.equals("par")) {
      List<CompletableFuture<Void>> all = new ArrayList<>();
      for (int i = 1; i < n; i++) all.add(one.apply(i));
      CompletableFuture.allOf(all.toArray(new CompletableFuture[0])).join();
    } else {
      for (int i = 1; i < n; i++) one.apply(i).join();
    }
    double ms = (System.nanoTime() - t0) / 1e6;
    StringBuilder cs = new StringBuilder("{");
    for (var e : codes.entrySet()) cs.append(cs.length() > 1 ? "," : "").append('"').append(e.getKey()).append("\":").append(e.getValue());
    cs.append('}');
    System.out.printf("{\"client\":\"java\",\"version\":\"%s\",\"token\":\"%s\",\"n\":%d,\"mode\":\"%s\",\"codes\":%s,\"first_err\":\"%s\",\"ms\":%.1f}%n",
      Runtime.version(), label, n, mode, cs, firstErr[0].replace("\"", "'"), ms);
  }
}
