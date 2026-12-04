# EcoBot logo

The source is `ecobot_app/assets/images/ecobot_logo.svg`: a bin with a face, on a 108×108 grid
(the Android adaptive-icon canvas), with the mark inside the centre 66 units. The user chose it on
2026-12-04 from three options (see `docs/specs/ui/feature-retro-themes.md`, R2).

## Re-render the PNGs after editing the SVG

Run in PowerShell, from the repo root. Headless Edge renders the SVG; no extra tool is needed.

```powershell
$img  = "$PWD\ecobot_app\assets\images"
$edge = "C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"
# 1. Full icon (with the cream background).
& $edge --headless=new --disable-gpu --hide-scrollbars --window-size=1024,1024 `
  "--screenshot=$img\ecobot_icon.png" "file:///$($img -replace '\\','/')/ecobot_logo.svg"
# 2. Adaptive-icon foreground: the same SVG without its background rect, on transparent.
(Get-Content "$img\ecobot_logo.svg") | Where-Object { $_ -notmatch 'rect width="108"' } |
  Set-Content "$env:TEMP\logo_fg.svg"
& $edge --headless=new --disable-gpu --hide-scrollbars --window-size=1024,1024 `
  --default-background-color=00000000 `
  "--screenshot=$img\ecobot_icon_foreground.png" "file:///$($env:TEMP -replace '\\','/')/logo_fg.svg"
# 3. Regenerate the Android launcher icons.
cd ecobot_app; dart run flutter_launcher_icons
```
