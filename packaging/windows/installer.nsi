; Kavora News — Windows installer (per-user, no admin rights needed)
;   makensis /DVERSION=2.0.0 /DBUILD_DIR=<flutter release dir> /DOUTFILE=<setup.exe> installer.nsi
; Command line:  /S silent · /P passive (progress only, used by the in-app updater)
;                /R relaunch the app when done · /UPDATE and /ARGS are accepted for
;                compatibility with the old (v1.x) updater.
Unicode true
ManifestDPIAware true
SetCompressor /SOLID lzma
RequestExecutionLevel user

!ifndef VERSION
  !define VERSION "0.0.0"
!endif
!define APP "Kavora News"
!define EXE "KavoraNews.exe"
!define ID "lk.kavoranews.app"
!define UNINST_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\${APP}"

Name "${APP}"
OutFile "${OUTFILE}"
InstallDir "$LOCALAPPDATA\${APP}"
BrandingText "Kavora News ${VERSION}"
VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "${APP}"
VIAddVersionKey "CompanyName" "Kavora News"
VIAddVersionKey "FileDescription" "${APP} Setup"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "ProductVersion" "${VERSION}"
VIAddVersionKey "LegalCopyright" "© Kavora News"

!include "MUI2.nsh"
!include "FileFunc.nsh"
!include "LogicLib.nsh"

!define MUI_ICON "..\..\windows\runner\resources\app_icon.ico"
!define MUI_UNICON "..\..\windows\runner\resources\app_icon.ico"
!define MUI_WELCOMEFINISHPAGE_BITMAP "welcome.bmp"
!define MUI_UNWELCOMEFINISHPAGE_BITMAP "welcome.bmp"
!define MUI_HEADERIMAGE
!define MUI_HEADERIMAGE_RIGHT
!define MUI_HEADERIMAGE_BITMAP "header.bmp"
!define MUI_ABORTWARNING

Var Passive
Var Relaunch

!define MUI_PAGE_CUSTOMFUNCTION_PRE SkipIfPassive
!define MUI_WELCOMEPAGE_TITLE "Welcome to Kavora News"
!define MUI_WELCOMEPAGE_TEXT "Sri Lanka's trusted news — in Sinhala and English.$\r$\n$\r$\nශ්‍රී ලංකාවේ විශ්වාසනීය පුවත්.$\r$\n$\r$\nClick Install to continue."
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!define MUI_PAGE_CUSTOMFUNCTION_PRE SkipIfPassive
!define MUI_FINISHPAGE_RUN "$INSTDIR\${EXE}"
!define MUI_FINISHPAGE_RUN_TEXT "Open Kavora News"
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "English"

Function .onInit
  ${GetParameters} $R0
  StrCpy $Passive 0
  StrCpy $Relaunch 0
  ClearErrors
  ${GetOptions} $R0 "/P" $R1
  ${IfNot} ${Errors}
    StrCpy $Passive 1
  ${EndIf}
  ClearErrors
  ${GetOptions} $R0 "/R" $R1
  ${IfNot} ${Errors}
    StrCpy $Relaunch 1
  ${EndIf}
  ${If} $Passive == 1
    SetAutoClose true
  ${EndIf}
FunctionEnd

Function SkipIfPassive
  ${If} $Passive == 1
    Abort
  ${EndIf}
FunctionEnd

; Removes a v1.x (Tauri) MSI installation, if there is one (needs one UAC prompt).
Function RemoveLegacyMsi
  SetRegView 64
  StrCpy $0 0
  loop:
    EnumRegKey $1 HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall" $0
    StrCmp $1 "" done
    IntOp $0 $0 + 1
    ReadRegStr $2 HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\$1" "DisplayName"
    ReadRegDWORD $3 HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\$1" "WindowsInstaller"
    ${If} $2 == "${APP}"
    ${AndIf} $3 == 1
      DetailPrint "Removing the previous version (MSI) …"
      ExecWait '"$SYSDIR\msiexec.exe" /x $1 /passive /norestart'
      Goto done
    ${EndIf}
    Goto loop
  done:
  SetRegView lastused
