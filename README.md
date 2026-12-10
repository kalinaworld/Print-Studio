# Print Studio Kalina (v.RG)

A small Mac app that replaces Photoshop's print dialog for the Epson SC-P900, SureColor P800 and Stylus Photo R3000 and R2000.
Only the controls you use: paper (profile + media type paired), sheet size, orientation,
fit in margins / full bleed / custom size, rendering intent, black point compensation, copies.

Fixed on purpose: SuperPhoto 5760 dpi (or Photo 1440), High Speed, driver color management Off.
The app does the color conversion itself (Little CMS), the same way Photoshop Manages Colors does.

## What this fork adds

This is a fork of Noah Kalina's [Print Studio](https://github.com/kalinaworld/Print-Studio), which is built
for the Epson SC-P900 only. It has its own name, Print Studio Kalina (v.RG), and keeps its settings, print history and Photoshop inbox
apart from the original's, so both apps can be installed on the same Mac. The fork adds:

- **More printers.** The Epson SureColor P800 and Stylus Photo R3000 and R2000 are supported alongside the SC-P900. The app asks which printer
  to use the first time it opens, and you can switch on the Printer tab or in Settings. Each printer keeps its
  own papers, print history and ink records. See "What is different on the R3000" below. Everything that differs
  between printers sits in one file (Sources/P900Print/PrinterModels.swift), so another Epson can be added there
  (see "Adding a printer" below).
- **Languages.** The app is translated into Spanish (Mexico), French and Simplified Chinese. It follows the
  Mac's language, or you can pick one in Settings. See "Languages" below.
- **Custom themes.** Four themes are built in (Control Room, Safelight, LED and Videodrome), and you can make your
  own in Settings. See "Settings and themes" below.
- **A print queue window.** It opens when you press Print and stays out of the way (it is not modal). Each job
  has a bar that sweeps while the job is busy and fills up when the driver reports progress, plus buttons to
  hold, release or cancel it. Open it any time with Cmd-J.
- **A Log tab** next to Print and Printer.
- **Fixes.** Each printer keeps its own paper pairings and hidden papers. Images with transparency print on
  white instead of black. Ink levels keep updating while a job sits in the queue (R3000). "Cancel all jobs" no
  longer lets a print that is still being prepared go out twice. Temporary print files are removed once macOS
  has them. Printer status is read correctly when the Mac is not set to English.

The SC-P900 settings are the original app's, unchanged, but this fork has only been run against an R3000.
The R2000 and P800 settings come from Epson's own drivers and have not been tried on a real R2000 or P800
yet, so check the first print (use Preview PDF and a small sheet).

On the P800 the app prints sheets only (no roll paper or front poster board). Fine art media types (Velvet,
UltraSmooth, Watercolor, Hot Press, Cold Press, Legacy Etching and Fibre, and the matte Exhibition canvases)
go through the front fine art feed, which takes 8 × 10 and larger. The canvas media types Canvas Satin,
Canvas Matte, Exhibition Canvas Gloss and Exhibition Canvas Satin cannot print borderless. Max Quality is
2880 dpi and High Quality is 1440 dpi.

## Install on a new Mac

There is no ready-made download. You build the app once on your own Mac, which takes a few minutes.

### What you need

- macOS 13 (Ventura) or newer.
- Apple's Command Line Tools. Run `xcode-select --install` in Terminal and follow the prompt. The full Xcode
  works too but is not needed.
- An Epson SC-P900, SureColor P800, Stylus Photo R3000 or Stylus Photo R2000 added with Epson's own driver (see below). No other printers are supported.
- ICC profiles for the papers you print on (see below). The paper list is built from the profiles it finds.
- Photoshop is optional.

### 1. Install the Epson driver and add the printer

1. Download and install your printer's driver for macOS from Epson's support site.
2. In System Settings > Printers & Scanners, add the printer. Under Use, pick Epson's driver ("EPSON SC-P900
   Series" or "EPSON SP R3000 Series"), not AirPrint. The app sends Epson's own print settings, and the AirPrint
   driver does not understand them.
3. The first time the app opens it lists the printers on this Mac and asks which one to use. If the same printer
   is set up twice (USB and network, say), each shows up on its own line. Change it later with Change printer…
   on the Printer tab or in Settings. Each printer keeps its own papers, print history and ink records.

### 2. Install paper profiles

The app looks for printer profiles in these folders:

- Epson's own papers, installed with the driver, in /Library/Printers/EPSON/InkjetPrinter2/ICCProfiles
  (EP2010HK2.profiles for the SC-P900, SPR3000_A.profiles for the R3000)
