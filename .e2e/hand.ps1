# Mouse, keyboard and pictures of the screen, one command a line on stdin.
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class Hand {
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, uint x, uint y, uint d, UIntPtr e);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr FindWindow(string c, string t);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int w, int t, uint f);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
}
"@
[Hand]::SetProcessDPIAware() | Out-Null
$none = [UIntPtr]::Zero
while ($null -ne ($line = [Console]::In.ReadLine())) {
  $verb, $rest = $line -split ' ', 2
  $said = 'ok'
  try {
    switch ($verb) {
      'move' { $x, $y = $rest -split ' '; [Hand]::SetCursorPos([int]$x, [int]$y) | Out-Null; [Hand]::mouse_event(1, 0, 0, 0, $none) }
      'down' { [Hand]::mouse_event(2, 0, 0, 0, $none) }
      'up' { [Hand]::mouse_event(4, 0, 0, 0, $none) }
      'keys' { [System.Windows.Forms.SendKeys]::SendWait($rest) }
      'front' { $s = New-Object System.Text.StringBuilder 300; [Hand]::GetWindowText([Hand]::GetForegroundWindow(), $s, 300) | Out-Null; $said = "ok $s" }
      'place' {
        $t, $x, $y = $rest -split '\|'; $h = [Hand]::FindWindow($null, $t)
        if ($h -eq [IntPtr]::Zero) { $h = [Hand]::GetForegroundWindow() }
        [Hand]::SetWindowPos($h, [IntPtr]::Zero, [int]$x, [int]$y, 0, 0, 5) | Out-Null; $said = "ok $h"
      }
      'shot' {
        $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
        $m = New-Object System.Drawing.Bitmap $b.Width, $b.Height
        $g = [System.Drawing.Graphics]::FromImage($m); $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
        $m.Save($rest); $g.Dispose(); $m.Dispose(); $said = "ok $($b.Width)x$($b.Height)"
      }
    }
  } catch { $said = "error $_" }
  [Console]::Out.WriteLine($said); [Console]::Out.Flush()
}
