// Lab 7, phase C: an HTTPS site on Java 8 (Temurin), the JDK's own TLS stack and default named groups.
import com.sun.net.httpserver.*;
import javax.net.ssl.*;
import java.io.*;
import java.net.InetSocketAddress;
import java.security.KeyStore;

public class J8 {
    public static void main(String[] a) throws Exception {
        KeyStore ks = KeyStore.getInstance("PKCS12");
        ks.load(new FileInputStream("/old/up.p12"), "lab7".toCharArray());
        KeyManagerFactory kmf = KeyManagerFactory.getInstance("SunX509");
        kmf.init(ks, "lab7".toCharArray());
        SSLContext ctx = SSLContext.getInstance("TLS");
        ctx.init(kmf.getKeyManagers(), null, null);
        HttpsServer s = HttpsServer.create(new InetSocketAddress(443), 64);
        s.setHttpsConfigurator(new HttpsConfigurator(ctx));
        s.createContext("/", ex -> {
            SSLSession ss = ((HttpsExchange) ex).getSSLSession();
            byte[] b = ("upstream-java8 " + System.getProperty("java.version") + " " + ss.getProtocol() + " " + ss.getCipherSuite() + "\n").getBytes();
            System.err.println(ex.getRemoteAddress() + " " + ss.getProtocol());
            ex.getResponseHeaders().add("Content-Type", "text/plain");
            ex.sendResponseHeaders(200, b.length);
            ex.getResponseBody().write(b);
            ex.close();
        });
        s.setExecutor(java.util.concurrent.Executors.newCachedThreadPool());
        s.start();
        System.err.println("listening, java " + System.getProperty("java.version") + ", groups=" + System.getProperty("jdk.tls.namedGroups"));
    }
}
