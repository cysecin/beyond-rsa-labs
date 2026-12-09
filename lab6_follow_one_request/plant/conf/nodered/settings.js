// Lab 6 plant: Node-RED 5.0 operator screen over HTTPS. Its MQTT link uses Node.js 24's OpenSSL 3.5.9 defaults.
const fs = require("fs");
module.exports = {
  uiPort: 1880,
  https: { key: fs.readFileSync("/certs/plant.key"), cert: fs.readFileSync("/certs/plant-chain.crt") },
  flowFile: "flows.json",
  credentialSecret: false,
  diagnostics: { enabled: false },
  telemetry: { enabled: false },
  editorTheme: { tours: false, projects: { enabled: false } },
  logging: { console: { level: "info", metrics: false, audit: false } }
};
