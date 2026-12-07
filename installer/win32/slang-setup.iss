; slang-setup.iss - SLang Windows installer (Inno Setup 6)
;
; Built by SlangAllInOne\scripts\build-installer.ps1, which injects:
;     /DMyVersion=x.y.z           product version (AppVersion + file version)
;     /DPayloadRoot=<abs dir>     pre-staged payload dir (package\win32-release
;                                 mirrored into dist\_installer-stage, with the
;                                 spm distribution zips / vsix\ stripped)
;     /DOutDir=<abs dir>          output dir (SlangAllInOne\dist)
;     /DBaseName=<file name>      output exe base name (no .exe)
;
; AppId below is the UPGRADE IDENTITY ANCHOR - fixed forever once shipped.
; Never regenerate it, or upgrades would install a second copy side by side.
;
; Design decisions (P8 Windows installer plan in doc\plans\, approved 2026-12-07):
;   D1 PerMachine   : {autopf}\SLang + HKLM system PATH + admin elevation
;   D2 SLANG_HOME   : also registered (removed on uninstall)
;   D3 package.zip  : physically stripped by build-installer.ps1 staging copy
;                     (no Inno exclude-pattern semantics to rely on)
;   D4 manual build : invoked by refresh-win32-release.ps1 (release-slang.ps1
;                     integration is a later step)
;
; Upgrade policy: [InstallDelete] wipes bin\lib\plugin\md first so an upgrade
; is a CLEAN replacement (slb/dll batch mismatch = access violations), while
; user-created data (modules\, spm.json, user projects) survives untouched.

#ifndef MyVersion
  ; Fallback so a bare ISCC compile (double-clicking this .iss in the Inno
  ; editor) still works: VersionInfoVersion only accepts plain numbers, so
  ; "-dev" suffixes are invalid there. The real version comes from
  ; build-installer.ps1's /DMyVersion define (read from csproj <Version>).
  #define MyVersion "0.0.0"
#endif
#ifndef PayloadRoot
  #define PayloadRoot "..\..\package\win32-release"
#endif
#ifndef OutDir
  #define OutDir "..\..\package\dist"
#endif
#ifndef BaseName
  #define BaseName "slang_setup_win-x64"
#endif

