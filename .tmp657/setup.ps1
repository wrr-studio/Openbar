# A fresh Ubuntu with an ordinary user, ada.
$env:WSL_UTF8 = 1
wsl --install Ubuntu-24.04 --no-launch | Out-Null
wsl -d Ubuntu-24.04 -u root -- useradd -m -s /bin/bash ada
wsl -d Ubuntu-24.04 -u root -- sh -c 'echo [user] >> /etc/wsl.conf; echo default=ada >> /etc/wsl.conf'
wsl --terminate Ubuntu-24.04 | Out-Null
reg add "HKCU\Software\Microsoft\Windows\CurrentVersion\Lxss\$((Get-ChildItem HKCU:\Software\Microsoft\Windows\CurrentVersion\Lxss | Select-Object -First 1).PSChildName)" /v RunOOBE /t REG_DWORD /d 0 /f | Out-Null
"id -un; cat /etc/wsl.conf; grep -i -e drvfs -e 9p /proc/mounts; command -v nc socat python3 node tmux" | wsl -d Ubuntu-24.04 -- sh
