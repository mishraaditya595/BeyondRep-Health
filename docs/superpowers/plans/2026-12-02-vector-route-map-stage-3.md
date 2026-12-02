# Vector route map, stage 3: full-screen map — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Tapping the route card opens a full-screen map of the route that you can drag, pinch and double-tap to zoom, with a re-centre button that appears once you've moved the map.

**Architecture:** The map layers (vector tiles, glow, outline, pace or accent line, markers) move out of `ActivityRouteMap` into one shared `RouteMapView` widget with an `interactive` switch, so the card and the full page draw the same thing. The card stays still and becomes one button that pushes `RouteMapFullPage` with the kit's `pushNsFullPage`. The page owns a `MapController`, tracks "moved by a gesture", and shows a new kit `NsFloatingIconButton` to re-centre.

**Tech Stack:** Flutter 3.47.7, flutter_map 8.3.2, flutter_map_vector_tiles 2.12.0, Riverpod.

**Spec:** `docs/superpowers/specs/2026-12-01-vector-route-map-design.md` ("Route card" Tap bullet, "Full-screen map", "Tests"). Map decision: ADR-0021.

## Global Constraints

- Full page: pushed with `pushNsFullPage`; `AppBar` with `leading: NsBackButton()` and the session name as title; the map fills the body; overlays respect safe areas.
- Gestures on the full page: drag, pinch zoom, double-tap zoom (and scroll-wheel zoom); **no rotation**. `minZoom` 3, `maxZoom` 18. Initial camera = the card's fit (padding 28, max zoom 17).
- Re-centre: hidden until the map was moved by a gesture; tapping refits the route with the card's fit and hides the button again. It jumps (no animation) — see Rulings. Tooltip/semantics label: `Re-centre map`.
- Card: the whole card is one button that opens the full page; the credit stays a separate small button on top. Card semantics label with pace: `Route map, coloured by pace. Tap to open the full map.`; without pace: `Route map with start and finish marked. Tap to open the full map.` The card only becomes tappable when a `title` is given (keeps existing call sites and tests working).
- Full page map semantics label (no "tap" part): `Route map, coloured by pace` / `Route map with start and finish marked`.
- Credit on the full page: same tiny line and credits sheet as the card, bottom-right, above the safe area. Pace legend on the full page: the same text `Green is your faster pace, orange your slower`, as a small overlay at the bottom-left on a surface-coloured rounded backing, only when pace applies. On narrow screens the legend and credit must not overlap: stack the legend above the credit row.
- Keyboard: the map takes no focus; back and re-centre are focusable.
- Kit only. No literal colours or font sizes in `lib/features` (guard tests). New kit widget `NsFloatingIconButton` goes in `lib/core/design/` with its own test. Light, dark, tablet, 200% text, reduced motion, low-end Android.
- Nothing new leaves the phone; the full page uses the same tile source, cache and headers.

## Review Focus

1. Opening the full page while the style is still loading or offline — the route still shows on the land colour, no credit, gestures still work. Test in Task 2.
2. A single-point or very short route — the fit doesn't throw and re-centre works. Test in Task 2.
3. Back gesture / back button returns to the detail page with the card unchanged (still, not interactive). Test in Task 2.
4. 200% text on a 320 dp phone — legend and credit don't overlap or clip on the full page. Test in Task 2.
5. Rotation never happens (two-finger rotate does nothing) — check `InteractiveFlag.rotate` is absent. Test in Task 2.

---

### Task 1: Kit floating icon button

**Files:**
- Create: `apps/mobile/lib/core/design/floating_icon_button.dart`
- Create: `apps/mobile/test/core/design/floating_icon_button_test.dart`

**Interfaces:**
- Produces: `class NsFloatingIconButton extends StatelessWidget { const NsFloatingIconButton({required IconData icon, required String tooltip, required VoidCallback onPressed, super.key}); }` — a 48 dp square-ish button in the `NsBackButton` look (surface background, outline border, 16 radius, onSurface icon), with a `Tooltip` and button semantics labelled `tooltip`, focusable.

- [ ] **Step 1: Failing tests:** renders the icon; tap calls `onPressed`; `find.bySemanticsLabel(tooltip)` finds a button; size is at least 48×48; light and dark use `colorScheme.surface` background and `colorScheme.outline` border.
- [ ] **Step 2: Run** `flutter test test/core/design/floating_icon_button_test.dart` — fails (missing file).
- [ ] **Step 3: Implement** with `IconButton` + `IconButton.styleFrom` like `NsBackButton` (`page_header.dart`), `tooltip` set.
- [ ] **Step 4: Run** the test and `test/design_kit_guard_test.dart` — pass.
- [ ] **Step 5: Commit** `feat(kit): floating icon button`.

### Task 2: Shared map view, tappable card and full-screen page

**Files:**
- Modify: `apps/mobile/lib/features/progress/activity_route_map.dart` (extract `RouteMapView`; card gains `title` and tap)
- Create: `apps/mobile/lib/features/progress/route_map_full_page.dart`
- Modify: `apps/mobile/lib/features/progress/workout_history_detail_page.dart` (pass `title: session.name`)
- Test: `apps/mobile/test/progress/activity_route_map_test.dart`, new `apps/mobile/test/progress/route_map_full_page_test.dart`

