# A fresh Ubuntu with an ordinary user, ada.
$env:WSL_UTF8 = 1
wsl --install Ubuntu-24.04 --no-launch | Out-Null
"useradd -m -s /bin/bash ada; printf '[user]\ndefault=ada\n' >> /etc/wsl.conf" | wsl -d Ubuntu-24.04 -u root -- sh
wsl --terminate Ubuntu-24.04 | Out-Null
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Lxss\$((Get-ChildItem HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss | Select-Object -First 1).PSChildName)" /v RunOOBE /t REG_DWORD /d 0 /f | Out-Null
"id -un; cat /etc/wsl.conf; grep -i -e drvfs -e 9p /proc/mounts; command -v nc socat python3 node tmux" | wsl -d Ubuntu-24.04 -- sh
