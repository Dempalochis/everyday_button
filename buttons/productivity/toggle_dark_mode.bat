@echo off
setlocal
title Dark / light mode
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s = Get-Content -LiteralPath '%~f0' -Raw; iex $s.Substring($s.LastIndexOf('#__PS__#') + 8)"
timeout /t 3 >nul
exit /b

#__PS__#
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }
$current = (Get-ItemProperty -Path $key -Name AppsUseLightTheme -ErrorAction SilentlyContinue).AppsUseLightTheme
$new = if ($current -eq 0) { 1 } else { 0 }
Set-ItemProperty -Path $key -Name AppsUseLightTheme -Value $new -Type DWord
Set-ItemProperty -Path $key -Name SystemUsesLightTheme -Value $new -Type DWord

# Tell open windows that the theme changed so they update right away.
Add-Type -Name N -Namespace W -MemberDefinition '[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);'
$r = [UIntPtr]::Zero
[void][W.N]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, 'ImmersiveColorSet', 2, 3000, [ref]$r)

if ($new -eq 0) { Write-Host 'Switched to DARK mode.' } else { Write-Host 'Switched to LIGHT mode.' }