**Interfaces:**
- Consumes: `NsFloatingIconButton` (Task 1), `RoutePace`/`routePaceColor` (stage 2), `routeMapTilesProvider`, `routeMapStyleProvider`.
- Produces:
  - `class RouteMapView extends ConsumerWidget { const RouteMapView({required List<List<RouteFix>> segments, RoutePace? pace, bool interactive = false, MapController? controller, VoidCallback? onMovedByGesture, super.key}); }` — the `FlutterMap` with background, vector layer, polylines and markers exactly as the card draws them today. Non-interactive: `InteractiveFlag.none`, keyboard off. Interactive: `InteractiveFlag.drag | pinchZoom | doubleTapZoom | scrollWheelZoom`, `minZoom: 3`, `maxZoom: 18`, keyboard off, and `onPositionChanged` calls `onMovedByGesture` when `hasGesture` is true. Always wrapped in `ExcludeFocus`.
  - `CameraFit routeMapFit(List<LatLng> points)` — the shared fit (padding 28, max zoom 17).
  - `ActivityRouteMap({..., String? title})` — when `title != null` the card is wrapped in a button (`Semantics(button: true, label: <card label>)` + `InkWell`, kit-friendly) that calls `pushNsFullPage(context, builder: (_) => RouteMapFullPage(title: title, segments: segments, pace: pace, openLink: openLink))`.
  - `class RouteMapFullPage extends ConsumerStatefulWidget { const RouteMapFullPage({required String title, required List<List<RouteFix>> segments, RoutePace? pace, RouteLinkOpener openLink = …, super.key}); }`
  - The credit button and credits sheet move into one shared private widget used by both card and page (no duplicated sheet code).

- [ ] **Step 1: Failing tests.**
  - Card (`activity_route_map_test.dart`): with `title` set, the card semantics label is the "Tap to open the full map." variant (pace and no-pace); tapping the card pushes a `RouteMapFullPage` whose `AppBar` shows the title; tapping the credit still opens the credits sheet and does **not** open the full page; without `title` the card is not a button (existing tests unchanged).
  - Full page (`route_map_full_page_test.dart`): the `FlutterMap` options have drag, pinch zoom and double-tap zoom flags and no rotate flag, `minZoom` 3 and `maxZoom` 18; re-centre button is absent at first; after a drag gesture (`tester.drag` on the map) it appears; tapping it refits (camera centre back within 1e-6 of the initial centre) and hides it; back button pops to the previous route; legend overlay shows only with pace; credit shows only with tiles and a style; with no style (null) the route and markers still draw; a one-fix route opens without throwing; at 320 dp width and 200% text, legend and credit rects don't overlap and stay inside the screen; the map semantics label has no "Tap" text; the back and re-centre buttons are focusable and the map is inside `ExcludeFocus`.
  - Detail page test (whichever existing test builds a GPS route detail): the card receives the session name as `title`.
- [ ] **Step 2: Run** `flutter test test/progress/` — fails.
- [ ] **Step 3: Implement.** Extract `RouteMapView` and `routeMapFit` from the card without changing what is drawn (stage 1 and 2 tests must stay green unchanged except where the card label now has the tap variant when `title` is set). Build `RouteMapFullPage`: `Scaffold(appBar: AppBar(leading: NsBackButton(), title: Text(title)), body: Stack([Positioned.fill(RouteMapView(interactive: true, controller: _controller, onMovedByGesture: () => setState(() => _moved = true))), SafeArea(overlays)]))`; re-centre top-right (`Icons.center_focus_strong` or `Icons.my_location_outlined`) calls `_controller.fitCamera(routeMapFit(points))` and clears `_moved`. Legend overlay bottom-left in a rounded `colorScheme.surface` box with the theme's muted `bodySmall`; credit bottom-right; in a `Column` so they stack when space is short.
- [ ] **Step 4: Run** `flutter test test/progress/` and the guard tests — pass.
- [ ] **Step 5: Commit** `feat(map): full-screen route map`.

### Task 3: Docs and verification

**Files:** `docs/RELEASE.md` (new "Vector route map, stage 3 (full-screen map, device checks, none run)": tap opens; drag, pinch, double-tap zoom; no rotation; zoom limits 3–18 and overzoom past the tile max looks acceptable; re-centre appears after moving and refits; back button and iOS edge swipe; offline and slow first open; credit and credits sheet; legend with pace; 200% text; dark mode; tablet and split screen; VoiceOver/TalkBack reads the card as a button), `docs/ROADMAP.md` (stage 3 implemented in source), spec untouched.

- [ ] **Step 1:** Update the docs.
- [ ] **Step 2:** In `apps/mobile`: `flutter pub get --enforce-lockfile`, `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test`; repo root `python3 -m unittest discover -s tool -p 'test_*.py'`.
- [ ] **Step 3:** Throwaway web build screenshots of the full page (light and dark, and after a zoom) to `/mnt/project-files/vector-map/stage-3/`. Not committed.
- [ ] **Step 4:** Commit `docs(map): full-screen map release checks`.

## Rulings in this plan

- Re-centre always jumps (spec: animate unless reduced motion). flutter_map 8.3.2 has no built-in animated camera move; a hand-rolled tween is extra code for a small polish. Cost if wrong: add an animated move later in one place.
- The card is tappable only when given a `title`, so the widget stays usable without navigation (tests, any future embed).
- Overzoom past the source's max zoom is left to `flutter_map_vector_tiles`' default behaviour and checked on a device.
