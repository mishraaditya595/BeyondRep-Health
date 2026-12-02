# Vector route map, stage 2: pace colours and legend — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Colour the route line on the activity route card by pace (green faster, orange slower, relative to the run itself), with a text legend, and fall back to today's single accent line when pace can't be shown honestly.

**Architecture:** A pure function in `lib/features/workouts/domain/route_pace.dart` cuts each stored segment into ~30 m chunks and gives each chunk a pace position `t` (0 = fast, 1 = slow) from a ~100 m window, or returns null when pace colouring doesn't apply. `activityRouteProvider` computes it once with the splits. `ActivityRouteMap` draws one single-colour polyline per merged chunk on top of the existing per-segment outline and glow, colours the start marker, and shows the legend and pace semantics label only when pace applies.

**Tech Stack:** Flutter 3.47.7, flutter_map 8.3.2, flutter_map_vector_tiles 2.12.0, Riverpod.

**Spec:** `docs/superpowers/specs/2026-12-01-vector-route-map-design.md` (sections "Route card", "Pace colouring", "Tests"). Map decision: ADR-0021.

## Global Constraints

- Pace colours, in order fast to slow: green `#3DDC84`, lime `#D6FF60`, amber `#FFC83D`, orange `#FF8A3D` (same in light and dark, as in the approved concept 4). Neutral (no usable time in a segment): lime `#D6FF60`.
- No pace colouring (single accent line, light `#316946`, dark `#D6FF60`, legend hidden) when: total route distance < 400 m; any segment's timestamps decrease, or no time passes on the whole route; or slow and fast (95th and 5th percentile of chunk pace) are within 3% of each other.
- Chunks are about 30 m within a segment, never across a gap; at most 400 chunks per route (raise the chunk length to `total / 400` when needed). Adjacent chunks in the same colour step merge. Use 12 colour steps.
- Pace window about 100 m centred on the chunk, clipped to its segment; a segment shorter than 100 m uses its own average. Step time is capped at `distance / tuning.autoPauseBelowMps`, as `routeSplits` does, so an auto-pause stop doesn't read as slow.
- Legend text, verbatim: `Green is your faster pace, orange your slower`. Muted text under the map. Only when pace applies.
- Map semantics label with pace, verbatim: `Route map, coloured by pace`. Without pace it stays `Route map with start and finish marked`. (Stage 3 adds "Tap to open the full map.")
- Line widths stay: outline 6.5, core 3.5, dark glow 14 at 35% lime. Outline and glow stay one polyline per segment under the chunks.
- Start marker fill = colour of the first chunk when pace applies, else the accent. Finish marker unchanged.
- Pace is never stored, logged or sent anywhere. It applies to walk, run, hike and cycle alike; wording is "faster/slower" only, never min/km or km/h.
- Kit only, light and dark, 200% text, reduced motion, low-end Android. No new dependency.
- No literal colours or font sizes in `lib/features` (guard tests from #143): the four pace colours go in `BeyondRepPalette` (`lib/core/design/`) next to the route map colours moved there by the card refresh stage 2 PR, and the legend uses a kit text style. Start this plan only after that PR merges, from the latest main.

## Review Focus

1. A GPS jump inside a segment (one huge step in little time) — expect no crash and no NaN/infinite pace; the percentile clamp keeps the rest of the line meaningful. Test in Task 1.
2. Two fixes at the same position (zero-distance steps) — skipped, as `routeSplits` does, never divide by zero. Test in Task 1.
3. A very long route (e.g. 50 km) — at most 400 chunks after merging, so low-end Android draws a bounded number of polylines. Test in Task 1.
4. A route where only one segment has usable time and others have one fix — the single-fix segments get no chunk lines (still drawn by the outline layer) and don't break the percentile. Test in Task 1.
5. The legend at 200% text on a 320 dp phone — wraps to two lines without clipping. Test in Task 2.

---

### Task 1: Pace chunks (domain)

**Files:**
- Create: `apps/mobile/lib/features/workouts/domain/route_pace.dart`
- Create: `apps/mobile/test/workouts/route_pace_test.dart`

**Interfaces:**
- Consumes: `RouteFix`, `RouteTuning`, `haversineMeters` from `route_tracking.dart`.
- Produces:
  - `class PaceChunk { const PaceChunk({required this.points, required this.t}); final List<RouteFix> points; final double? t; }` — `points` has at least 2 entries (boundary points interpolated, so consecutive chunks of a segment share their end point); `t` is 0..1 snapped to one of 12 steps (`step / 11`), or null for neutral.
  - `RoutePace? routePace(List<List<RouteFix>> segments, RouteTuning tuning)` — null means no pace colouring. `class RoutePace { const RoutePace(this.chunks); final List<PaceChunk> chunks; }` in route order.

- [ ] **Step 1: Write the failing tests** in `route_pace_test.dart`, building straight-line synthetic routes (fix every 10 m along a meridian) with a helper `seg(List<double> metresPerSecond)`. Tests and assertions:
  - `even pace gives no colouring`: 2 km at a constant 3 m/s → `routePace(...)` is null.
  - `fast then slow splits green to orange`: 1 km at 4 m/s then 1 km at 2 m/s → not null; first chunk `t == 0`, last chunk `t == 1`; `t` never decreases from the first chunk to the last.
  - `under 400 m gives no colouring`: 390 m with a fast/slow split → null.
  - `decreasing timestamps give no colouring`: a segment where one fix's `timeMs` is lower than the previous → null.
  - `no time passing gives no colouring`: every fix has the same `timeMs` → null.
  - `gaps are never bridged`: two segments → every chunk's points all come from one segment's span (no chunk contains points from both; check by latitude ranges), and the first point of segment 2's first chunk equals segment 2's first fix.
  - `single-fix segment adds no chunk`: segments `[fast/slow 1 km], [one fix]` → not null, no chunk has fewer than 2 points.
  - `short segment uses its own average`: a 60 m segment between two long ones → all its chunks share one `t`.
  - `zero-distance steps are skipped`: duplicate fixes in a run → result not null, all `t` finite.
  - `GPS jump stays finite`: one 500 m step in 1 s in the middle of a 2 km fast/slow route → not null, every `t` is null or within 0..1.
  - `auto-pause stop is not slow`: a fast route with one 10-minute same-place pause inside a segment (fixes 0 m apart over 10 min) → the chunks around it keep `t == 0` (time capped by `autoPauseBelowMps`).
  - `long route is capped at 400 chunks`: 50 km with alternating 4 and 2 m/s every 500 m → `chunks.length <= 400`.
  - `neighbouring chunks in one step merge`: in the fast/slow route no two adjacent chunks of the same segment have equal `t`.
  Use `RouteTuning.forKind(ActivityKind.run)`.
- [ ] **Step 2: Run** `flutter test test/workouts/route_pace_test.dart` — expected: fails to compile (`route_pace.dart` missing).
- [ ] **Step 3: Implement** `routePace` in `route_pace.dart`. Per segment: cumulative distance and capped cumulative moving time per fix (skip zero-distance steps); cut at every `chunkMeters` (30, or `total / 400` if larger) with linear interpolation of position for boundary points; chunk pace = Δtime/Δdistance over the window `[centre − 50, centre + 50]` clipped to the segment (time interpolated at the window ends), or the segment average if the segment is under 100 m; a segment with under 2 fixes adds nothing, one with no moving time gives `t: null`. Across the route take the 5th and 95th percentile of chunk paces (nearest-rank over non-null paces); return null under the Global Constraints rules; else `t = ((pace − p5) / (p95 − p5)).clamp(0, 1)` snapped to 12 steps; then merge adjacent chunks in one segment with equal `t`.
- [ ] **Step 4: Run** `flutter test test/workouts/route_pace_test.dart` — expected: all pass.
- [ ] **Step 5: Commit** `feat(map): pace chunks for the route line`.

### Task 2: Pace line, start marker, legend and label on the card

**Files:**
- Modify: `apps/mobile/lib/features/progress/activity_route_state.dart` (add `pace` to `ActivityRouteView`, computed in `activityRouteProvider` with `RouteTuning.forKind(args.kind)`)
- Modify: `apps/mobile/lib/core/design/` palette file holding `BeyondRepPalette` (four pace colours)
- Modify: `apps/mobile/lib/features/progress/activity_route_map.dart`
- Modify: `apps/mobile/lib/features/progress/workout_history_detail_page.dart` (pass `pace: route.pace`)
- Test: `apps/mobile/test/progress/activity_route_map_test.dart`, and the existing `activity_route_state` test if there is one (else add a case to the detail page test that already builds a route)

**Interfaces:**
- Consumes: `RoutePace`, `PaceChunk` from Task 1.
- Produces: `ActivityRouteMap({required segments, RoutePace? pace, double height = 220, ...})`; `Color routePaceColor(double? t)` (top-level in `activity_route_map.dart`): null → lime; else linear blend across the four pace colours read from `BeyondRepPalette` (add `paceFast`, `paceSteady`, `paceEasy`, `paceSlow` there first, with the Global Constraints values) at 0, 1/3, 2/3, 1.

- [ ] **Step 1: Write the failing widget tests** in `activity_route_map_test.dart` (reuse `_app`; build a `RoutePace` by hand from `_segments`):
  - `pace draws one line per chunk in its colour`: with a 2-chunk pace (`t` 0 and 1) the `PolylineLayer` holds, after the per-segment outline (and glow in dark), polylines whose colours are `Color(0xFF3DDC84)` and `Color(0xFFFF8A3D)`, each with `strokeWidth` 3.5; no polyline uses the accent `#316946`.
  - `pace colours the start marker`: start marker fill is `routePaceColor(firstChunk.t)`.
  - `no pace keeps the accent line and hides the legend`: `pace: null` → core lines use `#316946` (light) / `#D6FF60` (dark) and `find.text('Green is your faster pace, orange your slower')` finds nothing.
  - `legend shows with pace`: finds the legend text once, below the map.
  - `semantics label follows pace`: with pace → `find.bySemanticsLabel('Route map, coloured by pace')`; without → `'Route map with start and finish marked'`.
  - `legend wraps at 200% on a narrow phone`: width 320, text scale 2 → no overflow exception, legend `RenderParagraph.didExceedMaxLines` false.
  - `routePaceColor ends and neutral`: `routePaceColor(0) == Color(0xFF3DDC84)`, `routePaceColor(1) == Color(0xFFFF8A3D)`, `routePaceColor(null) == Color(0xFFD6FF60)`.
  - Provider: `activityRouteProvider` gives `pace` non-null for a fast/slow stored route and null for an even one.
- [ ] **Step 2: Run** `flutter test test/progress/activity_route_map_test.dart` — expected: fail (no `pace` parameter).
- [ ] **Step 3: Implement.** In `ActivityRouteMap.build`, keep the per-segment glow and outline polylines; when `pace != null` replace the per-segment core polylines with one `Polyline(points: chunk points as LatLng, color: routePaceColor(chunk.t), strokeWidth: 3.5)` per chunk; the start marker fill uses `routePaceColor(pace.chunks.first.t)`. Wrap the existing card and, when `pace != null`, a 6 dp gap plus the legend `Text` (the kit's muted small text style, as the detail page's muted lines use after the card refresh) in a `Column(crossAxisAlignment: start)`; `height` still sizes only the map. Switch the map's `Semantics` label by `pace`. Pass `pace: route.pace` from the detail page.
- [ ] **Step 4: Run** `flutter test test/progress/` — expected: all pass, including the stage 1 tests unchanged.
- [ ] **Step 5: Commit** `feat(map): colour the route by pace with a legend`.

### Task 3: Docs and verification

**Files:**
- Modify: `docs/RELEASE.md` (new section "Vector route map, stage 2 (pace colours, device checks, none run)": even-pace walk shows one accent line and no legend; interval run shows green and orange; a paused-and-resumed run has no line across the gap; a cycle ride colours too; 200% text legend; dark glow; low-end Android scroll of the detail page stays smooth on a 20 km route; colours readable on both styles)
- Modify: `docs/ROADMAP.md` (pace colours implemented in source, not released)
- Modify: `docs/HEALTH_DATA.md` route view paragraph (pace computed on the phone for drawing only, never stored or sent)

- [ ] **Step 1:** Update the three docs as above.
- [ ] **Step 2:** In `apps/mobile`: `flutter pub get --enforce-lockfile`, `dart format --output=none --set-exit-if-changed lib test`, `flutter analyze`, `flutter test` — all green. From the repo root: `python3 -m unittest discover -s tool -p 'test_*.py'`.
- [ ] **Step 3:** Throwaway visual check (not committed): a web build of `ActivityRouteMap` on a synthetic Cubbon Park interval run, light and dark, saved to `/mnt/project-files/vector-map/stage-2/`. Check every pace colour stays readable against both styles with its outline; record the result in the PR.
- [ ] **Step 4:** Commit `docs(map): pace colours release checks`. Record not-run checks (device, low-end Android, iOS, APK if no SDK) for the PR.

## Rulings in this plan

- Chunks, not `gradientColors`: flutter_map 8.3.2 gradients are screen-space (spec "Route card").
- 12 colour steps for merging: enough for a smooth look, few enough that merging cuts the polyline count. Cost if wrong: one constant.
- `pace` computed in `activityRouteProvider` next to the splits, so it runs once per route, not per build.
- Contrast "checked against both map styles" is a visual check in Task 3 plus a device check, not a numeric test: lime on the white light outline is low-contrast by design in the approved concept, and the legend means colour is never the only signal.
- The auto-pause cap from `routeSplits` is reused so a stop inside a segment doesn't paint orange.
