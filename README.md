# Life Manager Agent

> A Jarvis-style **personal ops copilot** that ingests your academic/work streams, **reasons** about deadlines and dependencies, and **auto-schedules** the most valuable tasks—explaining *why* each decision is made. The UI is a **living dashboard** with an Agent “Orb,” a **Queue** ranked by value, and a **Calendar** showing committed work blocks. Transparent **Logs** capture every AI call and decision for trust and debugging.

---

## 0) Table of Contents

- [1) Vision](#1-vision)
- [2) What the Agent Does](#2-what-the-agent-does)
- [3) Data Sources & Integrations](#3-data-sources--integrations)
- [4) Core Concepts](#4-core-concepts)
- [5) Calculations & Models](#5-calculations--models)
  - [5.1) Task Understanding (LLM extraction)](#51-task-understanding-llm-extraction)
  - [5.2) Time Estimation (PERT + Bayesian personalization)](#52-time-estimation-pert--bayesian-personalization)
  - [5.3) Scoring & Prioritization](#53-scoring--prioritization)
  - [5.4) Dependency Graph & Deadlines](#54-dependency-graph--deadlines)
  - [5.5) Planning Windows & Fit](#55-planning-windows--fit)
  - [5.6) Learning Loop](#56-learning-loop)
- [6) System Architecture](#6-system-architecture)
- [7) Frontend (Next.js)](#7-frontend-nextjs)
- [8) API (Node/Express) & WebSocket Events](#8-api-nodeexpress--websocket-events)
- [9) Agent (Django) Services](#9-agent-django-services)
- [10) Database Schema (Postgres)](#10-database-schema-postgres)
- [11) Logs & Observability](#11-logs--observability)
- [12) Example: Jobs & Resume Scenario](#12-example-jobs--resume-scenario)
- [13) Settings & Personalization](#13-settings--personalization)
- [14) Roadmap](#14-roadmap)
- [15) Local Dev Quickstart (Skeleton)](#15-local-dev-quickstart-skeleton)
- [16) Disclaimers](#16-disclaimers)

---

## 1) Vision

Replace the “voice in your head” that tracks everything with a **trustworthy agent** that:
- **Understands** tasks in context (deadlines, dependencies, required order).
- **Estimates** realistically for *you* by learning from your history (per time-of-day).
- **Prioritizes** with transparent reasons (urgency, importance, fit, momentum).
- **Acts** by **auto-inserting** optimal blocks into your calendar, with one-click Undo.
- **Explains** its decisions concisely to you and in depth to the logs.

UI goal: a **living dashboard** that shows what to do *now*, what’s next, and why.

---

## 2) What the Agent Does

- **Ingests**:
  - D2L (Brightspace) weekly calendar, assignments/quizzes, announcements.
  - Notion To-Do DB (one canonical tasks database).
- **Understands** new/changed items:
  - Uses an LLM (Groq API) to extract category, complexity, sub-steps, prereqs, risk.
- **Estimates**:
  - Combines PERT (O/M/P) with **Bayesian personalization** per category × time-of-day.
- **Plans**:
  - Builds free/busy from your schedule and preferences, generates feasible placements.
  - **Scores** each candidate; **auto-inserts** top picks, notifies you with reason + Undo.
- **Learns**:
  - After each block, asks “Finished?” (Yes/Partial/No) and captures **actual minutes**.
  - Updates its time estimates and weights over time.
- **Explains**:
  - One-line reason everywhere; deep reasoning & scoring in **Logs**.

---

## 3) Data Sources & Integrations

- **D2L / Brightspace**: Courses, class meetings, assignments/quizzes, announcements.  
- **Notion**: Single Tasks DB (title, status, deadline, est., category, notes).  
- **(Apple/others)**: deferred for MVP; pluggable later.

All connection details & tokens are **kept out of the repo**; see `.env.example`.

---

## 4) Core Concepts

- **Task**: unit of work. Can be linked to **Deadlines**, and to other tasks via **Dependencies**.
- **Deadline**: due date/time entity that can affect multiple tasks (e.g., “Job apps due Tue 9:00”).
- **Dependency**: “Task A must finish before Task B can start.” Inferred by LLM and/or set manually.
- **Suggestion**: a candidate placement (task, slot) with score breakdown and a short reason.
- **Decision**: accepted (auto-inserted or user-confirmed), rejected, or deferred.
- **Learning Signal**: outcome with actual minutes and time-of-day → feeds personalization.

---

## 5) Calculations & Models

### 5.1) Task Understanding (LLM extraction)

For each new/changed task, the agent prompts the LLM to extract:
- **Category** (Coursework / Admin / Job Search / Personal…)
- **Complexity** (low/med/high) and **risk** (e.g., missing prerequisite)
- **Sub-steps** list
- **Prerequisites / Dependencies** (IDs or textual references to match)
- **PERT triple**: **O**ptimistic, **M**ost-Likely, **P**essimistic minutes
- **Notes** for reasoning

LLM output is validated against a schema and stored (with the raw ai_call).

### 5.2) Time Estimation (PERT + Bayesian personalization)

Base (PERT expected):
\[
t_{\text{PERT}} = \frac{O + 4M + P}{6}
\]

Personalized estimate (category \(c\), time-of-day bucket \(b\)):
\[
\hat{t} = \alpha \cdot t_{\text{PERT}} + (1-\alpha)\cdot \mu_{c,b}
\]
- \(\mu_{c,b}\) = historical mean actual minutes for category c at bucket b  
- Start with \(\alpha = 0.6\), decay toward history as evidence grows.  
- Keep a variance estimate (e.g., Normal-Inverse-Gamma prior) to quantify uncertainty.

**Cushioning**: If due < 72h or high risk, add a % cushion (e.g., +15–30%).

### 5.3) Scoring & Prioritization

For candidate \(i\) in slot \(s\):
\[
\text{Score}(i,s) = w_u U + w_I I + w_f F + w_m M - w_c C - w_r R
\]
- **U**rgency: proximity to deadline; announcement recency; course weight.
- **I**mportance: explicit priority/category weight.
- **F**it: slot length vs \(\hat{t}\); time-of-day suitability; context readiness.
- **M**omentum: bonus for staying in same context/course (user **lock-in** 1–10).
- **C**ontext switch cost: penalize back-to-back switches.
- **R**isk: estimate uncertainty, missing prerequisite, or “unknowns”.

Weights start from defaults and adapt via contextual bandit on **Learning Signals**.

### 5.4) Dependency Graph & Deadlines

- Model a **DAG** of tasks; edges “A → B” means A must be completed before B starts.
- A **Deadline** can connect to multiple tasks (“affects” relation).
- When due is near and a chain is incomplete, the agent prioritizes the **critical path**.
- If time is too short, it **drops or simplifies** non-essential steps (explain rationale).

### 5.5) Planning Windows & Fit

- Respect **wake/sleep** and **bedtime**.
- **Late-night banner** shows only if a proposed block crosses **bedtime**.
- Ensure **committed classes** (D2L) are locked, non-movable.
- Limit **auto-inserts/day** (from Settings), provide Undo.

### 5.6) Learning Loop

After each block:
- Ask: **Finished?** (Yes/Partial/No).  
- Collect **actual minutes**.  
- Update \(\mu_{c,b}\) and uncertainty for the relevant category/time bucket.  
- Record rejections/undos to tune auto-insert aggressiveness.

---

## 6) System Architecture

- **Frontend** (Next.js/TypeScript): Dashboard (Today), Calendar ⟂ Queue, Logs & Settings.  
- **API** (Node/Express): REST endpoints + WebSocket/SSE stream of Agent events.  
- **Agent** (Django): estimation, scoring, dependencies, planning endpoints; stores AI calls & decisions.  
- **Pipelines** (Python): D2L/Notion pulls; normalization; backfills.  
- **Database** (Postgres): source of truth for tasks, deadlines, suggestions, decisions, learning signals, ai_calls, settings.

No login for MVP. Secrets via `.env`.

---

## 7) Frontend (Next.js)

- **Agent Orb** (top-right): animated states (idle, ingest, reason, plan, commit). Click to Ask.  
- **Trace Ribbon**: live event chips (“Inserted Resume 45m 19:30”).  
- **Dashboard (Today)**: Current Task card with tiny progress ring (based on now vs block).  
- **Calendar ⟂ Queue**: split view; queue cards show 1-line reason; per-task **Flowchart** toggle.  
- **Logs & Settings**: deep logs, Notion tasks table, sliders (Lock-in, Busyness, Max auto-inserts/day, Bedtime).

---

## 8) API (Node/Express) & WebSocket Events

REST (examples):
- `GET /health`
- `GET /queue` — current ranked candidates
- `POST /tasks` — quick create
- `POST /deadlines` — create + attach tasks
- `POST /decisions/undo` — undo last insert
- `GET /logs` — paginated AI/decision logs
- `GET /settings` / `POST /settings`

WebSocket/SSE Agent events:
```ts
type AgentPhase = 'idle'|'ingest'|'enrich'|'score'|'plan'|'commit'|'waiting_on_feedback';

type AgentEvent =
  | { type: 'heartbeat'; phase: AgentPhase; load: number }
  | { type: 'ingest'; source: 'D2L'|'Notion'; newItems: number }
  | { type: 'queue_recomputed'; topTaskIds: string[]; reason: string }
  | { type: 'auto_insert'; taskId: string; start: string; end: string; reasonShort: string }
  | { type: 'prompt_finish'; taskId: string; estMin: number }
  | { type: 'completed'; taskId: string; actualMin: number }
  | { type: 'warning'; code: 'past_bedtime'; taskId?: string }
  | { type: 'error'; context: string; message: string };

```
## 9) Agent (Django) Services

**Endpoints (stubs initially)**

- `POST /agent/estimate` — returns PERT + personalized estimate.
- `POST /agent/score` — returns score breakdowns for candidates.
- `POST /agent/plan` — returns suggested inserts with short reasons.
- `POST /agent/dependencies` — returns/updates DAG for a set of tasks.
- `POST /agent/reflect` — updates learning signals after block completion.

**Utilities**

- `utils/estimation.py` — PERT + Bayesian blend.
- `utils/scoring.py` — implements U/I/F/M/C/R formula.
- `utils/dependencies.py` — builds/updates topo orders and critical paths.
- `utils/llm.py` — Groq client (placeholder).

---

## 10) Database Schema (Postgres)

**High-level tables** *(see `services/db/schema.sql`)*

- `sources(id, type, status, credentials_ref, created_at)`
- `raw_items(id, source_id, external_id, payload_json, hash, first_seen_at, last_seen_at)`
- `tasks(id, title, est_minutes, deadline_at, category, difficulty, status, source_link, notes)`
- `deadlines(id, title, due_at, notes)`
- `deadline_links(task_id, deadline_id, relation)` — e.g., `affects`
- `task_dependencies(parent_task_id, child_task_id, relation)` — `must_finish_before`
- `events(id, title, start_at, end_at, type, external_id, reason_short, created_by_agent)`
- `suggestions(id, task_id, slot_start, slot_end, score_breakdown_json, reason_short, status)`
- `decisions(id, suggestion_id, decision, reason_long, created_event_id)`
- `learning_signals(id, task_id, outcome, actual_minutes, slot_start, slot_end, tod_bucket)`
- `ai_calls(id, model, prompt_sha, input_tokens, output_tokens, latency_ms, cost_est, snippet)`
- `user_prefs(id, lock_in, busyness, bedtime, wake_time, max_auto_inserts)`

---

## 11) Logs & Observability

- **User-facing**: every auto-insert fires a toast with a 1-line reason + **Undo**.
- **Dev/Research logs**: each AI call (prompt hash, model, tokens, latency); score breakdown deltas; before/after plan diffs.
- **Activity feed**: live event stream (ingest, recompute, insert, undo, finish).

---

## 12) Example: Jobs & Resume Scenario

**State (Mon 15:33)**

- **Tasks**: Apply Jobs, Shortlist Jobs, Finish Resume, Do Practice Set MTE 322  
- **Deadlines**: Job applications due Tue 09:00; MTE 322 quiz on 26th  
- **Inferred dependencies**: Finish Resume → Apply Jobs; (Shortlist ↔ optional)

**Plan & Reasoning**

- **16:00–17:00**: *Finish Resume (60m)* — “Apply depends on Resume; due in 17.5h.”
- **19:00–20:00**: *Apply Jobs (60m)* — “Critical path, allocate early evening.”
- **Shortlist Jobs**: **Defer** — “Optional; time is constrained before due.”
- **MTE 322 Practice**: **Schedule tomorrow afternoon** — “Due much later; fit after urgent items.”

Each insert gets a toast; queue shows the rest with short reasons.

---

## 13) Settings & Personalization

From UI:

- **Lock-in** 1–10 (momentum weight)
- **Busyness** (Lazy ↔ Chill ↔ Grind) → affects auto-insert aggressiveness
- **Max auto-inserts/day**
- **Bedtime** (late-night banner enforcement)
- **Quick Create**: Task and Deadline (with attachment to tasks)

---

## 14) Roadmap

- **Integrations**: Apple Calendar/Reminders (EventKit/CalDAV), Finance (Plaid), Email ingestion
- **Intelligence**: richer dependency inference; better uncertainty modeling; contextual bandits per category/time-of-day
- **Collaboration**: share plan with mentors/peers; team variants
- **Reliability**: Temporal-style durable workflows for retries and visibility

