# Rawr

Rawr is a macOS photo editor for photographers working with film scans and digital RAW files. Connect processing steps to see how each one changes the image. Save the steps as a `.flow` document and reuse them on a folder of photos without changing the originals.

![A negative and its developed positive separated by the comparison slider](Screenshots/editor.png)

## Install

Rawr 1.0 requires **Apple silicon and macOS 15.4 or later**.

Download the latest `Rawr-<version>.dmg` from [GitHub Releases](https://github.com/runkaiz/rawr/releases) when available. Open the disk image, drag Rawr to Applications, then eject the image. Launch Rawr from Applications and confirm **Open** if macOS asks. Check Releases for updates.

## Develop a film negative

1. Create a document and choose **Film negative**.
2. Select a scan in **Image Input**. Leave some clear film border visible for metering.
3. Check the **Auto Crop** outline and adjust the frame if needed.
4. In **Negative Develop**, choose a film preset and adjust exposure and contrast while comparing the preview.
5. Save the `.flow` document and choose **File → Export…** for TIFF, PNG or JPEG.

![New document with Film negative and Digital RAW starter flows](Screenshots/new-document.png)

For a roll, connect **Folder Input** in place of **Image Input**. Use **Measure folder roll** in Negative Develop to share calibration across frames taken with the same setup. Review individual frames before choosing **File → Batch Export…**.

![A flow with Auto Crop and Dust Removal before Negative Develop, with a thumbnail at each step](Screenshots/graph.png)

## Inputs and limits

For scans, use a TIFF with an embedded color profile when possible. Rawr also reads common ImageIO formats such as PNG and JPEG, and camera RAW files including DNG, CR2, CR3, NEF, NRW, ARW, ORF, RW2, RAF, RAW, PEF and SRW. Camera support depends on the macOS decoder.

- [Negative Develop](docs/negative-develop.md) covers metering, presets and roll calibration. Full resolution is limited to 128 MP and 16,384 pixels per edge. Available memory can lower the RAW limit. Oversized RAW previews cannot be exported at full resolution.
- [Auto Crop](docs/auto-crop.md) expects one roughly centered exposure within ±8° and at least one pair of opposing edges. It cannot correct perspective, lens distortion or curved film. Obscured borders and strong scene lines can mislead detection. Below 55% confidence the full frame is kept, even with a locked roll size. A locked crop extending beyond the scan can fail. Check the outline before export.
- [Dust Removal](docs/dust-removal.md) explains optical cleanup, infrared scans and manual repairs.
- [Performance](docs/performance.md) describes Metal processing, memory use and benchmarks.

## Build from source

Install Xcode with the Metal toolchain. If `xcrun --find metal` fails, install the Metal Toolchain component in Xcode Settings. Set `DEVELOPER_DIR` to your Xcode installation so the shell uses the full developer tools.

```sh
git clone https://github.com/runkaiz/rawr.git
cd rawr
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun --find metal
xcodebuild -scheme Rawr -configuration Debug -derivedDataPath build CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= build
open build/Build/Products/Debug/Rawr.app
```

## License

Rawr is licensed under [MITNC-1.1](LICENSE) (MIT + No Capture). It is source-available and is not OSI open source.
