# XICAR v1 — Legacy MVP

This is the **original XICAR v1 codebase** — the minimum viable product built by the previous developer and used during launch. It may not reflect the final MVP, but it is the copy we own and need to work with.

## What's inside

The repository contains **two Flutter applications** (and then some):

| Directory | Purpose |
|---|---|
| `frontend-customer/` | Rider / customer-facing app — booking, tracking, payments |
| `frontend-partners/` | Driver / partner-facing app — accepting rides, navigation, earnings |

## The mess

Neither directory is clean. Each contains far more than just its own app code:

- **`frontend-customer/`** bundles Firebase Cloud Functions, a PHP email backend, a web tracker, a Python costing tool, 149 markdown docs, build scripts, mockups, and multiple platform targets (android, ios, web, linux, macos, windows).
- **`frontend-partners/`** bundles two separate Node.js backends (`Xicar backend/`, `XenditPaymentGateAway-main-2/`), Firebase Cloud Functions, a PHP email backend, a test web page, Firebase OTP client secrets, dozens of markdown fix/feature docs, and multiple platform targets.

In short: every folder is a catch-all. Responsibilities are overlapping, structure is unclear, and there is no single source of truth for the backend.

## The challenge

The work ahead is to **untangle this monolith**:

1. Identify what each piece actually does and where it belongs.
2. Separate concerns — extract reusable backends, consolidate duplicate logic, remove dead code.
3. Document the real architecture so the next person doesn't have to reverse-engineer it from scratch.
4. Clean up credentials, stray files, and platform targets that aren't needed.

This README is a starting point. As the cleanup progresses, this file should become the map, not the territory.