[Setup]
AppId={{8B7A3C5E-2D4F-4E1A-9C6B-7E5F1A2D3B4C}
AppName=SLang
AppVersion={#MyVersion}
AppVerName=SLang {#MyVersion}
AppPublisher=SLang Project
DefaultDirName={autopf}\SLang
PrivilegesRequired=admin
ArchitecturesInstallIn64BitMode=x64compatible
WizardStyle=modern
; Broadcast WM_SETTINGCHANGE("Environment") after install AND uninstall so
; new terminals pick up / drop the PATH + SLANG_HOME entries without reboot.
ChangesEnvironment=yes
Compression=lzma2/max
SolidCompression=yes
OutputDir={#OutDir}
OutputBaseFilename={#BaseName}
VersionInfoVersion={#MyVersion}
UninstallDisplayName=SLang
DisableProgramGroupPage=yes

[Files]
; The payload dir is the purified staging copy produced by build-installer.ps1:
; win32-release minus plugin\*\package.zip (spm registry distribution zips,
; ~137 MB dead weight) minus vsix\ (VSCode extension ships as its own asset).
Source: "{#PayloadRoot}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[InstallDelete]
; Clean-replace upgrade: the packaged trees are wiped before the new files
; land, so no stale dll/slb from a previous version can survive (SLang is very
; sensitive to C VM <-> lib\*.slb batch mismatches). modules\ (spm-installed
; user packages), spm.json and anything the user created are NOT touched.
Type: filesandordirs; Name: "{app}\bin"
Type: filesandordirs; Name: "{app}\lib"
Type: filesandordirs; Name: "{app}\plugin"
Type: filesandordirs; Name: "{app}\md"

[Icons]
Name: "{autoprograms}\SLang\SLang Command Prompt"; Filename: "{cmd}"; WorkingDir: "{app}"; Parameters: "/K slang -h"
Name: "{autoprograms}\SLang\SLang Documentation"; Filename: "{app}\md\INDEX.md"
Name: "{autoprograms}\SLang\Uninstall SLang"; Filename: "{uninstallexe}"

[Code]
const
  EnvironmentKey = 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment';

// Trim trailing backslashes so "C:\X\Y" and "C:\X\Y\" compare equal.
function TrimTrailingSlash(const S: string): string;
begin
  Result := S;
  while (Result <> '') and (Copy(Result, Length(Result), 1) = '\') do
    Delete(Result, Length(Result), 1);
end;

// Split "a;b;c" into a dynamic array (Inno built-in TArrayOfString type).
function SplitSemicolons(const S: string): TArrayOfString;
var
  Rest, Item: string;
  P: Integer;
begin
  SetLength(Result, 0);
  Rest := S;
  while Rest <> '' do
  begin
    P := Pos(';', Rest);
    if P = 0 then
    begin
      Item := Rest;
      Rest := '';
    end
    else
    begin
      Item := Copy(Rest, 1, P - 1);
      Delete(Rest, 1, P);
    end;
    SetLength(Result, GetArrayLength(Result) + 1);
    Result[GetArrayLength(Result) - 1] := Item;
  end;
end;

function SameDirEntry(const Entry, Dir: string): Boolean;
begin
  Result := (Lowercase(TrimTrailingSlash(Entry)) = Lowercase(TrimTrailingSlash(Dir)));
end;

// Install: append {app} to the SYSTEM Path (idempotent) and set SLANG_HOME.
procedure CurStepChanged(CurStep: TSetupStep);
var
  Paths, AppDir: string;
  Entries: TArrayOfString;
  I: Integer;
  Found: Boolean;
begin
  if CurStep <> ssPostInstall then
    exit;
  AppDir := ExpandConstant('{app}');
  if not RegQueryStringValue(HKEY_LOCAL_MACHINE, EnvironmentKey, 'Path', Paths) then
    Paths := '';
  Entries := SplitSemicolons(Paths);
  Found := False;
  for I := 0 to GetArrayLength(Entries) - 1 do
    if SameDirEntry(Entries[I], AppDir) then
      Found := True;
  if not Found then
  begin
    if Paths = '' then
      Paths := AppDir
    else
      Paths := Paths + ';' + AppDir;
    // System Path stays REG_EXPAND_SZ (write with RegWriteExpandStringValue).
    RegWriteExpandStringValue(HKEY_LOCAL_MACHINE, EnvironmentKey, 'Path', Paths);
  end;
  RegWriteStringValue(HKEY_LOCAL_MACHINE, EnvironmentKey, 'SLANG_HOME', AppDir);
end;

// Uninstall: remove exactly our Path entry (other user entries untouched)
// and delete SLANG_HOME. ChangesEnvironment=yes re-broadcasts afterwards.
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Paths, AppDir, NewPaths: string;
  Entries: TArrayOfString;
  I: Integer;
begin
  if CurUninstallStep <> usPostUninstall then
    exit;
  AppDir := ExpandConstant('{app}');
  if RegQueryStringValue(HKEY_LOCAL_MACHINE, EnvironmentKey, 'Path', Paths) then
  begin
    Entries := SplitSemicolons(Paths);
    NewPaths := '';
    for I := 0 to GetArrayLength(Entries) - 1 do
    begin
      if SameDirEntry(Entries[I], AppDir) then
        continue;
      if NewPaths <> '' then
        NewPaths := NewPaths + ';';
      NewPaths := NewPaths + Entries[I];
    end;
    RegWriteExpandStringValue(HKEY_LOCAL_MACHINE, EnvironmentKey, 'Path', NewPaths);
  end;
  RegDeleteValue(HKEY_LOCAL_MACHINE, EnvironmentKey, 'SLANG_HOME');
end;
