# BeyondRep brand mark

The BeyondRep mark is a runner going uphill: steady progress, not max effort. Chosen by the owner on 2026-12-07.

| File | Use |
| --- | --- |
| `beyondrep-icon.svg` | Master app icon: dark runner and path on a copper square. iOS, watchOS and Android round or squircle the corners themselves. |
| `beyondrep-icon-rounded.svg` | The icon with rounded corners, for documents such as the repository README. |
| `beyondrep-mark.svg` | The mark alone, copper on transparent, for light or dark surfaces outside an icon tile. |

Colours: copper `#E49160` tile, dark `#171513` runner. On light backgrounds the mark can also be drawn in `#171513`.

Where the icon lives:

- iPhone: `apps/mobile/ios/Runner/Assets.xcassets/AppIcon.appiconset/` (opaque PNGs, no alpha)
- Android phone and Wear OS: adaptive icon `drawable/ic_launcher_foreground.xml` (also the themed-icon monochrome layer) on `@color/ic_launcher_background`, plus legacy `mipmap-*/ic_launcher.png`
- Apple Watch: `apps/watch_os/Sources/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png` (opaque, extra padding for the circle mask)
- Wear OS complications: `drawable/ic_complication_logo.xml` (white, tinted by the face)
- Website: `apps/website/public/favicon.svg`, `apple-touch-icon.png`, `icon-512.png`

Keep the runner inside the central 60 % of any icon so circle masks do not cut it. Do not add outlines, gradients or a second accent colour.
