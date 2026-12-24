# Apex — Performance Intelligence Platform by Hubcycle
## Condensed specification for porting / re-implementation

> **As of:** repo `lbarre-hubcycle/hubcycle-apex`, branch `main`, commit `bbadc34` — verified current on 2026-12-24. Live at https://hubcycle-apex.vercel.app.
> **Purpose of this document:** everything a new platform (an AI builder, a fresh codebase, or a SaaS configuration) needs to recreate Apex's behaviour, plus where the live data sits and how to export it.

---

## 1. What Apex is

A bilingual (FR/EN) assessment + performance-management platform for Hubcycle (~40-person French upcycled-food-ingredients company). One questionnaire feeds the whole employee lifecycle: **recruiting fit → individual report → objectives & commitments → instant feedback → 1-2-1s → company OKRs → performance reviews.** Modeled on AssessFirst / Working Genius / Leapsome, with an F1-team metaphor for contribution profiles.

Non-negotiable principles baked into every screen:
- Results are **hypotheses, not verdicts** ("aides à la décision, jamais des verdicts").
- Items measure **work behaviour only** — no correlates of origin, age, gender, disability.
- **Candidate vs employee tone differs**: evaluative + interview questions for candidates; development priorities + coaching levers for employees (no fit/misfit labels internally).
- Knowledge competencies (B7) are **never fake-scored** from a style questionnaire — flagged "assess in interview".
- Privacy rules are enforced **server-side**, never by hiding UI.

## 2. Current tech stack (reference — optional for a port)

