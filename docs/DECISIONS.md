# Architecture Decisions

## ADR-001 — Native iOS first
**Decision:** SwiftUI + WidgetKit, not a web-only app.

**Reason:** The primary experience is on two iPhones and includes home-screen / Lock Screen widgets. A native target gives direct control over SwiftUI and WidgetKit behavior.

## ADR-002 — Supabase backend
**Decision:** Supabase Auth + PostgreSQL + Realtime + RLS.

**Reason:** The MVP needs authenticated pairing, transactional data integrity, row-level isolation, and realtime synchronization without building a custom backend from scratch.

## ADR-003 — Exactly two members
**Decision:** A couple contains at most two active members in MVP.

**Reason:** Product definition is a private two-person space. Enforce the invariant server-side.

## ADR-004 — One active reunion plan
**Decision:** One active reunion plan per couple; rescheduling updates the existing row and appends history.

**Reason:** Avoid ambiguity about which countdown is canonical.

## ADR-005 — UTC plus timezone context
**Decision:** Persist UTC instant and IANA timezone ID, retaining local wall-clock context.

**Reason:** Partners may be in different timezones or travel; preserve the intended instant and explain local display correctly.

## ADR-006 — Widget freshness contract
**Decision:** Widget receives a snapshot after successful server synchronization; WidgetKit refreshes on its own schedule.

**Reason:** iOS widgets are not continuously running app processes. Foreground app may update every second; widget cannot be promised per-second refresh.

## ADR-007 — Shared semantic typography
**Decision:** Native text roles are centralized in AppTypography.swift and use SwiftUI semantic text styles; web uses Fraunces + DM Sans with a shared CSS scale.

**Reason:** The app needs a stable display/heading/body/caption hierarchy across screens while respecting iOS Dynamic Type. Essential text must not be reduced to tiny decorative labels.

## ADR-008 — SEO belongs to the web surface
**Decision:** Provide Vietnamese page title, unique description, Open Graph/Twitter metadata and semantic H1/H2/H3 structure on the web prototype. Native iOS discovery is handled separately through App Store Optimization (ASO).

**Reason:** HTML metadata and heading structure support web search/share previews; native SwiftUI screens do not use website SEO metadata.

## ADR-009 — Camera-first private moments
**Decision:** The Moments destination opens a live native camera viewfinder. Capture and review are the primary flow; Photos is a secondary fallback; the private photo feed is opened separately. This is direct one-photo sharing between two paired users, not a chat thread.

**Reason:** The intended interaction is a spontaneous camera moment shared with one partner. A feed-first or form-first composer adds friction and misrepresents the product experience. Use familiar camera ergonomics without copying another app's visual identity or adding unrelated messaging features.
