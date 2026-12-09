// CysecIn Lab 9: one HTTPS request with Java's default settings (HttpsURLConnection), to record what Java sends first.
// Run with: java Get.java https://127.0.0.1:9449/
public class Get {
    public static void main(String[] a) {
        try {
            java.net.URLConnection c = new java.net.URL(a[0]).openConnection();
            c.setConnectTimeout(10000);
            c.setReadTimeout(10000);
            c.getInputStream().close();
            System.out.println("java: ok");
        } catch (Exception e) {
            System.out.println("java: " + e);
        }
    }
}
