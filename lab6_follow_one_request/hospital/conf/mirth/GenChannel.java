// Lab 6, hospital path: builds the Mirth Connect 4.5.2 channel with Mirth's own model classes, so every property keeps
// the product's default and only the lines below differ. See ../../README.md for how it is compiled and run.
// The channel: an MLLP listener on 6661 (as shipped: the open-source edition has no TLS for it) takes HL7 v2 ORU^R01
// lab results from the analyzer, turns the first OBX into a FHIR Observation and POSTs it over HTTPS to the FHIR server.
import com.mirth.connect.connectors.http.HttpDispatcherProperties;
import com.mirth.connect.connectors.tcp.TcpReceiverProperties;
import com.mirth.connect.model.*;
import com.mirth.connect.model.converters.ObjectXMLSerializer;
import com.mirth.connect.plugins.datatypes.hl7v2.HL7v2DataTypeProperties;
import com.mirth.connect.plugins.javascriptstep.JavaScriptStep;

public class GenChannel {
    static Transformer tf() {
        Transformer t = new Transformer();
        t.setInboundDataType("HL7V2"); t.setOutboundDataType("HL7V2");
        t.setInboundProperties(new HL7v2DataTypeProperties()); t.setOutboundProperties(new HL7v2DataTypeProperties());
        return t;
    }

    public static void main(String[] a) throws Exception {
        ObjectXMLSerializer ser = ObjectXMLSerializer.getInstance();
        ser.init("4.5.2");
        Channel ch = new Channel();
        ch.setId("6c1b0e5a-1ab6-4c4e-9a59-0000000000a6");
        ch.setName("Lab results to FHIR");
        ch.setDescription("Lab 6 hospital path: analyzer (HL7 v2 over MLLP) -> FHIR server (HTTPS)");
        ch.setNextMetaDataId(2);
        ch.setRevision(1);

        Connector src = new Connector();
        src.setMetaDataId(0); src.setName("sourceConnector"); src.setMode(Connector.Mode.SOURCE);
        src.setTransportName("TCP Listener"); src.setEnabled(true);
        TcpReceiverProperties tcp = new TcpReceiverProperties();
        tcp.getListenerConnectorProperties().setPort("6661");
        src.setProperties(tcp);
        Transformer t = tf();
        JavaScriptStep step = new JavaScriptStep();
        step.setName("HL7 OBX to FHIR Observation"); step.setSequenceNumber("0"); step.setEnabled(true);
        step.setScript(String.join("\n",
            "var segs = String(connectorMessage.getRawData()).split(/\\r\\n|\\r|\\n/);",
            "var pid = 'unknown', obx = null;",
            "for (var i = 0; i < segs.length; i++) { var f = segs[i].split('|');",
            "  if (f[0] == 'PID') pid = f[3].split('^')[0];",
            "  if (f[0] == 'OBX' && !obx) obx = f; }",
            "var code = obx[3].split('^');",
            "var obs = { resourceType: 'Observation', status: 'final',",
            "  category: [{ coding: [{ system: 'http://terminology.hl7.org/CodeSystem/observation-category', code: 'laboratory' }] }],",
            "  code: { coding: [{ system: 'http://loinc.org', code: code[0], display: code[1] }] },",
            "  subject: { reference: 'Patient/' + pid }, effectiveDateTime: new Date().toISOString(),",
            "  valueQuantity: { value: parseFloat(obx[5]), unit: obx[6], system: 'http://unitsofmeasure.org', code: obx[6] } };",
            "channelMap.put('obs', JSON.stringify(obs));"));
        t.getElements().add(step);
        src.setTransformer(t);
        src.setFilter(new Filter());
        ch.setSourceConnector(src);

        Connector dst = new Connector();
        dst.setMetaDataId(1); dst.setName("FHIR server"); dst.setMode(Connector.Mode.DESTINATION);
        dst.setTransportName("HTTP Sender"); dst.setEnabled(true);
        HttpDispatcherProperties http = new HttpDispatcherProperties();
        http.setHost("https://fhir.apps.hospital.test:8443/Observation");
        http.setMethod("post");
        http.setContentType("application/fhir+json");
        http.setCharset("UTF-8");
        http.setContent("${obs}");
        dst.setProperties(http);
        dst.setTransformer(tf());
        dst.setResponseTransformer(tf());
        dst.setFilter(new Filter());
        ch.addDestination(dst);
        System.out.println(ser.serialize(ch));
    }
}
