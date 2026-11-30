# Ghost Logo Extraction - Manual Steps Required

The automated logo extraction script was created but could not be verified. Please follow these manual steps to extract the ghost from the current logo:

## Manual Extraction Steps

1. **Open the current logo** in an image editor (GIMP, Photoshop, Figma, or similar):
   - File location: `assets/images/ghostech_logo.png`

2. **Select the ghost** (light blue gradient character):
   - Use the Magic Wand tool to select the ghost
   - Or use the Lasso tool to manually select around the ghost
   - Make sure to select only the ghost, not the black rounded square background

3. **Remove the background**:
   - Delete or hide the black rounded square background layer
   - Ensure the background is fully transparent (not white)

4. **Crop and center**:
   - Crop the image to just the ghost with a small padding around it
   - Center the ghost in a square canvas (e.g., 512x512 pixels)
   - The ghost should be centered with transparent pixels filling the rest

5. **Export the transparent ghost**:
   - Export as PNG with transparency enabled
   - Recommended size: 512x512 or larger (square aspect ratio required)
   - Save to: `assets/images/logo_transparent.png`

6. **Generate launcher icons**:
   ```bash
   cd /home/kpojk/Masaüstü/GHOST-CHAT-main/ghost_chat
   flutter pub get
   flutter pub run flutter_launcher_icons
   ```

## Requirements

- The final `logo_transparent.png` must:
  - Be a transparent PNG (32-bit RGBA)
  - Have only the ghost visible (light blue/cyan gradient character)
  - Have a transparent background (no black, no white)
  - Be square aspect ratio (width == height)
  - Be at least 300x300 pixels (512x512 recommended)

## Automated Script (Alternative)

If you prefer to try the automated extraction:

```bash
dart run tools/extract_logo.dart
```

This script attempts to:
- Detect the ghost region by finding non-black pixels
- Crop to that region with padding
- Make black pixels transparent
- Center on a square transparent canvas
- Save as `assets/images/logo_transparent.png`

## After Extraction

Once `logo_transparent.png` is created, the flutter_launcher_icons package will automatically generate:
- Android launcher icons for all densities (hdpi, mdpi, xhdpi, xxhdpi, xxxhdpi)
- Adaptive icon foreground and background resources
- The ghost will appear on a black background (#000000) on Android launchers

## User Note

As you stated: "sadece ortasındaki logo kısmı etrafı yok artık logomuz bu" - the new logo should be only the middle ghost part with no surrounding elements.