- /Library/ColorSync/Profiles
- ~/Library/ColorSync/Profiles

For third-party paper (Canson, Hahnemühle, Moab, Red River and so on), download the profile for your printer from the paper
maker's website and copy the .icc or .icm file into ~/Library/ColorSync/Profiles. Restart the app to see new papers.
Each paper is paired with an Epson media type automatically. Check the pairing with the Edit… button next to the
paper menu, where you can also hide papers you never use. With the R3000 chosen, profiles without "3000" in the
file name start hidden, because the ColorSync folders also hold profiles for other printers.

## What is different on the R3000

- The media type decides more than ink density. Each media type prints with one black ink (Matte Black or Photo
  Black), and the printer swaps and purges ink when that changes. The line under the paper menu shows which black
  a paper will use.
- Fine art media (Velvet Fine Art, UltraSmooth, Watercolor, Hot Press, Cold Press, Exhibition Canvas Matte) only
  feeds from the front fine art path. The app picks that path for you. It takes 8.5 × 11 and larger sheets only.
- Sheets: 4 × 6, 5 × 7, 8 × 10, 8.5 × 11, A4, 11 × 14, A3 and 13 × 19. No roll paper and no CD printing.
- Watercolor Paper and Presentation Paper Matte print at one resolution only, so Max and High Quality are the
  same for them.
- The P900's Black Enhance Overcoat, Gloss Smoothing, Finest Detail and Bottom Edge options do not exist on the
  R3000 and are gone.
- The pairings for third-party papers were carried over from the P900 version and have not been checked against
  each maker's R3000 instructions. Check them before a first print.

### 3. Build and install the app

Download the code (Code > Download ZIP on GitHub, then unzip it, or `git clone` it), open Terminal in that folder
and run:

    ./build.sh --open

If Terminal says "permission denied", run `chmod +x build.sh` first. The first build takes a minute or two.
The app is installed to ~/Applications/Print Studio Kalina (v.RG).app (the Applications folder inside your home folder)
and opens when the build finishes. Run the same command again after you download a newer version.

Because you built it on your own Mac, macOS does not show the "unidentified developer" warning.

### 4. Try it without paper

Open a photo with Cmd-O and press "Preview PDF". It shows exactly what would be sent to the printer, and nothing
is printed.

## Settings and themes

Settings (Cmd-,) has the theme the app opens with, the printer and the language. Four themes are built in: Control Room
(neutral dark, red accent), Safelight (darkroom red), LED (green) and Videodrome (amber). Auto uses Control Room
by day and Safelight from 6 pm to 6 am. New theme copies the current one so you can rename it and change its six
colors (accent, window, preview area, controls, tiles, lines). Text is always light, so keep the backgrounds dark. The palette button in the toolbar switches themes
quickly.

The Log tab, next to Print and Printer, lists everything the app has done this session (also Cmd-L).

## Print queue

Pressing Print opens the Print Queue window. It is a separate window, not a dialog, so you can leave it open and
keep working. Open it yourself with Cmd-J, View > Show Print Queue, or the list icon in the status pill at the top
right of the main window.

- While the app is still converting colors and handing the job to macOS, the print shows as "Preparing".
- Each job has a thumbnail, its title, a bar and a status line: state, paper, time in the queue and whatever the
  driver last said (for example "The printer is offline.").
- The bar sweeps while a job is printing. If the driver reports how far along the job is, it fills up and shows a
  percentage instead. It sits still and gray when the job is held or the printer is offline.
- Hold (pause) keeps a waiting job in the queue; release lets it print. A job that has already started can only
  be cancelled, because stopping it half way wastes the sheet.
- Cancel asks first and removes the job from the print history. Cancelling a job that is already going to the
  printer can leave a half-printed sheet or knock the printer offline, so the printer's own cancel button is safer.
- "Cancel all" appears when more than one job is waiting, and "Resume queue" when macOS has paused the queue
  (it does that after some printer errors).

The window shows the queue of the printer chosen in the app, not every printer on the Mac.

## Layout options

- Fit / Full bleed / Custom / Half sheet (top, bottom, left or right, leaves the other half free, 0.5 in gap)
- In Half sheet, the photo fills the half by default. Type W or H, or drag a corner, for an exact size; Fill half resets it
- Position buttons for Fit and Custom
- Crop marks (not available in Full bleed)

## Gamut warning and intent suggestion

- Under Color, "Show colors the paper can't print" paints the colors the chosen paper cannot reproduce magenta on the
  page preview, using the intent and black point setting you have selected. The line under the preview says how much
  of the photo that is.
