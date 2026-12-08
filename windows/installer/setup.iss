; 할일이많아 윈도우 설치 프로그램 (Inno Setup 6)
; CI에서: ISCC.exe /DAppVersion=1.0.N windows\installer\setup.iss
; 관리자 권한 없이 현재 사용자에게만 설치한다. 앱 안의 "업데이트"는 이 파일을 받아 조용히 다시 실행한다.

#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#define AppName "할일이많아"
#define ExeName "할일이많아.exe"
#define BuildDir "..\..\build\windows\x64\runner\Release"

[Setup]
AppId={{6C0B7B5E-5D0A-4E37-9C55-2B7E3D7F1A90}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher=JunRepos
AppPublisherURL=https://github.com/JunRepos/serial-todo
DefaultDirName={localappdata}\Programs\SerialTodo
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
DisableDirPage=auto
PrivilegesRequired=lowest
OutputDir=..\..
OutputBaseFilename=serial-todo-setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#ExeName}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=no

[Languages]
#if FileExists(AddBackslash(CompilerPath) + "Languages\Korean.isl")
Name: "ko"; MessagesFile: "compiler:Languages\Korean.isl"
#else
Name: "en"; MessagesFile: "compiler:Default.isl"
#endif

[Tasks]
Name: "autostart"; Description: "Windows를 시작할 때 자동으로 실행"; GroupDescription: "추가 설정:"

[Files]
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#ExeName}"

[Registry]
; 앱의 트레이 메뉴 "Windows 시작 시 실행"과 같은 값. 예전에 압축을 풀어 쓰던 폴더를 가리키고 있어도 새 위치로 바뀐다.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "SerialTodoDesk"; ValueData: """{app}\{#ExeName}"""; Tasks: autostart; Flags: uninsdeletevalue

[Run]
; 직접 설치했을 때: 마지막 화면에서 실행
Filename: "{app}\{#ExeName}"; Description: "{#AppName} 실행"; Flags: nowait postinstall skipifsilent
; 앱 안에서 업데이트했을 때(조용한 설치): 끝나면 바로 다시 실행
Filename: "{app}\{#ExeName}"; Flags: nowait; Check: WizardSilent

[UninstallRun]
Filename: "{sys}\taskkill.exe"; Parameters: "/F /IM ""{#ExeName}"""; Flags: runhidden; RunOnceId: "KillApp"

[Code]
// 실행 중이면 파일을 바꿀 수 없으므로 먼저 끈다. (할 일·메모는 적는 대로 저장되어 있다)
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ResultCode: Integer;
begin
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM "{#ExeName}"', '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Sleep(800);
  Result := '';
end;
