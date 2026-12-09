# Print Studio Kalina (v.RG): setup for a new Mac

A small Mac app that replaces Photoshop's print dialog for the Epson SC-P900 and Stylus Photo R3000.
This is a fork of Noah Kalina's SC-P900 app (github.com/kalinaworld/Print-Studio).
It is source code, so you build it once on your own Mac. That takes a few minutes.

## Requirements
- macOS 13 or newer
- Xcode command line tools. Run `xcode-select --install` in Terminal if you don't have them.
- An Epson SC-P900 or Stylus Photo R3000 set up as a printer on your Mac, with Epson's own driver
- ICC profiles for your papers in `~/Library/ColorSync/Profiles` (the paper list is built from what is there)

## Build and install
    cd path/to/KalinaPrintStudio
    chmod +x build.sh
    ./build.sh --open

It installs to `~/Applications/Print Studio Kalina (v.RG).app`. Because you build it yourself, macOS won't block it.

## From Photoshop (optional)
File > Scripts > Browse... and pick `Photoshop/SendToPrintStudioKalinaRG.jsx`. It sends a flattened copy of the open
document to the app. You can also drag a TIFF/JPEG/PNG onto the app window.

## Things you will probably want to change
- Printer: the SC-P900 and R3000 are built in. Another printer needs a new entry in PrinterModels.swift.
- Defaults: sheet size, theme (red "Safelight") and the app name are the original author's choices.
- Papers: only profiles you actually have installed will show up.

## Easiest way: let Claude do it
Open this folder in Claude Code or Cowork and paste the prompt from `PROMPT-FOR-CLAUDE.txt`.

See README.md for what every control does.
