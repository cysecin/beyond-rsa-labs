// Lab 9j: what a Java runtime sends first over TLS on its default settings. Opens one connection with the default
// SSLSocketFactory (what HttpsURLConnection and most Java clients use) and starts the handshake; the listener on the
// other end records the ClientHello and closes, so the handshake is expected to fail.
import javax.net.ssl.SSLSocket;
import javax.net.ssl.SSLSocketFactory;

public class Hello {
    public static void main(String[] a) throws Exception {
        SSLSocketFactory f = (SSLSocketFactory) SSLSocketFactory.getDefault();
        try (SSLSocket s = (SSLSocket) f.createSocket(a[0], Integer.parseInt(a[1]))) {
            s.setSoTimeout(5000);
            try { s.startHandshake(); } catch (Exception e) { System.out.println("handshake ended: " + e.getClass().getSimpleName()); }
        }
        System.out.println("java " + System.getProperty("java.runtime.version") + " " + System.getProperty("java.vendor"));
    }
}