- The app also checks every photo against the selected paper with Relative Colorimetric. When a lot of it is out of
  gamut it suggests Perceptual, but only if that paper's Perceptual table really renders those colors differently from
  Relative. If it doesn't, it says so instead of suggesting a switch that would change nothing. It also nudges you off
  Saturation and Absolute for photos, and off Perceptual when almost everything fits.
- The check runs on a reduced copy of the preview, so it is quick. It follows the Brightness slider.

## Brightness, contrast and saturation

Three sliders under Color, each -50 to +50, all applied to the print and the preview (and so to the soft proof).
Brightness lifts or darkens the midtones. Contrast adds (or removes) an S-curve. Brightness and contrast keep pure
black and white where they are, so nothing clips. Saturation scales color strength, +50 doubling it and -50 halving it.
They are saved with each print, so Print again restores them, and each photo starts at 0.

Under the gamut note, "Fit colors to paper" looks for the gentlest Saturation setting (never lower than -35) that
leaves 5% or less of the photo outside what the paper can print, then moves the slider there. It is a global change,
so for a photo with a few very vivid colors, easing just those in Photoshop will look better.

## Soft proof

Under Color, "Soft proof: show how it will print" shows the page preview as the chosen paper and intent will render
it. It runs the same photo-to-paper conversion the print uses, then shows those paper values on your screen, so it
follows the intent, black point compensation, brightness and paper you have selected.

"Simulate paper white and black" also keeps the paper's own white and black. Without it, paper white is shown as
screen white. With it, a matte paper looks flatter and slightly warmer, closer to the real print. A screen still can't
show everything about a print (surface, texture, light), so treat it as a guide and not a proof.

The gamut overlay works on top of the soft proof.

## Paper-free color check

    python3 check_color_pipeline.py

Pushes a patch chart through the same macOS print filters a real job uses, writes the result to a file instead of
the printer, and compares the colors. Uses no ink or paper. Report goes to color-check.txt.

## Test without wasting paper

"Preview PDF" renders exactly what would be sent and opens it in Preview. Nothing is printed.

## Version numbers

The About box shows "Version 0.2 (57)". The first number is the version, the one in parentheses is the build.

- Build: set by build.sh to the number of commits, so it goes up on its own with every change.
- Version: set by hand in Info.plist (`CFBundleShortVersionString`). Change it when you announce something new.

To put out a new version:

1. Change `CFBundleShortVersionString` in Info.plist (for example 0.1 to 0.2) and commit it to main.
2. On GitHub, open Releases > Draft a new release, create the tag `v0.2` on main, and write a few lines on
   what changed. People who fork or download the app can then tell which version they have.

## Languages

The app comes in English, Spanish (Mexico), French and Simplified Chinese. It uses the language your Mac is
set to. To pick a different one, open Settings (Cmd-,), choose it under Language and press Reopen now.

Paper names, Epson's media type names and sheet sizes stay in English, since that is how they appear on the
box and in the driver.

The translations are plain text files, one per language, in Localization/<language>.lproj/Localizable.strings.
Each line is "English text" = "translation";. To fix a wording, edit the line and run ./build.sh. To add a
language, copy one of the folders, rename it (for example de.lproj), translate the right-hand sides, and add
the language to CFBundleLocalizations in Info.plist and to the list in Sources/P900Print/Localization.swift.
After adding text to the app, run

    python3 check_translations.py

It lists any text a language is missing.

## Adding a printer

Every printer is one entry in Sources/P900Print/PrinterModels.swift: its media types and the driver codes for
them, sheet sizes, margins, inks and which driver options it takes. The codes come from the printer's own
Epson driver, so that driver has to be installed first (the full Epson driver, not AirPrint). Once it is, the
codes are in /Library/Printers/PPDs/Contents/Resources/ under the printer's name. The R2000 entry is the
shortest one to copy from. Add the new entry to the list named all and the printer shows up in the chooser.

## Files

- Localization: the translations, one folder per language
- check_translations.py: lists text that a translation is missing

- Sources/P900Print: the app (SwiftUI). PrinterModels.swift holds everything that differs between printers
- Sources/CLcms2: Little CMS (MIT license) plus a small shim
- EPSON_Stylus_Photo_R3000.ppd: reference dump from the installed Epson driver

## Support

Print Studio is free. If you enjoy it, consider collecting a print from [shop.noahkalina.com](https://shop.noahkalina.com).

## License

MIT, see [LICENSE](LICENSE). Little CMS in Sources/CLcms2 keeps its own MIT license (LICENSE-lcms2.txt), and
EPSON_Stylus_Photo_R3000.ppd is Epson's file, included for reference only.
