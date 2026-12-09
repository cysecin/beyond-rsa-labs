// Lab 6 "reporting" job (.NET): reads the day's payments from PostgreSQL (TLS) and uploads a file
// to the core-banking SFTP server (SSH). One run per call, like a nightly job.
using System;
using System.IO;
using System.Text;
using Npgsql;
using Renci.SshNet;

var cs = Environment.GetEnvironmentVariable("PG_CS")!;
var sb = new StringBuilder("id,payer,payee,amount,created\n");
await using (var db = new NpgsqlConnection(cs))
{
    await db.OpenAsync();
    await using var cmd = new NpgsqlCommand("SELECT id, payer, payee, amount, created FROM payments ORDER BY id", db);
    await using var r = await cmd.ExecuteReaderAsync();
    while (await r.ReadAsync())
        sb.Append($"{r.GetInt64(0)},{r.GetString(1)},{r.GetString(2)},{r.GetDecimal(3)},{r.GetDateTime(4):O}\n");
}
var bytes = Encoding.UTF8.GetBytes(sb.ToString());
using (var sftp = new SftpClient(Environment.GetEnvironmentVariable("SFTP_HOST")!, 2222, "bank", Environment.GetEnvironmentVariable("SFTP_PASS")!))
{
    sftp.Connect();
    Console.WriteLine($"reporting: .NET {Environment.Version}, SSH kex {sftp.ConnectionInfo.CurrentKeyExchangeAlgorithm}");
    using var ms = new MemoryStream(bytes);
    sftp.UploadFile(ms, $"report-{DateTime.UtcNow:yyyyMMdd-HHmmss}.csv");
    sftp.Disconnect();
}
Console.WriteLine($"reporting: uploaded {bytes.Length} bytes");
