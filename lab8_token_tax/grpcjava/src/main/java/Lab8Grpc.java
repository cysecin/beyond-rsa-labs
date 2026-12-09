// Lab 8 grpc-java: "server" answers /lab8.Echo/Call on 443 with grpc-java's defaults; "client" calls it N times
// over one channel with "authorization: Bearer <token>" plus extra x-token-N metadata. Raw byte messages, no protoc.
// Usage: server | client <host> <sni> <token file|none> <n> <extra> <label> <server label>
import io.grpc.*;
import io.grpc.netty.shaded.io.grpc.netty.GrpcSslContexts;
import io.grpc.netty.shaded.io.grpc.netty.NettyChannelBuilder;
import io.grpc.netty.shaded.io.grpc.netty.NettyServerBuilder;
import io.grpc.stub.ClientCalls;
import io.grpc.stub.MetadataUtils;
import io.grpc.stub.ServerCalls;
import java.io.ByteArrayInputStream;
import java.io.File;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;

public class Lab8Grpc {
  static final MethodDescriptor.Marshaller<byte[]> BYTES = new MethodDescriptor.Marshaller<>() {
    public InputStream stream(byte[] v) { return new ByteArrayInputStream(v); }
    public byte[] parse(InputStream in) { try { return in.readAllBytes(); } catch (Exception e) { throw new RuntimeException(e); } }
  };
  static final MethodDescriptor<byte[], byte[]> CALL = MethodDescriptor.<byte[], byte[]>newBuilder()
      .setType(MethodDescriptor.MethodType.UNARY).setFullMethodName("lab8.Echo/Call")
      .setRequestMarshaller(BYTES).setResponseMarshaller(BYTES).build();

  public static void main(String[] a) throws Exception {
    if (a[0].equals("server")) {
      ServerServiceDefinition svc = ServerServiceDefinition.builder("lab8.Echo")
          .addMethod(CALL, ServerCalls.asyncUnaryCall((req, obs) -> { obs.onNext("ok".getBytes()); obs.onCompleted(); }))
          .build();
      Server s = NettyServerBuilder.forPort(443)
          .sslContext(GrpcSslContexts.forServer(new File("/certs/srv.crt"), new File("/certs/srv.key")).build())
          .addService(svc).build().start();
      System.out.println("grpc-java " + Grpc.class.getPackage().getImplementationVersion() + " server on 443");
      s.awaitTermination();
      return;
    }
    String host = a[1], sni = a[2], tokf = a[3], label = a[6], server = a[7];
    int n = Integer.parseInt(a[4]), extra = Integer.parseInt(a[5]);
    String tok = tokf.equals("none") ? "" : Files.readString(Path.of(tokf)).strip();
    ManagedChannel ch = NettyChannelBuilder.forAddress(host, 443).overrideAuthority(sni)
        .sslContext(GrpcSslContexts.forClient().trustManager(new File("/certs/ca.crt")).build()).build();
    Metadata h = new Metadata();
    if (!tok.isEmpty()) {
      h.put(Metadata.Key.of("authorization", Metadata.ASCII_STRING_MARSHALLER), "Bearer " + tok);
      for (int j = 2; j <= extra + 1; j++) h.put(Metadata.Key.of("x-token-" + j, Metadata.ASCII_STRING_MARSHALLER), tok);
    }
    Channel c = ClientInterceptors.intercept(ch, MetadataUtils.newAttachHeadersInterceptor(h));
    int ok = 0;
    String first = "";
    long t0 = System.nanoTime();
    for (int i = 0; i < n; i++) {
      try {
        ClientCalls.blockingUnaryCall(c, CALL, CallOptions.DEFAULT.withDeadlineAfter(10, java.util.concurrent.TimeUnit.SECONDS),
            "hello".getBytes(StandardCharsets.UTF_8));
        ok++;
      } catch (StatusRuntimeException e) {
        if (first.isEmpty()) first = e.getStatus().getCode() + ": " + e.getStatus().getDescription();
      }
    }
    double ms = (System.nanoTime() - t0) / 1e6;
    System.out.printf("{\"client\":\"grpc-java\",\"version\":\"%s\",\"server\":\"%s\",\"token\":\"%s\",\"extra_token_headers\":%d,\"n\":%d,\"ok\":%d,\"first_err\":\"%s\",\"ms\":%.1f}%n",
        Grpc.class.getPackage().getImplementationVersion(), server, label, extra, n, ok,
        first.replace("\"", "'").replace("\n", " "), ms);
    ch.shutdownNow();
  }
}
