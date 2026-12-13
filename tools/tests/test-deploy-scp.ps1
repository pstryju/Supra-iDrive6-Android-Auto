# Offline integration test: fake SSH/SCP processes, no network or head-unit access.
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$testRoot = Join-Path $repo ('build/deploy-scp-test-' + [Guid]::NewGuid().ToString('N'))
$bin = New-Item -ItemType Directory -Path (Join-Path $testRoot 'bin') -Force
$source = @'
using System;
using System.IO;
using System.Text;
public static class FakeTransfer {
    static string Root { get { return Environment.GetEnvironmentVariable("NBT_DEPLOY_TEST_ROOT"); } }
    static void Ack(Stream s) { s.WriteByte(0); s.Flush(); }
    static string Line(Stream s) {
        var b = new StringBuilder(); int c;
        while ((c = s.ReadByte()) >= 0 && c != 10) b.Append((char)c);
        return b.ToString();
    }
    public static int Main(string[] args) {
        string mode = Environment.GetEnvironmentVariable("NBT_DEPLOY_TEST_MODE");
        string name = Path.GetFileNameWithoutExtension(Environment.GetCommandLineArgs()[0]);
        string command = args[args.Length - 1];
        File.AppendAllText(Path.Combine(Root, "calls.txt"), name + " " + command + "\n");
        if (name == "scp") return 0;
        if (command.Contains("NBT_SCP_PRESENT")) {
            Console.WriteLine(mode == "present" ? "NBT_SCP_PRESENT" : "NBT_SCP_MISSING");
            return 0;
        }
        string remote = Path.Combine(Root, "remote"); Directory.CreateDirectory(remote);
        if (command.StartsWith("cat >")) {
            using (var f = File.Create(Path.Combine(remote, "scp"))) Console.OpenStandardInput().CopyTo(f);
            return 0;
        }
        if (command.StartsWith("exec ")) {
            Stream input = Console.OpenStandardInput(), output = Console.OpenStandardOutput();
            if (mode == "reject") {
                output.WriteByte(1); byte[] err = Encoding.ASCII.GetBytes("test rejection\n");
                output.Write(err, 0, err.Length); output.Flush(); return 1;
            }
            string dir = command.Contains("/tools'") ? Path.Combine(remote, "tools") : remote;
            Directory.CreateDirectory(dir); Ack(output);
            for (;;) {
                string header = Line(input); if (header.Length == 0) return 0;
                string[] fields = header.Split(new char[] {' '}, 3);
                if (fields.Length != 3 || fields[0] != "C0644") return 2;
                long left = Int64.Parse(fields[1]); Ack(output);
                using (var f = File.Create(Path.Combine(dir, fields[2]))) {
                    byte[] buf = new byte[8192];
                    while (left > 0) {
                        int n = input.Read(buf, 0, (int)Math.Min(left, buf.Length));
                        if (n <= 0) return 3;
                        f.Write(buf, 0, n); left -= n;
                    }
                }
                if (input.ReadByte() != 0) return 4; Ack(output);
            }
        }
        if (command.StartsWith("mv ")) {
            foreach (string f in Directory.GetFiles(remote, "nbt-deploy-*.sh"))
                File.Move(f, Path.Combine(remote, "deploy.sh"));
        }
        // Record the bytes before simulated cleanup; the real wrapper is QNX-only.
        if (command.StartsWith("sh ") && File.Exists(Path.Combine(remote, "scp")))
            File.Copy(Path.Combine(remote, "scp"), Path.Combine(Root, "bootstrap-received"));
        if (command.StartsWith("sh ") || command.Contains("rm -f"))
            File.Delete(Path.Combine(remote, "scp"));
        return 0;
    }
}
'@
Add-Type -TypeDefinition $source -OutputAssembly (Join-Path $bin.FullName 'ssh.exe') -OutputType ConsoleApplication
Copy-Item -LiteralPath (Join-Path $bin.FullName 'ssh.exe') -Destination (Join-Path $bin.FullName 'scp.exe')
$savedPath = $env:PATH
$savedMode = $env:NBT_DEPLOY_TEST_MODE
$savedRoot = $env:NBT_DEPLOY_TEST_ROOT
try {
    $env:PATH = $bin.FullName + ';' + $env:PATH
    foreach ($mode in @('present', 'missing', 'reject')) {
        $case = New-Item -ItemType Directory -Path (Join-Path $testRoot $mode)
        $payload = New-Item -ItemType Directory -Path (Join-Path $case.FullName 'payload/tools') -Force
        $payloadRoot = Split-Path -Parent $payload.FullName
        $bytes = New-Object byte[] 65537
        for ($i = 0; $i -lt $bytes.Length; $i++) { $bytes[$i] = $i % 256 }
        foreach ($file in @('install.sh', 'nbt-aad', 'kombi-player', 'libNbtAad.so', 'NbtAad.xml', 'NbtAad_ALL_Texts.zip', 'NbtAad_ALL_Images.zip', 'NbtAad.manifest', 'tools/test_display', 'tools/test_controls', 'tools/scp')) {
            [IO.File]::WriteAllBytes((Join-Path $payloadRoot $file), $bytes)
        }
        $env:NBT_DEPLOY_TEST_MODE = $mode
        $env:NBT_DEPLOY_TEST_ROOT = $case.FullName
        $savedPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue' # stderr is expected in the rejection case
            & powershell.exe -NoProfile -File (Join-Path $repo 'tools/deploy-evo.ps1') -InteractivePassword -PayloadDirectory $payloadRoot -WithTools *> (Join-Path $case.FullName 'test.log')
            $code = $LASTEXITCODE
        } finally { $ErrorActionPreference = $savedPreference }
        if (($mode -eq 'reject') -ne ($code -ne 0)) { throw "Unexpected exit $code for $mode" }
        $calls = [IO.File]::ReadAllText((Join-Path $case.FullName 'calls.txt'))
        if ($mode -eq 'present') {
            if ($calls.Contains('cat >') -or $calls.Contains('exec ')) { throw 'Existing scp must not be bootstrapped' }
            if (@($calls -split "`n" | Where-Object { $_ -like 'scp *' }).Count -ne 3) { throw 'Expected native SCP for all three transfers' }
        } elseif ($mode -eq 'missing') {
            foreach ($file in @('nbt-aad', 'kombi-player', 'libNbtAad.so', 'tools/test_display', 'tools/test_controls')) {
                if ((Get-FileHash -LiteralPath (Join-Path $payloadRoot $file)).Hash -ne
                    (Get-FileHash -LiteralPath (Join-Path $case.FullName "remote/$file")).Hash) { throw "Binary mismatch: $file" }
            }
            if ((Get-FileHash -LiteralPath (Join-Path $payloadRoot 'tools/scp')).Hash -ne
                (Get-FileHash -LiteralPath (Join-Path $case.FullName 'bootstrap-received')).Hash) { throw 'Bootstrap was transcoded' }
            if (-not (Test-Path -LiteralPath (Join-Path $case.FullName 'remote/deploy.sh'))) { throw 'Wrapper not renamed' }
        } elseif (-not $calls.Contains('rm -f')) { throw 'Missing recovery after transfer failure' }
        if (Test-Path -LiteralPath (Join-Path $case.FullName 'remote/scp')) { throw 'Temporary scp left behind' }
        if ($calls.Contains('/usr/bin/scp')) { throw 'Must not modify system-installed scp' }
        Write-Host "PASS: $mode"
    }
} finally {
    $env:PATH = $savedPath
    $env:NBT_DEPLOY_TEST_MODE = $savedMode
    $env:NBT_DEPLOY_TEST_ROOT = $savedRoot
}
