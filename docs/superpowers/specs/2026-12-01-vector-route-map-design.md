# Vector route map with pace colours: design

Date: 2026-12-01. Owner: Adi. Status: draft for owner approval.

## Intent

The route map on a finished outdoor activity (ADR-0018 stage 3) uses
OpenStreetMap's raster tiles. In light mode they look busy and dated. In dark
mode they are inverted and greyed by a colour matrix (`darkRouteTileMatrix`,
PR #135), which looks muddy. Adi wants a map that looks modern in both modes,
a route that says something about the run, a much smaller map credit
(the current pill hides part of the map and hurts readability), and the
ability to pinch, drag and zoom.

Decided with Adi on 2026-12-01, after comparing real renders in the shared
folder `vector-map/`:

- **Look:** the "Daylight" style (inspired by Apple Maps: warm land, soft green
  parks, blue water, white roads), with a matching dark version, and the route
  **coloured by pace** (concept 4 in
  `vector-map/concepts-v2/route-map-concepts.png`).
- **Interaction:** the card on the activity page stays still. **Tapping it
  opens a full-screen map** with pinch, drag, zoom and a re-centre button.
- **Credit:** keep the map credit very small.
- **Flat, not 3D.** 3D with `maplibre_gl` was shown and set aside (native view,
  about 4 to 5 MB extra download, scroll and test costs). A 3D full-screen view
  can be revisited later.

## Goals

1. Vector map tiles drawn in the app's own Daylight light and dark styles,
   replacing the raster tiles and the dark colour matrix.
2. The route line coloured by pace, relative to the run itself.
3. A small, unobtrusive credit that still meets the tile and data licences.
4. A full-screen route map with pinch, drag, double-tap zoom and re-centre.

## Non-goals

- 3D buildings, tilt, rotation (the map stays north-up).
- `maplibre_gl` or any native map SDK.
- Self-hosting the tiles. This is a later stage before public launch,
  through the same build-time defines (see "Tile source").
- A map while recording, route sharing, offline region downloads, points of
  interest, elevation.

## Anti-goals (a failure even if it works)

- A route point, pace or account detail leaving the phone. Tile, style and
  font requests may reveal only the map area shown, as today.
- An API key in the app or the repository (the repository is public).
- Showing missing pace as a colour, as zero, or as "slow".
- The activity page scrolling getting stuck on the map, or the map stuttering
  on low-end Android.
- Colour as the only way to read pace (accessibility).

## Approaches considered

**Map library**

1. **`flutter_map_vector_tiles` 2.12.0 on the existing `flutter_map` 8.3.2
   (chosen).** Pure Dart, no native code, about 1 MB. It renders MapLibre
   style JSON and keeps our route, marker, credit and widget-test setup.
   Risks: a young package with one maintainer, and Dart-side tile rendering
   cost on low-end Android.
2. `maplibre_gl` 0.27.1 (native MapLibre). It supports tilt and 3D and has
   the most mature renderer, but it uses a platform view (scroll and jank risk,
   no widget-test rendering), requires a rewrite and adds about 4.5 MB to the
   download on Android and 3 to 4 MB on iOS (measured). Set aside by Adi.
3. `vector_map_tiles`. Its stable version is stuck on `flutter_map` 7, and
   the 10.x betas need Flutter's main channel. Ruled out.

**Moving the map**

1. **Tap the still card to open a full-screen map (chosen by Adi).** No
   gesture conflict with page scrolling.
2. Two-finger gestures inside the card. Rejected: hard to discover, and the
   card is small.
3. A fully interactive card. Rejected: page scrolling gets stuck on the map.

**Tile source:** see below. The owner's pick is pending. This design assumes
OpenFreeMap now and self-hosting before launch.

## Design

### Tile source and style

- **Tiles:** OpenFreeMap's OpenMapTiles-schema vector tiles. The TileJSON is
  `https://tiles.openfreemap.org/planet`. There's no key and no registration,
  and commercial use is allowed. Fonts (glyph PBFs) come from
  `https://tiles.openfreemap.org/fonts/{fontstack}/{range}.pbf`, in Noto Sans
  Regular and Bold only.
- **Styles:** two style JSON files bundled as assets,
  `assets/map/route_light.json` and `assets/map/route_dark.json`, written for
  BeyondRep: no sprites, no points of interest, no city or country labels, only
  street, water, park and neighbourhood names. The palettes and layers are in
  the appendix. The prototype generator is in the shared project folder
  (`vector-map/concepts-v2/design_styles.py`, not in the repository). The
  builder ports it to `tool/map_styles.py` (or keeps the JSON hand-maintained,
  builder's call) and adds a Python test that the committed JSON matches the
  generator.
- **Defines:** the existing `MAP_TILE_URL_TEMPLATE` define is replaced by
  `MAP_VECTOR_TILEJSON_URL` and `MAP_GLYPHS_URL`, both defaulting to
  OpenFreeMap. `MAP_TILE_ATTRIBUTION` and `MAP_TILE_ATTRIBUTION_URL` stay. The
  bundled style's source and glyph URLs are swapped for the defines at load
  time. `resolveProvider` can replace the source but not `glyphs`, so the glyph
  URL is set by editing the style JSON before it is read (how the edited JSON
  reaches `StyleReader` is the builder's call). This lets a self-hosted PMTiles or TileJSON source on
  Cloudflare replace OpenFreeMap later without a code change.
- **Request identity:** tile, style and font requests send the User-Agent
  `BeyondRep (in.beyondrep.app)` if the package allows custom headers. It
  carries no version, device or account.
- **Cache:** the package's own disk cache (tiles, and the style and glyphs
  under `style/`), capped at 50 MB as today. The package has no public clear
  API, so the app passes its own `cachePath` (a folder in the OS cache
  directory) and account deletion (`account_local_cleanup.dart`, via a
  reworked `clearRouteMapTileCache`) deletes that whole folder, then makes sure
  the next map creates a fresh cache instance (no stale registered cache).
  Headers: `StyleReader.headers` and `NetworkVectorTileProvider.headers`
  exist; test that the User-Agent reaches tiles loaded via the TileJSON.

### Route card (activity detail page)

Same place and size as today: 220 dp, or 320 dp from the wide breakpoint, with
16 dp corners and the "Your route is kept only on this phone." line below it.

- Top-down, fitted to the route with the current padding, max zoom 17, and no
  gestures.
- The vector layer is drawn in the light or dark style to match the app theme.
  There is no colour filter. `darkRouteTileMatrix`, its tests and the ADR text
  about it are removed.
- **Route line:** gaps are never bridged, as today. `flutter_map` 8.3.2's
  `gradientColors` is a straight screen-space gradient, not one along the
  path, so the pace line is drawn as **short single-colour chunks** of about
  30 m within each segment. Adjacent chunks that fall in the same colour step
  are merged, and there are at most about 400 chunks per route (builder's call
  on the exact numbers, after a low-end Android check). The outline and glow
  are one polyline per segment underneath. The pace line is about 3.5 dp wide,
  with
  an outline about 6.5 dp wide, white in light mode and the canvas colour in
  dark mode. In dark mode a wider, 35% opacity lime line sits under it as a
  soft glow. If `flutter_map` can't blur it, a plain translucent line is enough.
- **Markers:** the start is a filled dot with a white ring, coloured by the
  pace colour at the start. The finish is a small chequered dot with a white
  ring. They replace the current dot and flag icon.
- **Credit:** one line of very small text, about 9 sp and capped so it never
  wraps past one line at 200% text size, muted colour, no background box, in
  the bottom-right corner, reading "© OpenMapTiles © OpenStreetMap" (licence
  check outcome below). It is wrapped in a
  48 dp tap target that opens a small credits sheet from the kit, which lists
  "OpenFreeMap", "© OpenMapTiles" and "© OpenStreetMap contributors", each
  linking to its page. **Licence check (builder, before merge):** confirm
  against the OSMF Attribution Guidelines and OpenFreeMap's terms that a
  visible short credit plus a tap-for-more sheet is acceptable. If it isn't,
  show the full "OpenFreeMap © OpenMapTiles © OpenStreetMap" line at the
  same small size, still with no box and on one line.
  **Outcome (2026-12-01, ADR-0020):** not acceptable. OpenFreeMap requires
  "© OpenMapTiles" and OpenStreetMap to stay visible, and the OSMF guidelines
  say the credit must not need an interaction to be seen. The default is
  "© OpenMapTiles © OpenStreetMap" (OpenFreeMap itself is optional and stays in
  the credits sheet), same tiny size, no box, one line, tap opens the sheet.
- **Pace legend:** a short line under the map in muted text, "Green is your
  faster pace, orange your slower", so colour isn't the only signal.
  Screen-reader label for the map: "Route map, coloured by pace. Tap to open
  the full map." It's shown only when pace colouring applies.
- **Tap:** opens the full-screen map. The whole card is one button for
  accessibility, with the credit as a separate small button.

### Pace colouring

A pure function in `lib/features/workouts/domain/` that takes the route
segments (`RouteFix` with `timeMs`) and returns, for each segment, a colour
stop list for `Polyline.gradientColors` / `colorsStop`.

- Pace for each chunk is the time divided by the distance over a window of
  about 100 m centred on the chunk, within its segment and never across a gap.
  A segment shorter than the window uses its own average. A segment with no
  usable time (under 2 fixes or no time passing) gets the neutral middle
  colour (lime).
- The scale is relative to the run itself. The 5th percentile of pace is
  "fast" and the 95th is "slow", and the colours run green `#3DDC84`, lime
  `#D6FF60`, amber `#FFC83D`, then orange `#FF8A3D`. All four are checked for
  contrast against both map styles.
- **No pace colouring** (a single accent line, light `#316946` and dark
  `#D6FF60`, as in concept 1) when the route is under 400 m, when timestamps
  are missing or not increasing, or when fast and slow are within about 3% of
  each other (an even pace looks like one colour anyway). In that case the
  legend is hidden.
- It applies to walks, runs, hikes and cycles alike. Faster means more
  distance per second in every kind, so the colours and the wording
  ("faster", "slower") work for cycling too, without min/km or km/h. Paused time doesn't count, because pauses are already
  gaps between segments.
- Pace is never written anywhere. It's computed for drawing only.

### Full-screen map

- Opened with the kit's `pushNsFullPage`, with a back button and the
  activity name as the title.
- The same layers as the card, filling the page, with safe areas respected.
- Gestures: drag, pinch zoom and double-tap zoom. No rotation. Zoom is clamped
  between 3 and 18, and tiles above the source's max zoom are overzoomed.
- A **re-centre** button (from the kit, extended first if needed) refits the
  route with the card's padding. It is visible only after the user has moved
  the map. Reduced motion means re-centring jumps instead of animating.
- The credit is the same tiny line and sheet. The pace legend shows as a small
  overlay at the bottom when pace colouring applies.
- Tablet and split screen: the same page. Keyboard: the map takes no focus,
  and the re-centre and back buttons are focusable.

### Offline and failure

- If tiles or fonts fail, or there's no network, the route draws on the
  plain style background and labels may be missing. Nothing throws, as today.
- The style is bundled, so the map never needs a style download.
- A route restored on a second phone still shows today's "No route on this
  phone" text. Nothing changes there.

### Privacy and documents

- OpenFreeMap replaces the OpenStreetMap Foundation as the tile host. It
  receives the IP address, the User-Agent and the tile coordinates. Update:
  - a **new ADR-0020** "Vector route map on OpenFreeMap", which covers the
    provider change, the bundled styles, the self-host path and the credit
    decision. ADR-0018 stage 3 links to it.
  - `docs/PRIVACY_POLICY_INPUTS.md`: the processor table, the location note
    and the App Store and Play answers. Recheck that "not collected" still
    holds, and that OpenFreeMap's privacy page says what it logs.
  - `apps/website/src/pages/privacy.astro`: the map paragraph, the third-party
    row, and the data location for OpenFreeMap.
  - `docs/RELEASE.md`: device checks under "Vector route map".
- No backend change, no migration, and no deploy order.

### Tests (test first)

- Pace colouring: unit tests for even pace (no gradient), a fast and slow
  split, gaps never bridged, missing and non-increasing timestamps,
  under 400 m, and a single fix.
- The card: light and dark styles chosen by theme, gaps never bridged,
  markers, the small credit and credits sheet, no gestures, the tap opens the
  full screen, the legend shows only with pace, the semantics label, and 200%
  text.
- The full screen: gestures on, re-centre appears after a move and refits,
  reduced motion, back.
- Tiles injected through the existing `routeMapTilesProvider` override, with
  null meaning no tiles in tests. Network is never touched in tests.
- Account cleanup deletes the vector tile cache.
- The existing guard tests (design kit, calm UI, wording) stay green.

## Constraints

- `flutter_map` 8.3.2 and Flutter 3.47.7 stay. The new dependency is
  `flutter_map_vector_tiles` pinned to exactly 2.12.0. Approving this design approves that
  dependency.
- Use only kit components. Extend the kit first if a credits sheet or
  re-centre button is missing.
- Respect light and dark, tablet, text scaling, reduced motion and low-end
  Android.

## Left to the builder

- Generator script or hand-maintained style JSON.
- How the defines replace the style's source and glyph URLs.
- The exact glow technique, within the look above.
- How to find and delete the package's cache.
- How to split the work into stages. A sensible split is: (1) vector tiles,
  styles, credit and cache, (2) pace colouring and legend, (3) the full-screen
  map.

## Open owner items

- Tile source pick (OpenFreeMap now and self-host later, self-host now, or
  keep raster). This design assumes the first.
- Before public launch: self-host the tiles (Cloudflare R2 plus PMTiles) or
  keep OpenFreeMap, and re-answer the store privacy questions.

## Appendix: Daylight palettes

Layers, from bottom to top: background; landuse (residential, commercial,
retail, industrial, school, university, hospital); landcover (grass, wood,
farmland, wetland); park; pitch, stadium and playground; water and waterway;
buildings (from zoom 14, fading in to 15); rail; roads by class: paths and
tracks, then service and minor, tertiary and secondary, primary and trunk,
and motorway. Each road class except paths has a casing under its fill,
with widths growing exponentially with zoom. On top are road names (from
zoom 14, along the line, Noto Sans Regular 11), water names (Regular 11),
park names (Bold 11) and neighbourhood names (Bold 10, uppercase, letter
spacing 0.18). Labels have a halo in the land colour.

| Key | Light | Dark |
| --- | --- | --- |
| land | #F5F4F0 | #11151B |
| urban landuse | #F0EEE9 | #13181E |
| park / grass | #D9ECCB | #132419 |
| wood / pitch | #CBE5BA | #16301F |
| water | #A8D4F2 | #0D2438 |
| building / edge | #E8E5DE / #DCD8CF | #1A2029 / #222A34 |
| rail | #D9D6CF | #232B34 |
| path | #FFFFFF | #2B3540 |
| minor / major road | #FFFFFF / #FFFFFF | #252D37 / #313B47 |
| motorway | #FFE6A6 | #5A4A2B |
| road casing | #E2DED5 | #11151B |
| major casing / motorway casing | #D8D1C1 / #EDC56A | #11151B / #11151B |
| road label / halo | #7C8188 / #F5F4F0 | #7D8893 / #11151B |
| water label | #4F86B0 | #4F84AD |
| park label | #4E7E3E | #5E9470 |
| place label | #9A9EA3 | #5B6672 |