FunctionEnd

Section "Install"
  SetShellVarContext current
  DetailPrint "Closing Kavora News …"
  nsExec::Exec 'taskkill /F /IM "${EXE}"'
  nsExec::Exec 'taskkill /F /IM "kavora-news.exe"'
  Sleep 800

  SetOutPath "$INSTDIR"
  ; ---- v1.x (Tauri) leftovers ----
  ${If} ${FileExists} "$INSTDIR\kavora-news.exe"
    Delete "$INSTDIR\kavora-news.exe"
    RMDir /r "$LOCALAPPDATA\${ID}\EBWebView"
  ${EndIf}
  Call RemoveLegacyMsi
  ; Old Flutter files that are no longer part of the build.
  RMDir /r "$INSTDIR\data"

  File /r "${BUILD_DIR}\*.*"
  WriteUninstaller "$INSTDIR\uninstall.exe"

  ; ---- shortcuts (refresh existing ones so they point at the new exe) ----
  CreateShortCut "$SMPROGRAMS\${APP}.lnk" "$INSTDIR\${EXE}" "" "$INSTDIR\${EXE}" 0
  ${If} $Passive == 0
  ${OrIf} ${FileExists} "$DESKTOP\${APP}.lnk"
    CreateShortCut "$DESKTOP\${APP}.lnk" "$INSTDIR\${EXE}" "" "$INSTDIR\${EXE}" 0
  ${EndIf}

  ; ---- kavoranews:// links ----
  WriteRegStr HKCU "Software\Classes\kavoranews" "" "URL:Kavora News"
  WriteRegStr HKCU "Software\Classes\kavoranews" "URL Protocol" ""
  WriteRegStr HKCU "Software\Classes\kavoranews\DefaultIcon" "" "$INSTDIR\${EXE},0"
  WriteRegStr HKCU "Software\Classes\kavoranews\shell\open\command" "" '"$INSTDIR\${EXE}" "%1"'

  ; ---- Apps & features ----
  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  IntFmt $0 "0x%08X" $0
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayName" "${APP}"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${UNINST_KEY}" "Publisher" "Kavora News"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayIcon" "$INSTDIR\${EXE}"
  WriteRegStr HKCU "${UNINST_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINST_KEY}" "UninstallString" '"$INSTDIR\uninstall.exe"'
  WriteRegStr HKCU "${UNINST_KEY}" "QuietUninstallString" '"$INSTDIR\uninstall.exe" /S'
  WriteRegStr HKCU "${UNINST_KEY}" "URLInfoAbout" "https://kavoranewslk.github.io"
  WriteRegStr HKCU "${UNINST_KEY}" "HelpLink" "https://kavoranewslk.github.io/app.html"
  WriteRegDWORD HKCU "${UNINST_KEY}" "EstimatedSize" "$0"
  WriteRegDWORD HKCU "${UNINST_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINST_KEY}" "NoRepair" 1

  ${If} $Relaunch == 1
    Exec '"$INSTDIR\${EXE}"'
  ${EndIf}
SectionEnd

Section "Uninstall"
  SetShellVarContext current
  nsExec::Exec 'taskkill /F /IM "${EXE}"'
  Sleep 500
  Delete "$SMPROGRAMS\${APP}.lnk"
  Delete "$DESKTOP\${APP}.lnk"
  DeleteRegKey HKCU "Software\Classes\kavoranews"
  DeleteRegKey HKCU "${UNINST_KEY}"
  RMDir /r "$INSTDIR"
  ; App data (settings, saved stories, cache)
  RMDir /r "$APPDATA\Kavora News"
  RMDir /r "$LOCALAPPDATA\${ID}"
SectionEnd
