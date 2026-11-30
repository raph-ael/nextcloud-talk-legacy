; Additions to electron-builder's NSIS script (package.json: build.nsis.include).

; The updater keeps its files in %LOCALAPPDATA%\wolkenfunk-updater: the installer of the installed
; version (the base of the next partial download) and the last download. electron-builder's
; uninstaller does not know that folder, so it stayed behind for good, the size of the installer
; and more.
; Only a real uninstall removes it. An update and an install over an existing version run the old
; uninstaller as well, always with /KEEP_APP_DATA (installUtil.nsh, uninstallOldVersion): then the
; folder holds the very installer that is running (pending\) and what the next update builds on.
; The name is the updaterCacheDirName of app-update.yml (package name + "-updater"), the base is
; the one electron-updater takes: the user's LOCALAPPDATA, also for an install for all users.
!macro customUnInstall
  ClearErrors
  ${GetParameters} $R0
  ${GetOptions} $R0 "/KEEP_APP_DATA" $R1
  ${if} ${Errors}
    ${if} $installMode == "all"
      SetShellVarContext current
    ${endif}
    RMDir /r "$LOCALAPPDATA\wolkenfunk-updater"
    ${if} $installMode == "all"
      SetShellVarContext all
    ${endif}
  ${endif}
  ClearErrors
!macroend
