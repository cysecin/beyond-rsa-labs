// Lab 6 "payments" service (Java). Behind its Envoy sidecar on 127.0.0.1:8080.
// POST /api/payments -> PostgreSQL (JDBC over TLS), Kafka topic payment.created (TLS), RabbitMQ queue notify (AMQPS).
import com.sun.net.httpserver.*;
import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.security.cert.*;
import java.sql.*;
import java.util.*;
import javax.net.ssl.*;
import org.apache.kafka.clients.producer.*;
import com.rabbitmq.client.*;

public class Payments {
  static java.sql.Connection db;
  static KafkaProducer<String, String> kafka;
  static com.rabbitmq.client.Connection amqp;
  static Channel ch;

  static synchronized void connect() throws Exception {
    if (db == null || db.isClosed()) {
      db = DriverManager.getConnection(System.getenv("PG_URL"), System.getenv("PG_USER"), System.getenv("PG_PASS"));
    }
    if (kafka == null) {
      Properties p = new Properties();
      p.put("bootstrap.servers", System.getenv("KAFKA"));
      p.put("security.protocol", "SSL");
      p.put("ssl.truststore.type", "PEM");
      p.put("ssl.truststore.location", "/certs/ca.crt");
      p.put("key.serializer", "org.apache.kafka.common.serialization.StringSerializer");
      p.put("value.serializer", "org.apache.kafka.common.serialization.StringSerializer");
      p.put("acks", "all");
      kafka = new KafkaProducer<>(p);
    }
    if (amqp == null || !amqp.isOpen()) {
      CertificateFactory cf = CertificateFactory.getInstance("X.509");
      KeyStore ts = KeyStore.getInstance(KeyStore.getDefaultType()); ts.load(null, null);
      try (InputStream in = new FileInputStream("/certs/ca.crt")) { ts.setCertificateEntry("lab", cf.generateCertificate(in)); }
      TrustManagerFactory tmf = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm()); tmf.init(ts);
      SSLContext ctx = SSLContext.getInstance("TLS"); ctx.init(null, tmf.getTrustManagers(), null);
      ConnectionFactory f = new ConnectionFactory();
      f.setHost(System.getenv("RABBIT_HOST")); f.setPort(5671);
      f.setUsername(System.getenv("RABBIT_USER")); f.setPassword(System.getenv("RABBIT_PASS"));
      f.useSslProtocol(ctx); f.enableHostnameVerification();
      amqp = f.newConnection("payments");
      ch = amqp.createChannel();
      ch.queueDeclare("notify", true, false, false, null);
    }
  }

  public static void main(String[] a) throws Exception {
    HttpServer s = HttpServer.create(new InetSocketAddress("127.0.0.1", 8080), 64);
    s.createContext("/health", x -> reply(x, 200, "ok"));
    s.createContext("/api/payments", x -> {
      try {
        String body = new String(x.getRequestBody().readAllBytes(), StandardCharsets.UTF_8);
        Map<String, String> f = new HashMap<>();
        for (String kv : body.split("&")) { String[] p = kv.split("=", 2); if (p.length == 2) f.put(p[0], URLDecoder.decode(p[1], StandardCharsets.UTF_8)); }
        String to = f.getOrDefault("to", "unknown"), amount = f.getOrDefault("amount", "0");
        String user = Optional.ofNullable(x.getRequestHeaders().getFirst("X-Bank-User")).orElse("partner");
        long id;
        synchronized (Payments.class) {
          connect();
          try (PreparedStatement ps = db.prepareStatement("INSERT INTO payments(payer, payee, amount) VALUES (?,?,?) RETURNING id")) {
            ps.setString(1, user); ps.setString(2, to); ps.setBigDecimal(3, new java.math.BigDecimal(amount));
            try (ResultSet rs = ps.executeQuery()) { rs.next(); id = rs.getLong(1); }
          }
          String ev = "{\"id\":" + id + ",\"payer\":\"" + user + "\",\"payee\":\"" + to + "\",\"amount\":" + amount + "}";
          kafka.send(new ProducerRecord<>("payment.created", String.valueOf(id), ev)).get();
          ch.basicPublish("", "notify", null, ev.getBytes(StandardCharsets.UTF_8));
        }
        String accept = Optional.ofNullable(x.getRequestHeaders().getFirst("Accept")).orElse("");
        if (accept.contains("text/html"))
          reply(x, 201, "<!doctype html><title>Payment sent</title><h1 id=done>Payment " + id + " sent</h1><p>" + amount + " to " + to + "</p>");
        else reply(x, 201, "{\"id\":" + id + "}");
      } catch (Exception e) {
        e.printStackTrace();
        synchronized (Payments.class) { db = null; }
        reply(x, 500, "error: " + e.getMessage());
      }
    });
    s.start();
    System.out.println("payments listening on 127.0.0.1:8080, java " + System.getProperty("java.version"));
  }

  static void reply(HttpExchange x, int code, String body) throws IOException {
    byte[] b = body.getBytes(StandardCharsets.UTF_8);
    x.getResponseHeaders().set("Content-Type", body.startsWith("<") ? "text/html; charset=utf-8" : "application/json");
    x.sendResponseHeaders(code, b.length);
    try (OutputStream o = x.getResponseBody()) { o.write(b); }
  }
}
