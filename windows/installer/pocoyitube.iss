; PocoyiTUBE Music — instalador Windows (Inno Setup 6, gratis).
;
; Compilar (lo hace CI en .github/workflows/build-windows.yml):
;   iscc /DAppVersion=1.0.1 windows\installer\pocoyitube.iss
; AppVersion es la versión de 3 partes de pubspec.yaml (sin el +build).
; SourceDir por defecto apunta a la salida Release de Flutter; CI lo
; pasa explícito. OutputDir por defecto: dist\ en la raíz del repo.
;
; Nombre de salida FIJO a propósito: pocoyitube-windows-setup.exe,
; igual que pocoyitube.apk en Android, para que la página de
; descargas use siempre el mismo link
; (.../releases/download/windows-prueba/pocoyitube-windows-setup.exe
; en prueba, y .../releases/latest/download/... cuando sea oficial)
; sin tocar el HTML en cada versión. CI además copia el instalador
; como pocoyitube-windows-v<versión>-setup.exe para quien quiera la
; versión en el nombre del archivo.
;
; Sin firma de código: no hay certificado pago. SmartScreen va a
; avisar "Windows protegió tu PC" la primera vez (Más información
; -> Ejecutar de todas formas). Eso se quita solo con un certificado
; OV/EV pago o con reputación acumulada de descargas; no hay
; alternativa gratis real.

#ifndef AppVersion
  #define AppVersion "1.0.1"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\dist"
#endif

#define MyAppName "PocoyiTUBE Music"
#define MyAppExeName "pocoyitube_music.exe"
#define MyAppPublisher "DJ Faraon"
#define MyAppURL "https://pocoyitube.vercel.app"
#define MyAppRepoURL "https://github.com/jannyfuentes60-netizen/PocoyiTUBE-Music"

[Setup]
; AppId FIJO para siempre: es lo que hace que una versión nueva se
; instale ENCIMA de la anterior (misma carpeta, mismo desinstalador)
; en vez de dejar dos instalaciones. NO cambiar nunca.
AppId={{185A2710-4C7F-4BBA-876F-B86A37497213}
AppName={#MyAppName}
AppVersion={#AppVersion}
AppVerName={#MyAppName} {#AppVersion}
VersionInfoVersion={#AppVersion}.0
VersionInfoProductName={#MyAppName}
VersionInfoCompany={#MyAppPublisher}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppRepoURL}
AppUpdatesURL={#MyAppRepoURL}/releases
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
DirExistsWarning=no
UsePreviousAppDir=yes
UsePreviousTasks=yes
UsePreviousLanguage=yes
; Program Files exige administrador. Si algún día se quiere instalar
; sin admin (por usuario), cambiar a PrivilegesRequired=lowest y
; {autopf} cae solo a %LocalAppData%\Programs.
PrivilegesRequired=admin
; Solo x64: el build de Flutter en CI es x64 (windows-latest).
; x64compatible pide Inno Setup 6.3+ (el del runner de GitHub lo es).
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; Flutter Windows pide Windows 10 o superior.
MinVersion=10.0
LicenseFile=..\..\LICENSE
OutputDir={#OutputDir}
OutputBaseFilename=pocoyitube-windows-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
; Al actualizar encima con la app abierta, Restart Manager la cierra
; para poder reemplazar el .exe y las DLL.
CloseApplications=yes
RestartApplications=no
; Sin SignTool: instalador sin firmar (ver nota de SmartScreen arriba).

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
; Todo el bundle Release de Flutter: el .exe, flutter_windows.dll,
; las DLL de plugins (incl. libmpv de media_kit) y data\
; (flutter_assets, icudtl.dat, app.so).
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
#ifdef BundleVCRedist
; Redistribuible VC++ x64 (CI lo descarga de Microsoft a redist\;
; no va en el repo). Solo se instala si el equipo no lo trae.
Source: "redist\vc_redist.x64.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall
#endif

[Icons]
Name: "{group}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{group}\{cm:UninstallProgram,{#MyAppName}}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
#ifdef BundleVCRedist
Filename: "{tmp}\vc_redist.x64.exe"; Parameters: "/install /quiet /norestart"; StatusMsg: "Instalando Microsoft Visual C++ Redistributable..."; Check: VCRedistNeedsInstall; Flags: waituntilterminated
#endif
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent

; Sin [UninstallDelete] de datos de usuario a propósito: desinstalar
; quita el programa de Program Files y deja intactos los datos en
; %AppData% (preferencias/biblioteca), como hacen los instaladores
; normales. Borrarlos sería decisión aparte.
;
; OJO: [Code] tiene que ser la ÚLTIMA sección y después de ella ya
; no van comentarios con ';' (eso solo vale fuera de [Code]; dentro
; manda Pascal Script, donde el comentario es '//'). Un ';' tras el
; #endif tronó ISCC 6.7.1: "Parsing [LangOptions]... 'BEGIN'
; expected" en la línea del comentario.
#ifdef BundleVCRedist
[Code]
function VCRedistNeedsInstall(): Boolean;
var
  Installed: Cardinal;
begin
  Result := not (
    RegQueryDWordValue(HKLM64,
      'SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64',
      'Installed', Installed) and (Installed = 1));
end;
#endif
