using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Security.Cryptography.X509Certificates;
using System.ServiceProcess;
using System.Text;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: System.Reflection.AssemblyTitle("WatchBridge Diagnostics")]
[assembly: System.Reflection.AssemblyDescription("Diagnóstico local y de solo lectura de componentes Apple")]
[assembly: System.Reflection.AssemblyCompany("AXIOMZERO-lab")]
[assembly: System.Reflection.AssemblyProduct("WatchBridge Diagnostics")]
[assembly: System.Reflection.AssemblyVersion("1.0.0.0")]
[assembly: System.Reflection.AssemblyFileVersion("1.0.0.0")]

namespace WatchBridgeDiagnostics
{
    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            if (args.Length == 2 && args[0] == "--self-test")
            {
                try { File.WriteAllText(args[1], Probe.SelfTest(), Encoding.UTF8); return 0; }
                catch { return 1; }
            }
            if (args.Length == 2 && args[0] == "--ui-test")
            {
                try
                {
                    using (var form = new Dashboard())
                    {
                        var timer = new System.Windows.Forms.Timer { Interval = 400 };
                        var ok = false;
                        timer.Tick += delegate
                        {
                            timer.Stop();
                            try
                            {
                                using (var bitmap = new Bitmap(form.Width, form.Height))
                                {
                                    form.DrawToBitmap(bitmap, new Rectangle(0, 0, bitmap.Width, bitmap.Height));
                                    bitmap.Save(args[1], System.Drawing.Imaging.ImageFormat.Png);
                                }
                                ok = true;
                            }
                            finally { form.Close(); timer.Dispose(); }
                        };
                        form.Shown += delegate { timer.Start(); };
                        Application.Run(form);
                        return ok ? 0 : 1;
                    }
                }
                catch { return 1; }
            }
            Application.Run(new Dashboard());
            return 0;
        }
    }

    internal sealed class ScanResult
    {
        public string Report;
        public string DeviceService;
        public int SignedNativeCandidates;
        public int Libraries;
        public bool Proxy;
        public bool ProxyUnknown;
    }

    internal sealed class Root
    {
        public readonly string Path;
        public readonly string Origin;
        public Root(string path, string origin) { Path = path; Origin = origin; }
    }

    internal static class PackageApi
    {
        private const int InsufficientBuffer = 122;
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
        private static extern int GetPackagesByPackageFamily(string family, ref uint count, IntPtr names, ref uint length, IntPtr buffer);
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, ExactSpelling = true)]
        private static extern int GetPackagePathByFullName(string fullName, ref uint length, StringBuilder path);

        public static List<string> FindRoots(string family, out bool complete)
        {
            complete = true;
            var roots = new List<string>();
            IntPtr names = IntPtr.Zero, buf = IntPtr.Zero;
            try
            {
                uint count = 0, chars = 0;
                int status = GetPackagesByPackageFamily(family, ref count, IntPtr.Zero, ref chars, IntPtr.Zero);
                if (status == 0 && count == 0) return roots;
                if (status != InsufficientBuffer || count == 0 || count > 256 || chars == 0 || chars > 65536)
                { complete = false; return roots; }
                names = Marshal.AllocHGlobal(checked((int)count * IntPtr.Size));
                buf = Marshal.AllocHGlobal(checked((int)chars * 2));
                uint maxCount = count, maxChars = chars;
                status = GetPackagesByPackageFamily(family, ref count, names, ref chars, buf);
                if (status != 0 || count > maxCount || chars > maxChars) { complete = false; return roots; }
                for (int i = 0; i < (int)count; i++)
                {
                    IntPtr ptr = Marshal.ReadIntPtr(names, i * IntPtr.Size);
                    long offset = ptr.ToInt64() - buf.ToInt64();
                    if (offset < 0 || offset >= (long)maxChars * 2 || (offset % 2) != 0) { complete = false; continue; }
                    int available = (int)((long)maxChars * 2 - offset) / 2;
                    string value = Marshal.PtrToStringUni(ptr, available);
                    int end = value.IndexOf('\0');
                    if (end <= 0) { complete = false; continue; }
                    string fullName = value.Substring(0, end);
                    uint size = 0;
                    status = GetPackagePathByFullName(fullName, ref size, null);
                    if (status != InsufficientBuffer || size == 0 || size > 32768) { complete = false; continue; }
                    var path = new StringBuilder((int)size);
                    status = GetPackagePathByFullName(fullName, ref size, path);
                    if (status == 0 && Directory.Exists(path.ToString())) roots.Add(path.ToString());
                    else complete = false;
                }
            }
            catch { complete = false; }
            finally
            {
                if (names != IntPtr.Zero) Marshal.FreeHGlobal(names);
                if (buf != IntPtr.Zero) Marshal.FreeHGlobal(buf);
            }
            return roots;
        }
    }

    internal static class Trust
    {
        [StructLayout(LayoutKind.Sequential)]
        private struct FileInfoNative
        {
            public uint cbStruct;
            public IntPtr pcwszFilePath, hFile, pgKnownSubject;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct Data
        {
            public uint cbStruct;
            public IntPtr pPolicyCallbackData, pSIPClientData;
            public uint dwUIChoice, fdwRevocationChecks, dwUnionChoice;
            public IntPtr pFile;
            public uint dwStateAction;
            public IntPtr hWVTStateData, pwszURLReference;
            public uint dwProvFlags, dwUIContext;
            public IntPtr pSignatureSettings;
        }

        [DllImport("wintrust.dll", ExactSpelling = true)]
        private static extern int WinVerifyTrust(IntPtr hwnd, ref Guid action, ref Data data);
        private static readonly Guid GenericVerify = new Guid("00AAC56B-CD44-11D0-8CC2-00C04FC295EE");

        public static string CheckApple(string path)
        {
            IntPtr pPath = IntPtr.Zero, pFile = IntPtr.Zero;
            Data data = new Data();
            bool invoked = false;
            Guid action = GenericVerify;
            try
            {
                pPath = Marshal.StringToHGlobalUni(path);
                var file = new FileInfoNative { cbStruct = (uint)Marshal.SizeOf(typeof(FileInfoNative)), pcwszFilePath = pPath };
                pFile = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(FileInfoNative)));
                Marshal.StructureToPtr(file, pFile, false);
                data.cbStruct = (uint)Marshal.SizeOf(typeof(Data));
                data.dwUIChoice = 2; // WTD_UI_NONE
                data.fdwRevocationChecks = 0; // WTD_REVOKE_NONE
                data.dwUnionChoice = 1; // WTD_CHOICE_FILE
                data.pFile = pFile;
                data.dwStateAction = 1; // WTD_STATEACTION_VERIFY
                // No network revocation queries; cached trust check, not full online validation.
                data.dwProvFlags = 0x1000 | 0x10; // WTD_CACHE_ONLY_URL_RETRIEVAL | WTD_REVOCATION_CHECK_NONE
                invoked = true;
                int status = WinVerifyTrust(new IntPtr(-1), ref action, ref data);
                if (status != 0) return "firma o confianza no verificada (0x" + unchecked((uint)status).ToString("X8") + ")";
                using (var signed = X509Certificate.CreateFromSignedFile(path))
                using (var cert = new X509Certificate2(signed))
                {
                    string publisher = cert.GetNameInfo(X509NameType.SimpleName, false);
                    return String.Equals(publisher, "Apple Inc.", StringComparison.OrdinalIgnoreCase)
                        || String.Equals(publisher, "Apple Inc", StringComparison.OrdinalIgnoreCase)
                        ? "Apple: firma confiable en caché" : "firma confiable, editor distinto de Apple";
                }
            }
            catch { return "firma no verificada"; }
            finally
            {
                if (invoked)
                {
                    try { data.dwStateAction = 2; WinVerifyTrust(new IntPtr(-1), ref action, ref data); }
                    catch { }
                }
                if (pFile != IntPtr.Zero) Marshal.FreeHGlobal(pFile);
                if (pPath != IntPtr.Zero) Marshal.FreeHGlobal(pPath);
            }
        }
    }

    internal static class Probe
    {
        public static string ImageArchitecture(string path)
        {
            try
            {
                using (var stream = File.Open(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                using (var reader = new BinaryReader(stream))
                {
                    if (stream.Length < 70 || reader.ReadUInt16() != 0x5A4D) return "inválida";
                    stream.Position = 0x3C;
                    long pe = reader.ReadUInt32();
                    if (pe < 64 || pe > stream.Length - 6) return "inválida";
                    stream.Position = pe;
                    if (reader.ReadUInt32() != 0x00004550) return "inválida";
                    switch (reader.ReadUInt16())
                    {
                        case 0x8664: return "x64";
                        case 0x014C: return "x86";
                        case 0xAA64: return "ARM64";
                        default: return "desconocida";
                    }
                }
            }
            catch { return "ilegible"; }
        }

        private static string VersionOf(string path)
        {
            try
            {
                var version = FileVersionInfo.GetVersionInfo(path);
                return String.Format("{0}.{1}.{2}.{3}", version.FileMajorPart, version.FileMinorPart, version.FileBuildPart, version.FilePrivatePart);
            }
            catch { return "desconocida"; }
        }

        private static string Service(string name)
        {
            try { using (var service = new ServiceController(name)) return service.Status.ToString(); }
            catch { return "No detectado o inaccesible"; }
        }

        private static void AddRoot(List<Root> roots, string parent, string suffix, string origin)
        {
            if (!String.IsNullOrWhiteSpace(parent)) roots.Add(new Root(Path.Combine(parent, suffix), origin));
        }

        private static bool CheckProxy(out string description)
        {
            bool environment = new[] {"HTTP_PROXY","HTTPS_PROXY","ALL_PROXY"}.Any(name =>
                !String.IsNullOrWhiteSpace(Environment.GetEnvironmentVariable(name)));
            string manual = "desconocido";
            bool enabled = false;
            try
            {
                using (var key = Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Internet Settings", false))
                {
                    if (key != null && key.GetValue("ProxyEnable") is int)
                    { enabled = (int)key.GetValue("ProxyEnable") == 1; manual = enabled ? "activado" : "desactivado"; }
                }
            }
            catch { }
            description = "Variables de proxy presentes: " + (environment ? "sí" : "no") + "\r\nProxy manual de Windows: " + manual;
            return environment || enabled;
        }

        public static ScanResult Scan()
        {
            var output = new StringBuilder();
            var result = new ScanResult();
            output.AppendLine("WATCHBRIDGE DIAGNOSTICS 1.0");
            output.AppendLine("Informe local de solo lectura; sin cuentas ni identificadores.");
            output.AppendLine("Arquitectura de Windows: " + (Environment.Is64BitOperatingSystem ? "64 bits" : "32 bits"));
            result.DeviceService = Service("Apple Mobile Device Service");
            output.AppendLine("Apple Mobile Device Service: " + result.DeviceService);
            output.AppendLine("Windows Time: " + Service("W32Time"));
            string proxy;
            result.Proxy = CheckProxy(out proxy);
            result.ProxyUnknown = proxy.Contains("desconocido");
            output.AppendLine(proxy);
            output.AppendLine();
            output.AppendLine("COMPONENTES APPLE");
            var roots = new List<Root>();
            foreach (var env in new[] {"ProgramFiles","ProgramFiles(x86)","ProgramW6432"})
                foreach (var suffix in new[] {"iTunes","iCloud","Apple","Common Files\\Apple\\Apple Application Support",
                    "Common Files\\Apple\\Internet Services","Common Files\\Apple\\Apple Mobile Device Support"})
                    AddRoot(roots, Environment.GetEnvironmentVariable(env), suffix, "escritorio");
            foreach (var env in new[] {"CommonProgramFiles","CommonProgramFiles(x86)","CommonProgramW6432"})
                foreach (var suffix in new[] {"Apple\\Apple Application Support","Apple\\Internet Services","Apple\\Apple Mobile Device Support"})
                    AddRoot(roots, Environment.GetEnvironmentVariable(env), suffix, "escritorio");
            bool incomplete = false;
            foreach (var name in new[] {"iTunes","iCloud","AppleDevices"})
            {
                bool complete;
                var packageRoots = PackageApi.FindRoots("AppleInc." + name + "_nzyj5cx40ttqa", out complete);
                if (!complete) incomplete = true;
                output.AppendLine("Microsoft Store · " + name + ": " + (packageRoots.Count > 0 ? "detectado" : complete ? "no detectado para este usuario" : "inconcluso"));
                foreach (var root in packageRoots)
                    foreach (var suffix in new[] {"","iTunes","Apple Application Support","Internet Services",
                        "VFS\\ProgramFilesX64\\iTunes","VFS\\ProgramFilesX86\\iTunes",
                        "VFS\\ProgramFilesCommonX64\\Apple\\Apple Application Support","VFS\\ProgramFilesCommonX86\\Apple\\Apple Application Support",
                        "VFS\\ProgramFilesCommonX64\\Apple\\Internet Services","VFS\\ProgramFilesCommonX86\\Apple\\Internet Services"})
                        AddRoot(roots, root, suffix, "Microsoft Store");
            }
            output.AppendLine();
            output.AppendLine("BIBLIOTECAS CANDIDATAS");
            var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (var root in roots)
            {
                foreach (var file in new[] {"CoreADI64.dll","CoreADI.dll","AOSKit.dll"})
                {
                    var path = Path.Combine(root.Path, file);
                    if (!seen.Add(path)) continue;
                    try
                    {
                        var attributes = File.GetAttributes(path);
                        if ((attributes & FileAttributes.Directory) != 0) continue;
                        if ((attributes & FileAttributes.ReparsePoint) != 0)
                        { incomplete = true; continue; }
                    }
                    catch (UnauthorizedAccessException) { incomplete = true; continue; }
                    catch (IOException) { continue; }
                    catch { incomplete = true; continue; }
                    var architecture = ImageArchitecture(path);
                    var trust = Trust.CheckApple(path);
                    result.Libraries += 1;
                    output.AppendLine(file + " | " + root.Origin + " | " + architecture + " | v" + VersionOf(path) + " | " + trust);
                    if (file.StartsWith("CoreADI", StringComparison.OrdinalIgnoreCase) && architecture == "x64" && trust == "Apple: firma confiable en caché")
                        result.SignedNativeCandidates += 1;
                }
            }
            if (result.Libraries == 0) output.AppendLine("No se encontraron bibliotecas en las ubicaciones consultadas; no demuestra su ausencia.");
            output.AppendLine("Inspección: " + (incomplete ? "parcial; algunas ubicaciones no fueron accesibles" : "ubicaciones previstas consultadas"));
            output.AppendLine("CoreADI x64 con firma Apple confiable en caché: " + result.SignedNativeCandidates);
            output.AppendLine();
            output.AppendLine(result.SignedNativeCandidates > 0
                ? "RESULTADO: existe un candidato para estudiar autenticación local; compatibilidad con Apple aún no demostrada."
                : "RESULTADO: no se verificaron los requisitos de autenticación local. No instalar componentes adicionales todavía.");
            output.AppendLine("Nota: la confianza se comprueba con datos disponibles en caché, sin consultar revocación en línea.");
            output.AppendLine("No se cargó ninguna DLL ni se realizó inicio de sesión, modificación de dispositivos o envío del informe.");
            result.Report = output.ToString();
            return result;
        }

        private static void Require(bool value, string msg)
        { if (!value) throw new InvalidOperationException(msg); }

        public static string SelfTest()
        {
            string directory = Path.Combine(Path.GetTempPath(), "watchbridge-test-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(directory);
            try
            {
                string path = Path.Combine(directory, "test.dll");
                byte[] bytes = new byte[70];
                bytes[0] = 0x4D; bytes[1] = 0x5A; bytes[60] = 64;
                bytes[64] = 0x50; bytes[65] = 0x45; bytes[68] = 0x64; bytes[69] = 0x86;
                File.WriteAllBytes(path, bytes);
                Require(ImageArchitecture(path) == "x64", "x64");
                Require(!Trust.CheckApple(path).StartsWith("Apple:"), "unsigned sample");
                bytes[68] = 0x4C; bytes[69] = 0x01;
                File.WriteAllBytes(path, bytes); Require(ImageArchitecture(path) == "x86", "x86");
                bytes[68] = 0x64; bytes[69] = 0xAA;
                File.WriteAllBytes(path, bytes); Require(ImageArchitecture(path) == "ARM64", "arm64");
                bytes[60] = 255;
                File.WriteAllBytes(path, bytes); Require(ImageArchitecture(path) == "inválida", "bounds");
                File.WriteAllBytes(path, new byte[]{0,1,2}); Require(ImageArchitecture(path) == "inválida", "short");
                var scan = Scan();
                Require(scan.Report.Contains("CoreADI x64") && scan.Report.Contains("No se cargó ninguna DLL"), "report");
                Require(!scan.Report.Contains(Environment.UserName + "\\"), "privacy");
                return "8 comprobaciones automáticas superadas: PE x64/x86/ARM64, límites, truncamiento, firma inválida, informe y privacidad.";
            }
            finally { Directory.Delete(directory, true); }
        }
    }

    internal sealed class Dashboard : Form
    {
        private readonly Color bg = Color.FromArgb(15, 21, 31);
        private readonly Color surface = Color.FromArgb(25, 35, 49);
        private readonly Color accent = Color.FromArgb(67, 226, 188);
        private readonly Color fg = Color.FromArgb(239, 244, 250);
        private readonly Color muted = Color.FromArgb(162, 176, 195);
        private readonly Color warning = Color.FromArgb(255, 197, 107);
        private Label serviceValue, adiValue, proxyValue, status;
        private TextBox report;
        private Button scan, copy, uninstall;
        private ProgressBar progress;
        private bool scanning;

        public Dashboard()
        {
            Text = "WatchBridge Diagnostics";
            Icon = System.Drawing.Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            Font = new Font("Segoe UI", 10f);
            AutoScaleMode = AutoScaleMode.Dpi;
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(1000, 690);
            MinimumSize = new Size(760, 550);
            BackColor = bg;
            ForeColor = fg;

            var layout = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 4, Padding = new Padding(24), BackColor = bg };
            layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute,92));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute,112));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent,100));
            layout.RowStyles.Add(new RowStyle(SizeType.Absolute,60));
            Controls.Add(layout);

            var header = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2, RowCount = 2, BackColor = bg };
            header.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,75));
            header.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,25));
            header.RowStyles.Add(new RowStyle(SizeType.Absolute,43));
            header.RowStyles.Add(new RowStyle(SizeType.Percent,100));
            var title = LabelText("WatchBridge Diagnostics", 24, fg, true);
            title.Dock = DockStyle.Fill; title.TextAlign = ContentAlignment.MiddleLeft;
            header.Controls.Add(title, 0, 0);
            var edition = LabelText("AXIOMZERO  /  1.0", 10, accent, true);
            edition.TextAlign = ContentAlignment.MiddleRight; edition.Dock = DockStyle.Fill;
            header.Controls.Add(edition, 1, 0);
            var sub = LabelText("Diagnóstico local de Apple en Windows · sin iniciar sesión ni modificar dispositivos.", 10, muted, false);
            sub.Dock = DockStyle.Fill; sub.TextAlign = ContentAlignment.TopLeft;
            header.Controls.Add(sub, 0, 1); header.SetColumnSpan(sub, 2);
            layout.Controls.Add(header,0,0);

            var cards = new TableLayoutPanel { ColumnCount = 3, RowCount = 1, Dock = DockStyle.Fill, Margin = new Padding(0,0,0,12), BackColor = bg };
            for (int i = 0; i < 3; i++) cards.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,33.3333f));
            cards.RowStyles.Add(new RowStyle(SizeType.Percent,100));
            cards.Controls.Add(Card("COMUNICACIÓN USB","Pendiente",out serviceValue, new Padding(0,0,6,0)),0,0);
            cards.Controls.Add(Card("COREADI LOCAL","Pendiente",out adiValue, new Padding(6,0,6,0)),1,0);
            cards.Controls.Add(Card("PROXY","Pendiente",out proxyValue, new Padding(6,0,0,0)),2,0);
            layout.Controls.Add(cards,0,1);

            var details = new TableLayoutPanel { Dock=DockStyle.Fill, ColumnCount=1, RowCount=3, BackColor=surface, Padding=new Padding(14) };
            details.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100));
            details.RowStyles.Add(new RowStyle(SizeType.Absolute,34));
            details.RowStyles.Add(new RowStyle(SizeType.Percent,100));
            details.RowStyles.Add(new RowStyle(SizeType.Absolute,28));
            details.Controls.Add(LabelText("Informe de diagnóstico",13,fg,true),0,0);
            report = new TextBox { Multiline=true, ReadOnly=true, ScrollBars=ScrollBars.Both, WordWrap=false, Dock=DockStyle.Fill,
                BackColor=Color.FromArgb(12,18,27), ForeColor=fg, Font=new Font("Consolas",10f), BorderStyle=BorderStyle.FixedSingle,
                Text="Listo para revisar Windows.\r\n\r\nPulsa «Revisar Windows». No se leerán credenciales, sesiones ni datos personales." };
            details.Controls.Add(report,0,1);
            status = LabelText("Sin análisis realizado.", 9, muted, false);
            status.Dock=DockStyle.Fill; status.TextAlign=ContentAlignment.MiddleLeft;
            details.Controls.Add(status,0,2);
            layout.Controls.Add(details,0,2);

            var footer = new TableLayoutPanel { Dock=DockStyle.Fill, ColumnCount=4, RowCount=1, Padding=new Padding(0,10,0,0), BackColor=bg };
            footer.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,170));
            footer.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,158));
            footer.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,142));
            footer.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100));
            footer.RowStyles.Add(new RowStyle(SizeType.Percent,100));
            scan = ActionButton("Revisar Windows",accent,bg);
            copy = ActionButton("Copiar informe",surface,fg); copy.Enabled=false;
            uninstall = ActionButton("Desinstalar",surface,fg);
            progress = new ProgressBar { Dock=DockStyle.Fill, Style=ProgressBarStyle.Marquee, MarqueeAnimationSpeed=30, Visible=false, Margin=new Padding(12,18,0,18) };
            footer.Controls.Add(scan,0,0); footer.Controls.Add(copy,1,0); footer.Controls.Add(uninstall,2,0); footer.Controls.Add(progress,3,0);
            layout.Controls.Add(footer,0,3);
            scan.Click += async delegate { await RunScan(); };
            copy.Click += delegate
            {
                try { Clipboard.SetText(report.Text); status.Text="Informe copiado. Pégalo en el chat."; }
                catch { status.Text="Selecciona el texto y cópialo manualmente."; }
            };
            uninstall.Click += delegate
            {
                MessageBox.Show(this, "En Aplicaciones instaladas, busca WatchBridge Diagnostics y elige Desinstalar. Si utilizas la versión portable, solo tienes que cerrar y eliminar el EXE.", "Desinstalación", MessageBoxButtons.OK, MessageBoxIcon.Information);
                try { Process.Start(new ProcessStartInfo("ms-settings:appsfeatures") { UseShellExecute=true }); }
                catch { status.Text="Abre Configuración > Aplicaciones > Aplicaciones instaladas."; }
            };
        }

        private Label LabelText(string text, float size, Color color, bool bold)
        {
            return new Label { Text=text, Font=new Font("Segoe UI",size,bold?FontStyle.Bold:FontStyle.Regular), ForeColor=color, AutoEllipsis=true, Dock=DockStyle.Fill };
        }

        private Panel Card(string title, string initial, out Label value, Padding margin)
        {
            var panel = new Panel { Dock=DockStyle.Fill, BackColor=surface, Padding=new Padding(14), Margin=margin };
            var grid = new TableLayoutPanel { Dock=DockStyle.Fill, RowCount=2, ColumnCount=1, BackColor=surface };
            grid.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100));
            grid.RowStyles.Add(new RowStyle(SizeType.Absolute,26));
            grid.RowStyles.Add(new RowStyle(SizeType.Percent,100));
            var name=LabelText(title,9,muted,true); name.TextAlign=ContentAlignment.MiddleLeft;
            value=LabelText(initial,16,fg,true); value.TextAlign=ContentAlignment.MiddleLeft;
            grid.Controls.Add(name,0,0); grid.Controls.Add(value,0,1); panel.Controls.Add(grid);
            return panel;
        }

        private Button ActionButton(string text, Color back, Color front)
        {
            var button = new Button { Text=text, BackColor=back, ForeColor=front, FlatStyle=FlatStyle.Flat, Dock=DockStyle.Fill, Margin=new Padding(0,0,8,0), Font=new Font("Segoe UI",10f,FontStyle.Bold), Cursor=Cursors.Hand, UseVisualStyleBackColor=false };
            button.FlatAppearance.BorderSize=0;
            return button;
        }

        private async Task RunScan()
        {
            if(scanning) return;
            scanning=true; scan.Enabled=false; copy.Enabled=false; progress.Visible=true;
            status.Text="Comprobando componentes de Windows. No necesitas conectar el reloj.";
            report.Text="Diagnosticando…";
            try
            {
                var result = await Task.Run(() => Probe.Scan());
                if (IsDisposed) return;
                bool running = result.DeviceService == "Running";
                serviceValue.Text = running ? "Activo" : "Revisar";
                serviceValue.ForeColor = running ? accent : warning;
                adiValue.Text = result.SignedNativeCandidates > 0 ? result.SignedNativeCandidates+" verificado(s)" : "No verificado";
                adiValue.ForeColor = result.SignedNativeCandidates > 0 ? accent : warning;
                proxyValue.Text = result.Proxy ? "Detectado" : result.ProxyUnknown ? "Inconcluso" : "No detectado";
                proxyValue.ForeColor = result.Proxy || result.ProxyUnknown ? warning : accent;
                report.Text=result.Report;
                status.Text="Análisis terminado. Comparte solamente este informe.";
                copy.Enabled=true;
            }
            catch { if(!IsDisposed) { report.Text="No se pudo completar el diagnóstico. No se realizaron cambios."; status.Text="Puedes volver a intentarlo."; } }
            finally { if(!IsDisposed) { scanning=false; scan.Enabled=true; progress.Visible=false; } }
        }
    }
}