- Next.js 15 App Router, React 19, TypeScript, Tailwind 3. Deployed on Vercel (canonical domain `hubcycle-apex.vercel.app`; middleware 308-redirects every other host — vercel.app subdomains can't share cookies, so OAuth must run on one host).
- Auth.js v5: Google SSO restricted server-side to `@hubcycled.com` (`hd` param + signIn callback; `SSO_ALLOWED_DOMAIN` overridable). Legacy break-glass: `ADMIN_ACCESS_CODE` cookie login at `/admin?legacy=1`. Local dev: `AUTH_DEV_MODE=true` enables an email-only provider (never on Vercel).
- Storage: whole-document `loadDb()/saveDb()` contract over 4 backends, auto-selected: Postgres/Prisma if `DATABASE_URL` (Neon, prod) → Upstash KV (`KV_REST_API_URL/TOKEN`) → local JSON file `.apex-data.json` → memory. Postgres maps the document onto `Person` / `Team` tables + an `AppDoc` table (`id`,`data JSONB`; row `okrs`). Schema is **self-healing**: idempotent `ALTER/CREATE IF NOT EXISTS` statements (`src/lib/db-schema.ts`) retried on any failed query; also exposed at `GET /api/admin/migrate` (HR). Note: `prisma migrate deploy` times out (P1002) through Neon's pooled connection — do not reintroduce build-time migrations.
- Env vars: `GOOGLE_CLIENT_ID/SECRET`, `AUTH_SECRET`, `AUTH_URL` (optional, pinned in code), `ADMIN_ACCESS_CODE`, `ADMIN_EMAILS` (default `lbarre@hubcycled.com` → hr), `DATABASE_URL`, `KV_REST_API_URL/TOKEN`, `SSO_ALLOWED_DOMAIN`, `AUTH_DEV_MODE`.
- Brand: deep `#00414F`, coral `#FF684D`, sky `#A1D0DB`, lavender `#D4B6FF`, ink `#0F2024`, cloud `#F2F2F2`; fonts PP Valve (local) + Manrope fallback. All UI strings in a `DICT` i18n table; **all seeded/business content is `{en, fr}` bilingual**; user-authored content is stored as plain text shown as-is in both languages.

## 3. Information architecture & roles

Navigation by audience (top nav + contextual sub-tabs):
- **Cockpit** (me): My profile · Objectives · Feedback · 1-2-1 · Review
- **My Crew** (team, managers+HR): Dynamics · Coach · Growth
- **Hubcycle** (company): OKRs (everyone) · Insights (HR) · Referential (everyone) · Methodology (everyone)
- **Apex Recruit** (HR + recruiters): candidate list · Comparator
- **Admin** (HR): teams CRUD, people table (name/email inline edit, access role, 2 teams, 2 managers), "👁 View as" next to each name.

Roles, resolved per request from the signed-in email matched to a Person record:
- `hr` (from `ADMIN_EMAILS` or Access column): everything.
- `manager` (auto-detected when someone has them as `managerId`/`dottedManagerId`, or assigned): self + reports (direct+dotted) + candidates attached to their circle's teams.
- `recruiter`: candidates only.
- `employee` (default): self only.
Data scoping is one server function, `visiblePeople(db, viewer)`; every API route uses it.
**View-as**: HR sets an httpOnly cookie (4h max) to become any employee (role they'd naturally have, never hr); lavender banner with one-click exit; gating checks the *real* identity. Caveat (accepted): while impersonating, HR sees that person's private items.

## 4. Data model (document shape; JSON throughout)

```ts
Db { people: Person[]; teams: Team[]; okrs?: Okr[] }
Team { id, name }
Person {
  id, token /* secret assessment link */, kind: "candidate"|"employee",
  name, email?, roleId?, teamId?, functionalTeamId?,
  managerId?, dottedManagerId?, userRole?, language?, invitedAt,
  completedAt?, answers?, results?: Results,
  feedback?: FeedbackItem[], goals?: Goal[],
  oneOnOnes?: OneOnOne[], reviews?: PerformanceReview[] }
Results {
  profileScores: Record<ProfileId, 0..100>, primaryProfile, secondaryProfile,
  valueScores: Record<ValueId, 1..5>, cultureScore: 1..5,
  cultureBand: "super-fit"|"strong-fit"|"moderate-fit"|"stretch"|"misfit",
  facetScores: Record<FacetId, 0..100>,
  competencyScores: Record<CompetencyId, 0..100> /* 12 legacy */,
  roleMatch?: { roleId, overall: 1..5, factors: {label, competency, rating}[] } }
FeedbackItem { id, fromId, fromName, type: "praise"|"constructive",
  tags: string[] /* value ids | competency codes */, message,
  visibility: "all"|"recipient"|"recipient-manager", createdAt }
Commitment { id, text, cadence: "weekly"|"monthly"|"by-date", date? }
Goal { id, title, commitments: Commitment[1..3] /* mandatory */,
  kind: "performance"|"development", competency? /* dev */, okrId?,
  targetDate?, status: "on-track"|"at-risk"|"done"|"dropped",
  progress: 0..100, checkins: {date,status,progress,note?}[],
  createdAt, createdById, createdByName }
OneOnOne { id, date, withId /* a manager of the employee */, withName,
  sharedNotes?, todos: {id,text,done,assigneeId?,goalId?,createdAt}[], createdAt }
PerformanceReview { id, cycle /* "2026-S2" */, reviewerId, reviewerName,
  status: "self"→"manager"→"shared"→"done",
  competencies: Record<code, {self?,manager?:1..4, selfNote?, managerNote?}>,
  values: Record<valueId, same>, objectivesComment?{self?,manager?},
  summary?{self?,manager?,overall?:1..4}, createdAt, sharedAt?, doneAt? }
Okr { id, period /* "2026"|"2026-Q3" */, objective: string|{en,fr},
  description?, keyResults: KeyResult[], createdAt }
KeyResult { id, title: string|{en,fr}, team? /* free text dept */, owner?,
  budgetTag? /* billing|booking|sourcing|gross-margin|ebitda|cash|payroll */,
  swot? /* the SWOT finding behind it */, start, target, current, unit?,
  outcome?: "achieved"|"missed"|"postponed",
  checkIns: {date,value,note?,byName}[] }
```

## 5. Assessment engine

- **81 bilingual items, 15–20 min**, one invite-token link per person (`/a/[token]`, no login): 36 forced-choice pairs (each picks between two profile statements; 8 of them framed "under pressure") + 45 Likert 1–5 (values + facets, ~50% reverse-keyed on values).
- **8 contribution profiles** (F1 metaphor, separated from job titles), scored 0–100, with full portraits (overview, strengths, watchouts, motivators, frustrations, coach tips, team contribution, map x/y position reflection↔action × systems↔people): Driver (Pilote), Race Engineer (Ing. course), Strategist (Stratège), Chief Mechanic (Chef mécanicien), Pit Crew, Telemetry Engineer (Télémétrie), Aerodynamicist (Aéro), Team Principal (Dir. écurie). Primary = top score; secondary = second.
- **8 work-style facets** 0–100: pace, structure, autonomy, detail, influence, resilience, learning, service.
- **7 Manifesto values** 1–5 (grouped As individuals / As a collective / With the outside world): discernment, boldness, performance, communication, collaboration, pragmatism, integrity. `cultureScore` = mean; bands: ≥4.5 super-fit, ≥3.7 strong, ≥3 moderate, ≥2.3 stretch, else misfit. Per-value narratives: high (>3.5) "what this looks like", low (<2.7) "attitudes to probe" with concrete examples.
- **Role match 1–5**: each role (from the Notion fiches de poste) has top success factors mapped to 12 behavioural competencies, each a weighted formula over profiles+facets; overall = mean of factor ratings.
- **Style-based reads of the 18 framework competencies** (`competencyStyleScore`): weighted formulas over profiles/facets/values (values rescaled `((v-1)/4)*100`); tiers: ≥62 demonstrated, 42–61 present, <42 opposite register. Each competency defines its **named opposite register** + one interview question + one coaching lever (bilingual). B7 (raw-materials knowledge) is interview-only.
- **Commercial style**: hunter = .35·influence + .25·driver + .20·pace + .20·autonomy; farmer = .35·service + .25·race-engineer + .20·chief-mechanic + .20·resilience; style = hunter/balanced/farmer at ±15 delta; the role's need comes from B1/B2 in its expectations.
- **Team demand** (`team-demand.ts`): a team's roles' success factors → competency→profile weights, normalized 0–1 per profile; tiers key ≥.5 / mid ≥.2 / low — used to make gap insights role-aware ("missing Chief Mechanic matters for HR, not for R&D").

## 6. Competency & KPI referential (source of truth: Notion "🎯 Apex — Référentiel")

- **18 competencies**: A1–A6 Socle (everyone) — Exécution & responsabilité, Décision dans l'incertitude, Communication claire, Collaboration & esprit d'équipe, Adaptabilité & apprentissage, Rigueur & fiabilité; B1–B8 Métier — Conquête commerciale (chasse), Développement de comptes (culture), Discipline pipeline & CRM, Gestion fournisseurs & partenaires, Excellence opérationnelle & process, Analyse & modélisation, Connaissance matières (interview-only), Innovation produit; C1–C4 Leadership — Développement d'équipe, Stratégie, Influence, Courage des valeurs. Each has one-liner, measured-by, and junior/mid/senior behavioural anchors (bilingual).
- **ROLE_EXPECTATIONS** (~26 roles): expected level (J/M/S), **1 key KPI + 2 secondary KPIs**, applicable B/C codes. Examples: Sales Manager (mid): Booking (GMV signé à marge ≥34%); closing ≥25%; renewal ≥80%; B1 B2 B3 B4. People & Workplace Partner (J): Workplace satisfaction ≥8/10; HRIS accuracy ≥98%; B5 B7. Talent Acquisition: % recruitment plan filled; time-to-hire; 130-day retention; B1 B3 B2. (Full table lives in `src/data/competency-framework.ts`, kept in sync with Notion page `2️⃣ KPI et compétences par poste`.)

## 7. Modules (behaviour to reproduce)

**Reports** (`/admin/people/[id]`, access-controlled): profile hero + radar (short axis names), culture alignment with per-value narratives, role match (expected level + key KPI + competency chips in header), **Expected-competencies debrief** for every role with a referential: per expected B/C competency a style score bar + tier chip; on gaps shows the opposite-register narrative and (candidate) an interview question / (employee) a coaching lever; hunting/farming bipolar gauge inside for commercial roles; compact A1–A6 grid. Strengths/watchouts, team-map overlay vs teammates, motivators/frustrations/coach-tips (employees). **Tone split**: candidate = "Rapport d'évaluation complet", fit bands, "Registre opposé" (coral); employee = "Rapport de développement", neutral "Manifeste · x/5" (no fit verdict), "Priorité de développement" (lavender), "Axe de développement — à travailler ensemble". Candidate-only actions: convert to employee, shareable digest (no comparisons ever), print/PDF.

**Candidate comparator** (`/admin/recruit/compare`, HR+recruiters): candidates of one role side by side — Fit poste (roleMatch/5), Fit culture (score+band), **Fit team** (1–5: +1/gap profile covered up to +2, −1 if duplicating a profile already dominant in ≥max(2,⌈members/2⌉) members; chips "fills a gap / neutral / duplicates"), commercial style when relevant; best values bolded.

**Dynamics** (My Crew): team map (profiles rows × Natural/Stretch columns, ★ primary, dashed gaps), coverage with criticality chips, demand-aware insights citing actual team roles, axis balance, shared stretch warnings.

**Objectives & commitments** (Cockpit, FR "Objectifs personnels & engagements"): type Performance / Development; due date beside the title; **1–3 mandatory commitments ("how I get there"), each weekly / monthly / by-date**; check-ins (status, progress slider, note, history); suggestions column = role KPIs (⭐ key) + development priorities from the assessment (opposite-register competencies pre-filled with their coaching lever) + "Contribute to the OKRs" (current-quarter KRs; sets `okrId`). Managed by self, managers (direct+dotted), HR; person switcher for managers.

**Instant feedback** (Cockpit): 🙌 Praise tagged on Manifesto values / 🧭 Constructive tagged on the recipient's role competencies (optional tags). Sender picks visibility: **all** (company wall) / **recipient only (not even HR)** / **recipient + managers**. Server-side filtering in every payload; author+HR can delete; wall on the page; filtered feedback block in the report and in 1-2-1 context.

**1-2-1** (Cockpit): per (employee × one of their managers) pair; shared notes + action list with assignees; **creating a meeting auto-seeds every active objective's commitments as 🎯 actions** (schedule suffix "(1×/sem)" etc.); context panel = profile + 2 coach tips, active objectives w/ status, recent feedback, link to report. Visible to the two participants only — not even HR.

**OKRs** (Hubcycle, visible to all internal): per quarter, **max 4 objectives × 3–5 measurable KRs** (server-enforced). Each KR: owning department (free text), owner, optional **budget tag** (lines with 2026 targets: Billing 18 M€ · Booking 30 M€ · Sourcing/SG5 50 M€ · Gross margin 5,6 M€ · EBITDA ≥ −1,6 M€ · Cash burn ≤ 1,7 M€ · Payroll ≤ 5,0 M€), optional **SWOT input** (the quarterly SWOT precedes KR-setting — part of the ritual), start/target/current/unit (decreasing targets supported). HR shapes; HR+managers check in (value+note, history). Progress = clamp((current−start)/(target−start)). **Status**: explicit outcome wins (closing buttons on finished quarters: Achieved/Missed/Postponed); else ≥100% done; **finished period: ≥70% = Achieved (OKR methodology), below = Missed**; in-quarter: ratio to elapsed time ≥.85 on-track / ≥.5 off-track / else delayed. **Year view** answers: set / achieved / missed / postponed / in progress — totals + per-quarter roll-ups. KRs show how many individual objectives align to them. One-click bilingual seed for 2026 (annual axes + Q1/Q2 with real results + Q3 billing-focused) fills only empty periods and upgrades legacy French-only text.

**Performance reviews** (Cockpit → Review): per cycle (e.g. 2026-S2), reviewer = a manager. Sections: objectives snapshot (read-only, from goals) + comments; **competency grid** (role B/C + A1–A6, each row shows the expected-level anchor text) rated 1–4 by self and manager (1 Developing / 2 Approaching / 3 Meets / 4 Exceeds — *relative to the role's expected level*), optional note per row per side; Manifesto values grid same; summary comments + manager overall 1–4. **Flow**: self (manager can't see self side) → submit → manager (employee can't see manager side) → share (both visible, discussion) → employee acknowledges → done; HR can reopen. Field-level permissions + visibility stripping server-side.

## 8. Privacy matrix (server-enforced, the product's trust contract)

| Data | Employee | Their manager(s) | HR | Others |
|---|---|---|---|---|
| Own report/results | ✓ (dev tone) | ✓ | ✓ | — |
| Feedback "all" | ✓ | ✓ | ✓ | ✓ wall |
| Feedback "recipient" | ✓ | — | **—** | author only |
| Feedback "recipient-manager" | ✓ | ✓ | — (unless author/manager) | author |
| Goals | ✓ | ✓ | ✓ | — |
| 1-2-1 notes | participants only | participant only | **—** | — |
| Review self side | ✓ | after submit | after submit | — |
| Review manager side | after share | ✓ | ✓ | — |

## 9. Live data & how to export it (for a real migration)

Production data is in **Neon Postgres** (Vercel integration):
- `"Person"`: columns incl. JSONB `answers`, `results`, `feedback`, `goals`, `oneOnOnes`, `reviews` — one row per person; all module data travels with the person.
- `"Team"`: id, name. `"AppDoc"`: row `id='okrs'`, `data` = full OKR array.
- Full export = `SELECT` those three tables (or call `GET /api/state` as HR for the sanitized document, minus private items). The whole dataset is small (tens of rows) — a single JSON dump of `{people, teams, okrs}` is a complete backup and the cleanest import format for a new platform.
- Also configured: Upstash KV legacy document `apex-db-v1` (pre-Postgres backup), Notion referential pages (fiches de poste, 18 compétences, KPI par poste, 2026 Objectives with ANNUAL/YTD targets).

## 10. Backlog as of handoff (agreed direction, not built)

E-mail notifications (feedback received) + monthly coaching e-mails (Resend/cron; example in Drive file `1x9IHvw5rj7HDV3XgpbfjJ9e3opSPuBmv`); Finthesis auto-tracking of financial KRs (billing/booking/EBITDA/cash); Taleez candidate import into Recruit; peer-to-peer feedback extension; per-person hunter/farmer weighting for Sales (open question); import of prior reviews; privacy-masked view-as variant.

## 11. Open security notes

Rotate any credentials ever shared in chats (a Neon password was exposed once in Aug 2026 — rotation was instructed; verify). `ADMIN_ACCESS_CODE` must not stay on its default (`apex-hubcycle-2026`). `.env.local` never committed. Secrets never in Notion or code.
