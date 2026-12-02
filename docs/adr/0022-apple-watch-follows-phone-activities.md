# ADR-0022 — Apple Watch follows phone activities

**Status:** Accepted scope by owner 2026-12-02 ([approval](https://github.com/mishraaditya595/BeyondRep-Health/issues/127#issuecomment-7338537530)); implementation and device checks pending. Amends ADR-0018 stage 4 and ADR-0012 follower; no change to cloud backup scope or route storage in this PR.

## Decision

Follow supported phone-owned activities using the native watch workout session with correct activity/location type, authorized independent watch GPS distance for Apple Health only, phone-owned BeyondRep distance and route, and the existing receipt and Health export reconciliation. Swim stays off the link. Activity state has 15-second active cadence, immediate lifecycle/join/command replies, owner clock and latest-wins ordering. No raw vitals or GPS points in live state. Watch location when in use only for outdoor activity, no route transfer or cloud change. See [follower spec](../superpowers/specs/2026-12-02-apple-watch-activity-follower-design.md).

## Consequences

Existing strength behavior must remain unchanged; permission denial cannot block phone recording. The native Health copy and the BeyondRep summary may differ in distance; no merge. Temporary Health duplicates during delayed receipt must reconcile under the existing exporter. Internal builds are matched phone/watch versions. PR 2 is gated by separate route feasibility and policy review; no claim of device verification or release.
