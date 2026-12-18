# Hello Sprint (Cinnamoroll Sky Café Run)

An ultra-lightweight (< 100 MB total bundle, data, and cache) portrait-mode Flutter endless runner for **iOS** and **Android**, featuring **Cinnamoroll**, **Pompompurin**, and **Pochacco** running through a pastel Sanrio Sky Café collecting treats and dodging 3D-shaded patisserie obstacles.

## Features
- **Playable 3D Sanrio Characters** (rendered natively on iOS via Apple **SceneKit Metal 3D** with cel-shaded studio lighting):
  - **Cinnamoroll** (`cinnamoroll.usdz`)
  - **Pompompurin** (`pompompurin.usdz`)
  - **Pochacco** (`pochacco.usdz`)
- **Live 3D Cheering Background Friends**: Tuxedo Sam, Pompompurin, Cinnamoroll, and Pochacco on floating pastel cloud pedestals flanking the sky bridge.
- **Collectible Treats & Power-Ups**: Cinnamon Rolls, Macarons, Strawberry Shortcakes, Boba Milk Tea, Purin Pudding, Golden Rolls, Treat Magnet, Cloud Shield, Cinnamon Dash, and 2× Sweet.
- **Forgiving Controls**: Swipe **Left/Right** to switch lanes, **Up** to jump over Strawberry Swiss Roll hurdles, and **Down** to slide under Café Cloud Arches.
- **Tiny Footprint**: < 25 MB release bundle on both iOS and Android, < 1 KB local JSON save, zero third-party packages, zero disk cache.

## Build & Run (`./build.sh`)

```bash
./build.sh test     # Static analysis + unit/widget tests
./build.sh ios      # Size-optimized iOS Release .app + < 100 MB audit
./build.sh android  # Size-optimized Android Release .apk + < 100 MB audit
./build.sh all      # Build & audit both iOS and Android
./build.sh run      # Build, sign, install, and launch directly on connected iPhone
./build.sh clean    # Clean build cache
```
