# Patient Cost Estimator & Financial Clearance

Estimate what a patient will owe *before* their visit, then work the exceptions to zero — a full Xano app: XanoScript backend + a single-file HTML dashboard.

## Why this exists

Patients get billed weeks after care, and the number is a surprise to everyone — the front desk quoted nothing, the deductible wasn't checked, coverage had lapsed. That surprise is the #1 driver of bad debt and patient complaints in a medical practice, and staff burn hours on the phone reconstructing what a plan actually pays.

This template removes the surprise by computing patient responsibility up front. It reads the plan's benefit design (deductible, coinsurance, copays, out-of-pocket max) and the patient's year-to-date accumulators, applies the same math a payer would, and produces a per-visit estimate plus a financial-clearance status — `cleared`, `high cost`, or `needs action`. The front desk works one queue instead of chasing claims after the fact. The estimate engine is deterministic and runs on the seed data with no credentials; a live insurance-eligibility check (Stedi) and free provider validation (CMS NPPES) plug in on top.

## What you get

- **A benefit-application engine** (`engine/calc_responsibility`) that splits an allowed amount into patient vs payer responsibility across four real situations: flat-copay office visits, deductible-not-met, partial-deductible + coinsurance, and out-of-pocket-max capping. Pure and fully unit-tested.
- **A financial-clearance work queue** — every upcoming appointment with its estimate, coverage status, cost breakdown, advisory flags, and a one-click *Clear* action.
- **Two third-party integrations:**
  - **CMS NPPES** provider validation (`/provider/validate`) — free, no credentials, runs out of the box.
  - **Stedi Real-Time Eligibility (270/271)** (`/sync/eligibility`) — refreshes a patient's live coverage + accumulators. Requires credentials (see setup).
- **Seed data** — two plans (a PPO and an HDHP), a small CPT fee schedule, and four patients whose distinct coverage situations exercise every path in the engine, plus five scheduled appointments.

## Template flavor: externally-connected

The **core outcome runs credential-free**: seed the demo, run estimates, and the whole clearance queue is computed on Xano's internal database against the shipped seed. The **live eligibility refresh is the externally-connected part** — it calls Stedi and needs an API key. Provider validation (NPPES) is a real external call but needs no credentials, so it also runs out of the box.

What's proven for real vs. what needs your setup:

| Capability | How it's verified |
|---|---|
| Cost engine (copay / deductible / coinsurance / OOP cap) | Unit tests, credential-free |
| Seed → estimate all → clearance summary | End-to-end workflow test, credential-free |
| Work-a-queue-item (resolve) flow | Workflow test, credential-free |
| NPPES provider validation | Live workflow test (free API), credential-free |
| Stedi eligibility sync (`/sync/eligibility`) | Wired to Stedi's documented 270/271 contract; the 271 parser is unit-tested against Stedi's documented example. **Runs once you set `STEDI_API_KEY`.** |

## Setup

1. **Fork into Xano** (drop the `backend/` export into a workspace, or use the Xano CLI).
2. **Seed the demo** — `POST /seed` (or the dashboard's *Seed demo data* button).
3. **Open `frontend/index.html`**, paste your Patient Cost Estimator **API group base URL** (`https://YOUR-INSTANCE.n7d.xano.io/api:xxxxxxxx`), and *Run estimates*.

### Environment variables

| Variable | Required for | Notes |
|---|---|---|
| `STEDI_API_KEY` | `/sync/eligibility` | Stedi API key; sent as the `Authorization` header. |
| `STEDI_BASE_URL` | `/sync/eligibility` | Optional; defaults to `https://healthcare.us.stedi.com`. |
| `STEDI_PROVIDER_NPI` | `/sync/eligibility` | The requesting provider's NPI (goes in the 270). |
| `STEDI_PROVIDER_ORG` | `/sync/eligibility` | The requesting provider/organization name. |

NPPES provider validation needs **no** credentials. The estimate engine and the whole clearance queue need **no** credentials.

## API

All endpoints are in the `PatientCostEstimator` API group.

| Method | Path | Purpose |
|---|---|---|
| POST | `/seed` | Load demo plans, patients, fee schedule, appointments (idempotent) |
| POST | `/reset` | Clear estimates, reset appointment statuses |
| POST | `/estimate` | Estimate one appointment (`appointment_id`) |
| POST | `/estimate/all` | Estimate every appointment |
| GET | `/summary` | Counts + estimated patient/payer dollar totals |
| GET | `/queue` | The work queue: appointment + patient + plan + estimate |
| POST | `/clearance/resolve` | Set an appointment's clearance status |
| POST | `/provider/validate` | Validate a provider NPI via CMS NPPES (free) |
| POST | `/sync/eligibility` | Refresh a patient's coverage from Stedi (needs `STEDI_API_KEY`) |

## How the estimate works

For an active-coverage service the engine either applies a **flat copay** (office/specialist visits) or runs the **deductible → coinsurance → out-of-pocket-max** waterfall:

```
remaining_deductible = max(0, plan_deductible - deductible_met)
deductible_applied   = min(allowed_amount, remaining_deductible)
coinsurance_applied  = (allowed_amount - deductible_applied) * coinsurance_rate
patient_pre_oop      = deductible_applied + coinsurance_applied
patient              = min(patient_pre_oop, max(0, oop_max - oop_met))   // OOP cap
payer                = allowed_amount - patient
```

Inactive coverage → the patient is quoted the full allowed amount (self-pay) and the visit is flagged `needs_action`. A patient responsibility above the high-cost threshold (default `$400`) is flagged `high_cost` for staff review.

> **Estimates are estimates.** Output is based on the benefit information on hand and is not a guarantee of coverage or of the final billed amount.

## Repo layout

```
backend/      XanoScript export (tables, functions, API group, workflow tests)
frontend/     Single-file HTML financial-clearance dashboard
multidoc/     One-file bundle of the backend for quick reading
```

## Data model

- `pce_plan` — payer + benefit design (deductible, OOP max, coinsurance, copays)
- `pce_patient` — patient + current coverage snapshot (active, deductible_met, oop_met)
- `pce_fee_schedule` — CPT → allowed amount + copay basis
- `pce_appointment` — an upcoming visit (patient, CPT, provider, status)
- `pce_estimate` — the generated estimate for an appointment (the queue row)
