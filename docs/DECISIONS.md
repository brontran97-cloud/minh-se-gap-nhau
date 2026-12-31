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
