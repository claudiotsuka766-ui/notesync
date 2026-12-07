# Gera a pasta windows/ (se ainda não existir) e aplica os ajustes do NoteSync.
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')

flutter create --platforms=windows --org com.otsuka --project-name notesync . | Out-Null

$main = 'windows/runner/main.cpp'
(Get-Content $main -Raw) -replace 'L"notesync"', 'L"NoteSync"' | Set-Content $main -NoNewline
Select-String -Path $main -Pattern 'NoteSync'

$rc = 'windows/runner/Runner.rc'
if (Test-Path $rc) {
  (Get-Content $rc -Raw) -replace '"notesync"', '"NoteSync"' -replace '"notesync.exe"', '"notesync.exe"' | Set-Content $rc -NoNewline
}
