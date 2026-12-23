# Afinia Label on Mac · L801 Studio

[Project page](https://afinia-label-mac.pages.dev) · [Po polsku](docs/README.pl.md) · [First print](#first-print) · [Other Afinia printers](#other-afinia-printers)

I work on a Mac with Apple silicon. I kept a Windows laptop around for one reason — printing labels on an Afinia L801. I couldn't find a Mac driver for my setup, so I built a small application that sends PDF labels straight to the printer over Ethernet.

**L801 Studio** is a standalone macOS app with English and Polish controls. Open a PDF, check the preview and print. You can save the PDF with its print settings and pick it from your library next time. Printing happens inside the app. It doesn't add a printer to the macOS Print dialog.

![L801 Studio showing a single test label, color patches and a 50 mm ruler](docs/proof.png)

## What works today

- **Afinia L801 over Ethernet** on a trusted local network. Add more than one L801 by IPv4 address. The app checks the model and print engine ID before sending a job.
- **macOS 14 or later**. The build includes Apple silicon and Intel. Testing so far has been on Apple silicon.
- **PDF labels at 6 IPS**. Select a page, copies, roll width and length. Start with 100 × 150 mm or 110 × 365 mm, or save a custom size. The first number is the width across the roll.
- **Media and alignment**. Five profiles, borderless mode, horizontal and vertical offsets, form and cutter adjustments, Roll to Roll and Print and Present. The latter is limited to 203.2 mm in length.
- **Reusable work**. Save sizes, presets or labels with a local copy of the PDF. Preview changes automatically, print a one-copy test or export a PRN file.

This is an experimental, independent project. The original L801 has produced physical labels with this print engine. The public source build has been checked against the earlier implementation offline. Start with one label on your own printer.

## Build and open

Install Apple's Xcode Command Line Tools if needed with `xcode-select --install`. Then run these commands in Terminal on a Mac.

```sh
git clone https://github.com/bojar90/afinia-label-mac.git
cd afinia-label-mac
./Mac/build.sh
open "Mac/L801 Studio 0.7.app"
```

You can drag the built app to Applications. Building and running the offline tests require no vendor files, Windows PC, Python or external Swift packages. Printing and full preview require a one-time profile import.

## First print

1. Connect the L801 via Ethernet. Join the same network on your Mac. Find the printer's local IPv4 address and check that its status page opens in a browser.
2. Review [the profile requirements](#license-and-vendor-files). Get **L801 Driver & Firmware — All files v16.2.2** from [Afinia's support page](https://afinialabel.com/product-support/l801-support/). In Setup choose **Import ZIP or folder** and select your own download or extracted folder. Leave the Windows installer and firmware updater alone.
3. Enter the printer's IP address and click **Check**. Allow local network access if prompted. Verify the displayed ID, give the printer a name and choose **Add and select**.
4. Match the size and media profile to the loaded roll. New installations start with zero offsets. Choose **Test print** and confirm one copy. Check the edges, color and ruler before printing a batch.
5. Open a PDF sized to the label. For a landscape 365 × 110 mm design on a 110 mm roll, choose 110 × 365 mm. The app can rotate a matching page automatically.

![Setup with profile import and printer address field](docs/setup.png)

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Profile import fails | Select the complete 16.2.2 package. If the ZIP has a different layout, extract it and select the folder containing the profiles. |
| Check fails | Verify local network permission and the IP. Setup needs the L801's English HTTP status page. Print data uses TCP port 9100. Both connections are unencrypted. Keep them on a trusted LAN. |
| Page size mismatch | Check the PDF crop box and roll width. Export the page at the intended physical dimensions. |
| Photos show banding or a job is too complex | The encoder uses an indexed palette of up to 255 colors and limits the encoded raster to 11 MB. Flat colors and text work best. |
| A transmission stops | Check the printer before retrying. It may have received part or all of the job. |

## Other Afinia printers

**Only the original L801 is supported.** L801 Plus, L801 Pro, L701, L901 and other models are unverified. Sharing a Memjet print engine does not establish protocol compatibility. The app rejects other model names.

If you own another model, [open an issue](https://github.com/bojar90/afinia-label-mac/issues) with its exact model, firmware version, connection type and the label size you use. Please leave out serial numbers, engine IDs, IP addresses, customer artwork, print jobs and vendor files.

## Development

SwiftUI and AppKit handle the interface. Core Graphics and PDFKit render the selected PDF page locally. [Protocol.swift](Mac/src/Protocol.swift) builds the ZJS headers, [Engine.swift](Mac/src/Engine.swift) encodes the raster and [Printer.swift](Mac/src/Printer.swift) checks the device and handles network output.

- `./Mac/test.sh` runs offline with temporary PDFs, synthetic profile data and simulated printer status. It sends nothing to a printer.
- `./Mac/test.sh --ui` also opens the app in test mode and captures both languages in `tmp/ui/`.
- `./Mac/package.sh` after building creates a universal DMG and SHA-256 checksum in `output/`. The default local build uses an ad hoc signature and has no Apple notarization. See [Apple's guidance](https://support.apple.com/en-us/102445) for downloaded apps.

## License and vendor files

The code in this repository is available under the [MIT License](LICENSE). This project is independent of Afinia Label, Microboards and Memjet.

The repository contains no manufacturer installer, firmware, ICM profiles, captured print jobs or precomputed vendor tables. [Profiles.swift](Mac/src/Profiles.swift) reads five ICM files from your own package, converts the color and halftone tables into printer data and caches them locally. It leaves the original files unchanged. Profiles, saved labels and printer settings live under `~/Library/Application Support/L801 Studio/`.

The MIT license grants no rights to third-party files. Review the license included with your [Afinia download](https://afinialabel.com/product-support/l801-support/), especially sections 3 and 6 on use, copying, adaptation and distribution. Obtaining the package separately does not establish permission to process its contents. Use the import only where you have the right to do so. If unsure, ask the rights holder. Keep imported data and PRN files out of public issues and pull requests.
