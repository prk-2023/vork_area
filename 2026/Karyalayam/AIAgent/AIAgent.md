# All about AI Agents:



- An **AI agent** is a goal-driven SW system where an AI model (usually an **LLM**) operates in a **feedback
  loop** perceiving context, deciding on actions, calling external tools, observing the results, and
  adjusting its approach until a task is finished or a stopping rule triggers.

- The model itself is the reasoning engine, not the whole agent. The agent is the full system wrapping
  that model with **tools, memory, instructions/guardrails, and a runtime loop**.

---

### The Core Agent Loop

Most practical AI agents repeat four stages until done:

* **Perceive:** 
    - Reads the goal, instructions, prior steps, and current state or tool output.

* **Reason & Plan:** 
    - Decides what to do next—whether to call a tool, revise a plan, ask for help, or finish.

* **Act:** 
    - Executes a concrete action—such as reading/editing a file, running a shell command or test,
      querying a database, or calling an API or MCP server.

* **Observe:** 
    - Inspects what came back (success, error message, new data) and feeds that back into the next
      cycle.

---

### How an AI Agent Differs from Adjacent Terms

People often lump chatbots, workflows, and agents together, even though they behave very differently in
practice:


| System Type | How It Works | Best Fit |
| --- | --- | --- |
| **Chatbot** | Takes one prompt/turn and replies directly from model knowledge or provided text. | Q&A, drafting, brainstorming, single-turn explanations. |
| **Workflow** | Runs models and tools along a **predefined, fixed sequence** written by a developer. | Repeatable pipelines where the steps and branches are known ahead of time. |
| **AI Agent** | **Dynamically chooses steps and tools** based on intermediate results and environment feedback. | Multi-step tasks where the exact path depends on what tools return mid-way (debugging, research, multi-system triage). |

---

### Essential Boundaries of a Real Agent

Calling something an "agent" does not mean it has infinite autonomy or zero supervision:

* **Autonomy is a spectrum:** 
    - Agents can run mostly unattended on sandboxed tasks (like running local tests) or pause for human
      approval before high-stakes actions (like sending external messages, modifying production data, or
      spending money).

* **Errors can compound:** 
    - A small misread result on step 2 can turn into a bigger mistake on step 9 unless there are checks,
      logs, and clear stopping conditions.

* **Simpler is often better:** 
    - When a single prompt or fixed workflow solves the problem reliably, adding an agent loop adds cost,
      latency, and debugging complexity for little gain.

With `SKILL.md` (how guidance is packaged) and AI agents (how a tool-using loop executes tasks) clear, we have a solid shared baseline before diving into how they fit together in real workflows.


------

## Opencode: 

Starting with **OpenCode** (`anomalyco/opencode`) before spending money on extra tools or subscriptions is a
very sensible way to build a clear picture.

- In general, you can use **any AI agent that supports your preferred models and workflows**. 
- OpenCode is an open-source coding agent available across terminal, desktop, and web interfaces that lets
  you connect to many model providers (including free starter models, existing subscriptions, or
  custom/local providers) rather than locking you into a single vendor.

### Why OpenCode Is a Good Baseline Before Buying Anything

* **Model flexibility:** 
    - You can test how different models behave inside an agent loop without switching your whole agent setup.

* **Low-cost starting point:** 
    - You can start with free built-in models or existing accounts/keys before deciding whether paid tiers
      or specific models are worth paying for.

* **Full agent primitives in one place:** 
    - It natively supports **agents/subagents** (`build`, `plan`, or custom agents), **MCP servers**, **plugins**, **custom commands**, and **`SKILL.md` skills** giving a hands-on exposure to the core concepts related to working with AIAgents.

### How to Get a Clear Picture Without Overbuying

1. **Test one real workflow end-to-end first:** 
    - Pick a concrete task (like exploring a codebase in read-only mode, running tests, or following a
      `SKILL.md` guide) so you see where the *agent loop* helps versus where *model capability* is the
      bottleneck.

2. **Watch where friction or cost actually comes from:** 
    - Notice whether issues come from unclear instructions (`AGENTS.md` / `SKILL.md`), missing tools
      (MCP/commands), permission prompts, or weak model reasoning.

3. **Compare only after seeing your bottlenecks:** 
    - Once you know what tasks you actually run every day, you can judge whether another agent, local
      hardware, or a paid model plan solves a real limit—or if your current setup already covers it.


---------------------------

## Concepts / Protocols / Runtime mechanisms associated with AIAgents:

Working with AI agents introduces a whole vocabulary of files, protocols, and runtime mechanisms. Once you
get past the hype, these pieces map cleanly to specific jobs in an agent's stack.

---

### 1. The Core Terminology & Concepts You Will Keep Seeing

* **`AGENTS.md` (House Rules / Repo Context):** 
    - A Markdown file (often placed at the root of a project or user config) that gives standing facts,
      conventions, build/test commands, and boundaries for that workspace. Agents typically load it into
      context at the start of a session so they do not guess project conventions.

* **`SKILL.md` / Agent Skills (On-Demand Playbooks):** 
    - A folder containing a `SKILL.md` file (with metadata frontmatter and instructions) plus optional
      scripts, templates, or reference docs. Unlike `AGENTS.md`, skills are **loaded on demand** only when a
      task matches what the skill covers saving context tokens until needed.

* **MCP — Model Context Protocol (Tool & Data Connection):** 
    - A protocol that connects an agent to external systems, data sources, and executable tools (such as
      databases, issue trackers, browsers, or APIs) through standardized servers.

* **Subagents (Isolated Worker Contexts):** 
    - Specialized or delegated agent instances that run a subtask in their **own separate context window**
      and return a summary/result to the main agent. Useful so a noisy log search or deep research pass does
      not fill up the main thread.

* **Hooks, Permissions & Sandboxes (Deterministic Guardrails):** 
    - Prompts and Markdown files *guide* a model, but a model can still overlook or misread an instruction.
      **Hooks** (event triggers like pre/post-tool scripts), **permission/deny rules**, and **sandboxes**
      enforce hard boundaries—like blocking dangerous commands or isolating code execution.

* **Context Window & Compaction / Memory:** 
    - The model's active working memory per turn. Long agent loops fill it up quickly with file reads, tool
      outputs, and errors, so runtimes summarize ("compact") older turns or retrieve notes from files/memory
      stores.

* **Agent-to-Agent Protocols (e.g., A2A):** 
    - Standards focused on letting *independent* agents discover capabilities, delegate tasks, and exchange
      status updates across different systems or runtimes rather than just inside one local loop.

#### How They Fit Together at a Glance

| Piece | What It Solves | When It Applies |
| --- | --- | --- |
| **`AGENTS.md`** | "What are the project rules, layout, and commands here?" | Across sessions in that repo/scope. |
| **`SKILL.md`** | "How do I execute this specific workflow or use this domain/tool?" | Loaded dynamically when the task matches. |
| **MCP** | "How do I read live data or call external tools safely?" | Whenever a tool/resource integration is exposed. |
| **Subagents** | "How do I do heavy exploration without cluttering the main chat?" | Delegated subtasks needing isolated context. |
| **Hooks & Permissions** | "What must be enforced mechanically regardless of model behavior?" | Every tool call, file write, or shell command. |

---

### 2. Are These Common Across All AI Agents—and Are There Open Standards?

**No single set of terms is universal across every agent on earth**, because some tools use different names
or skip certain layers. However, **the underlying patterns are converging**, and several major pieces now
have **open specifications and open-source/foundation backing** rather than being locked to one proprietary
app:

* **Open specifications & foundation governance:** 
    - Specifications like **Agent Skills** (`SKILL.md` format), **`AGENTS.md`**, **MCP**, and **A2A** have
      emerged as open/community or foundation-stewarded standards (including under the Linux Foundation's
      **Agentic AI Foundation**) so tools, instructions, and agents are not trapped inside a single vendor's
      proprietary format.

* **How standards vs. implementations work:** 
    - In practice, **open formats/protocols often appear first as a practical convention or spec**, and
      individual agents (like OpenCode, Claude Code, Cursor, or others) implement them with varying degrees
      of strictness, extra fields, or custom UI features.

* **Where differences still show up:** 
    - Even when two agents both support `SKILL.md` or MCP, they can differ in how skills are
      discovered/triggered, how permissions are prompted, what hook events exist, and how context compaction
      works.

---

### 3. Which Direction Is This Headed?

The ecosystem is shifting from **"clever one off prompts"** toward **portable, verifiable, and governed
agent infrastructure**:

1. **Portability over lock-in:** 
    - Teams want instructions (`AGENTS.md`, `SKILL.md`), tool connections (MCP), and model endpoints to stay
      reusable even if they swap models or agent interfaces.

2. **Progressive context & bundled code:** 
    - Instead of stuffing huge manuals into prompts, agents are leaning on lazy loading (`SKILL.md` +
      reference docs) and deterministic scripts so code does heavy lifting without bloating context tokens.

3. **Deterministic guardrails & sandboxing:** 
    - As agents take on longer multi step tasks, reliability relies heavily on sandboxes, permission
      policies, hooks, and tests/evals—treating LLMs as probabilistic planners inside tighter deterministic
      boundaries.


4. **Multi-agent delegation & observability:** 
    - More workflows split work across specialized subagents or remote agents (via protocols like A2A)
      paired with traces, logs, and cost/latency controls so you can see *what* happened and *why* when
      something goes wrong.

Since you are already testing in OpenCode, a great next step is seeing how one concrete repo uses
`AGENTS.md`, a `SKILL.md`, and an MCP server together in practice.

------------------------- 

### Additional Info: 


**ReAct** was not covered in detail earlier, **ReAct** is the **reasoning-and-acting loop pattern** underneath many agents, whereas `AGENTS.md`, `SKILL.md`, and **MCP** are **context, skill playbooks, and tool-connection layers** that run inside or around that loop.

---

### 1. What ReAct Is (and How It Fits)

**ReAct** stands for **Reasoning + Acting**. Rather than forcing a model to answer in one shot or plan
everything blindly upfront, **ReAct** alternates through a cycle:

1. **Thought (Reason):** 
    - The model examines what it knows, what is missing, and what step to take next.

2. **Action (Act):** 
    - It invokes a tool (shell command, file edit, search, database query, or MCP tool) with parameters.

3. **Observation (Observe):** 
    - It reads the tool's output—success, data, or error—and updates its working context.

4. **Repeat or Finish:** 
   - It loops again with the new observation until the goal is reached or a stop/iteration limit triggers.

Modern coding agents and tool using runtimes often implement variations of **ReAct** (sometimes using native
reasoning blocks plus structured tool calls rather than text `"Thought:"` labels), because seeing real tool
outputs between steps helps the model catch errors and course-correct instead of compounding guesses.

---

### 2. REST API vs. MCP: Why Both Exist

**REST APIs should definitely not be ignored**—in fact, they are the backend backbone underneath many MCP
servers and external tools. While a REST API is built for deterministic application code and documented
endpoints, **MCP** wraps or exposes capabilities so a model can discover and invoke them dynamically at
runtime, with descriptions, schemas, and access boundaries suited to an agent loop.

* **REST API:** 
    - Designed for software developers and programs to call known routes/methods with predictable inputs and
      outputs. Raw OpenAPI/REST specs can have dozens or hundreds of endpoints and verbose payloads that
      waste tokens or overwhelm tool selection if dumped straight into a model.

* **MCP (Model Context Protocol):** 
    - Standardizes how an AI host/agent discovers tools, reads resources, and calls actions across different
      clients and servers. Behind the scenes, an MCP server very often calls an existing **REST API** (or
      database/CLI), while filtering fields, enforcing permissions, and giving clear tool descriptions.

* **When to keep a direct REST API vs. use MCP:** 
    - If your own script or service calls an endpoint on a fixed schedule, a normal REST call or script is
      simpler and more deterministic. When an *agent* needs to pick tools dynamically across systems—or you
      want one reusable tool interface across multiple agents—MCP (often backed by REST APIs underneath) is
      the usual bridge.

---

### 3. Other Terms You Will Often Run Into in Articles

As you read more agent architecture posts, these neighboring patterns and terms come up constantly:

* **Plan-and-Execute:** 
    - Generates a multi-step plan upfront before executing steps, trading upfront planning efficiency for
      less adaptability if early steps uncover surprises.

* **Reflexion / Self-Critique:** 
    - Adds an evaluation or reflection pass after an attempt/failure so the agent adjusts its strategy on a
      subsequent try.

* **Function Calling / Tool Use:** 
    - The structured API mechanism where a model outputs a tool name and arguments for the runtime to
      execute, rather than just returning plain text.

* **Human-in-the-Loop (HITL):** 
    - A pause/approval checkpoint before high-risk actions (such as pushing code, deleting files, sending
      messages, or spending money).

* **RAG (Retrieval Augmented Generation):** 
    - Fetching relevant external documents or snippets into context before/during generation to ground
      answers in source material.

* **Evals & Observability / Tracing:** 
    - Automated test suites ("evals") that score agent behavior and traces/logs that record every thought,
      tool call, and observation so you can debug failures.

---

##  How `AGENTS.md`, `SKILL.md`, and MCP Work Together on a Task

Imagine you tell an agent in a repository:

*"Add a new endpoint or feature, update tests, and check against our project docs/issue tracker."*

Here is how those three pieces play distinct roles across the loop:

1. **`AGENTS.md` sets the baseline rules:** 
    - At session start, the agent reads `AGENTS.md` to learn repo layout, naming conventions, how to run
      tests/linters, and boundaries (for example, *"never edit generated files"* or *"always run `npm test`
      before finishing"*).

2. **`SKILL.md` provides the specialized workflow:** 
    - When the task matches a specific workflow (such as creating a migration, writing a release note, or
      working with a specific framework/CLI), the agent loads that `SKILL.md` on demand for step-by-step
      instructions, checklists, and edge cases.

3. **MCP supplies live external actions/data:** 
    - While working through the loop, the agent uses **MCP** tools/resources to inspect live external
      systems—like reading an issue/ticket, checking docs/database state, or querying an external
      API—alongside local file and shell tools.

**In short:** 

   - `AGENTS.md` tells the agent *how this workspace operates*, `SKILL.md` tells it *how to run a specific
     playbook*, **MCP** gives it *standardized access to external tools/data*, and **ReAct (or a similar
     loop)** drives *the step-by-step think → act → observe cycle* that ties them together.

-------

### Step-by-Step Trace: `AGENTS.md` + `SKILL.md` + MCP in One Task

Suppose you give your coding agent this task in a repo:

> *"Implement `GET /v1/invoices/{id}/summary` based on issue `INV-408` and our API conventions, then run the
> relevant tests."*

Here is how the pieces interact across the loop:

1. **Session Start   `AGENTS.md` Loads Repo Rules:**

The agent reads `AGENTS.md` at the root of the repository and learns:
* Use `TypeScript` strict mode and `zod` for request/response validation.
* Run `npm test -- --filter invoices` rather than the full test suite during iteration.
* Do not modify generated client types in `src/generated/`.


2. **Turn 1 (Reason & Act via MCP)   Fetch Issue Context:**

The agent sees issue key `INV-408`. Instead of guessing requirements, it calls an **MCP tool** (for example,
`issues.get_issue` with `{"key": "INV-408"}`).

* *Observation:* 
    - The MCP server returns the acceptance criteria, required fields (`invoiceId`, `status`, `totalCents`,
      `currency`), and `404` behavior and behind the scenes that MCP server may have called an internal
      issue-tracker **REST API**.

3. **Turn 2 (Reason & Act via Skill)   Load `SKILL.md` for Endpoint Creation:**

The agent notices its `api-endpoint` skill matches creating a new HTTP route. Following progressive
disclosure, it loads `skills/api-endpoint/SKILL.md` (and a reference schema checklist).

* *Observation:* 
    - The skill specifies exact route registration order, error response shape, auth middleware placement,
      and test file naming.

4. **Turn 3 (Reason & Act via Local Tools)  Inspect & Edit Code:**

Combining `AGENTS.md` conventions, `INV-408` requirements from MCP, and the `api-endpoint` skill steps, the
agent inspects the existing route/service/test files and writes the new endpoint handler and
unit/integration tests.

5. **Turn 4 (Reason & Act via Shell + Observe) — Verify & Fix if Needed:**

The agent runs `npm test -- --filter invoices` (from `AGENTS.md`).

* *Observation:* Suppose one test fails because `currency` was omitted on paid invoices. In the next loop
  step, the agent reads the error, updates the handler, re-runs the targeted test command, sees all tests
  pass, and reports a concise summary.

---

### Practical Takeaway for Your OpenCode Setup

Start by wiring up **one read-only MCP server** (such as docs, issue lookup, or git/repo context) and **one
small `SKILL.md`** for a task you do often, while keeping your project rules in `AGENTS.md`. That lets you
see how instructions (`AGENTS.md`), playbooks (`SKILL.md`), external data (`MCP` / underlying `REST APIs`),
and the execution loop reinforce one another before investing in heavier tooling.

-------------

## Minimal example of AGENTS.md and SKILL.md files :

Here is a minimal example for a small `Node.js`/`TypeScript` task-tracker **CLI** project (`taskcli`).

`AGENTS.md` sits at the repository root and sets standing project rules. 

`skills/add-command/SKILL.md` sits in a skill folder and gives step-by-step instructions for adding a new
CLI subcommand only when that task comes up.

---

### 1. Repository Layout

```text
taskcli/
├── AGENTS.md
├── src/
│   ├── cli.ts
│   └── commands/
│       └── list.ts
└── skills/
    └── add-command/
        └── SKILL.md

```

---

### 2. `AGENTS.md` (Standing Repo Rules)

```markdown
# AGENTS.md

## Project Overview
`taskcli` is a small TypeScript CLI for managing local tasks in JSON storage.

## Rules & Conventions
- Use TypeScript strict mode; do not use `any`.
- Keep command handlers in `src/commands/<name>.ts` and register them in `src/cli.ts`.
- Never edit files inside `dist/`.

## Verification
- Run `npm test` after making code changes.
- Run `npm run typecheck` before finishing a task.

```

---

### 3. `skills/add-command/SKILL.md` (On-Demand Workflow)

```markdown
---
name: add-command
description: Adds a new CLI subcommand and unit test to taskcli. Use when asked to create or add a new command.
---

# Add a CLI Command

1. Inspect `src/commands/list.ts` and `src/cli.ts` to match argument parsing and exit-code conventions.
2. Create `src/commands/<name>.ts` exporting a `run<Name>Command(args: string[])` function.
3. Register the subcommand in `src/cli.ts`.
4. Add a unit test covering normal execution and invalid input.
5. Run `npm test` and `npm run typecheck` to confirm everything passes.

```

---

### 4. How They Work Together on a Task

Suppose you ask the agent:

> **"Add a `done` command that marks a task ID as completed."**

1. **Session start:** The agent reads `AGENTS.md` and learns the repo conventions (`src/commands/<name>.ts`,
   registration in `src/cli.ts`, no `any`, don't touch `dist/`, and run `npm test` + `npm run typecheck`).
2. **Skill match:** Because you asked to add a new command, the agent loads `skills/add-command/SKILL.md`
   and follows its 5 steps.
3. **Execution & check:** It creates `src/commands/done.ts`, wires it into `src/cli.ts`, adds a test, and
   runs `npm test` and `npm run typecheck` before reporting back.

You can drop a setup like this straight into a small project in OpenCode and adjust the commands or rules as
your habits settle.

------

## Minimal Rust example of AGENTS.md and SKILL.md files :

Here is a Rust systems-programming ex (`ringlog`, a small lock-free or bounded ring-buffer log collector in
Rust) showing how **`AGENTS.md`** and **`SKILL.md`** divide responsibilities when borrowing, error handling,
and verification gates matter.

---

### 1. Repository Layout

```text
ringlog/
├── AGENTS.md
├── Cargo.toml
├── src/
│   ├── lib.rs
│   └── buffer.rs
└── skills/
    └── add-ring-metric/
        └── SKILL.md

```

---

### 2. `AGENTS.md` (Standing Rust Workspace Rules)

```markdown
# AGENTS.md

## Project Overview
`ringlog` is a Rust library and binary for bounded, low-allocation log ingestion.

## Rules & Conventions
- Prefer idiomatic ownership, slices (`&[u8]`, `&str`), and iterators over unnecessary `.clone()` or heap
  allocations in hot paths.
- Use `thiserror` or explicit `Result<T, RingError>` variants; avoid `.unwrap()` and `.expect()` in library
  code (`src/`).
- Any `unsafe` block requires a `// SAFETY:` comment explaining why invariants hold.

## Verification
- Run `cargo test` after code changes.
- Run `cargo clippy --all-targets -- -D warnings` before finishing.

```

---

### 3. `skills/add-ring-metric/SKILL.md` (On-Demand Systems Workflow)

```markdown
---
name: add-ring-metric
description: Adds a telemetry counter or metric hook to ringlog's ring buffer and tests concurrency/overflow behavior. Use when adding metrics or instrumentation to the buffer.
---

# Add a Ring Buffer Metric

1. Inspect `src/buffer.rs` and `src/lib.rs` to see how buffer state and errors are structured.
2. Add the metric field using `std::sync::atomic` (with an explicit `Ordering` choice) or a clean non-blocking counter API—do not hold locks across I/O or external calls.
3. Add unit tests in `src/buffer.rs` covering normal increments, saturation/capacity limits, and concurrent threads if applicable.
4. Run `cargo test` and `cargo clippy --all-targets -- -D warnings` and fix any warnings.

```

---

### 4. How They Work Together on a Task

Suppose you ask the agent:

> **"Add a `dropped_records` counter when the ring buffer is full and cannot accept a new record."**

1. **Session start (`AGENTS.md`):** The agent loads standing rules—no `.unwrap()` in `src/`, avoid needless
   clones, document any `unsafe` invariants, and run `cargo test` plus `cargo clippy --all-targets -- -D
   warnings`.
2. **Task match (`SKILL.md`):** Because you are adding buffer instrumentation, the agent loads
   `skills/add-ring-metric/SKILL.md` and follows its steps around atomic ordering, non-blocking behavior,
   and edge-case tests.
3. **Compile-time feedback loop:** Rust's compiler (`rustc`), borrow checker, and `clippy` act as built-in
   verification gates inside the agent's loop—catching lifetime/borrowing mismatches or lint warnings before
   the task is marked complete.

With both a CLI example and a Rust systems example in front of you, you are ready to shape `AGENTS.md` and
`SKILL.md` around the actual project you are building.

------

## AGENTS.md SKILL.md : actual project building:


### Quick Details to Share

1. **Project name, stack, and purpose:** 
    - What are you building, and what language(s)/framework(s) or key folders does it use?

2. **Real verification commands:** 
    - How do you run tests, lint, type-check, or build in this project right now? (Only include commands you
      actually run.)

3. **Key boundaries / "do not touch" rules:** 
    - Are there protected directories, generated files, secrets/env rules, or high-risk actions an agent
      should ask about first?

4. **One repeatable task for `SKILL.md`:** Which workflow do you repeat most often (for example, adding an endpoint/feature, writing a test/migration, or debugging a module)?

---

### Starter Skeletons You Can Fill In Immediately

Until you share those details, here is a clean starting shape following the `AGENTS.md` convention and the
Agent Skills (`SKILL.md`) format (`name` and `description` frontmatter + step-by-step body):

#### `AGENTS.md`

```markdown
# AGENTS.md

## Project Overview
<1-3 sentences: what this project does and its main architecture/directories.>

## Commands
- Install / setup: `<your install command>`
- Test: `<your test command>`
- Lint / check / build: `<your check/build commands>`

## Working Rules & Boundaries
- Keep changes scoped to the requested task; explain the plan before large edits.
- Do not modify `<generated or protected paths>`, commit secrets, or alter production/external state without
  confirmation.
- Run relevant verification commands before finishing and report any unverified risks.

```

#### `skills/<workflow-name>/SKILL.md`

```markdown
---
name: <workflow-name>
description: <What this workflow does and when to use it, with clear trigger keywords.>
---

# <Workflow Title>

1. Inspect `<relevant files/modules>` to match existing patterns and conventions.
2. `<Step 2: concrete implementation action and key constraints.>`
3. `<Step 3: add or update targeted tests/checks.>`
4. Run `<verification command>` and confirm clean results before wrapping up.

```

Reply with a few lines about your project and the workflow you want to automate first, and I will draft both
files tailored to it.

-------------
## example real world project:

- [PCIe Observability](https://github.com/daybreakos/rust_ebpf/tree/main/progs/pcie-observability)

-------------

## MCP: 

**MCP (Model Context Protocol)** is an open protocol built on **JSON-RPC 2.0** that standardizes how AI
applications connect to external tools, data sources, and workflows. 

Instead of writing a bespoke integration for every model and every service (databases, issue trackers,
documentation, APIs, local tools), MCP defines a common wire format and capability model.

---

### 1. Core Architecture: Host, Client, and Server

MCP uses a **Host–Client–Server** model:

* **MCP Host:** The AI application or agent runtime itself (such as a coding agent, IDE, or desktop
  assistant). It manages user permissions/consent, coordinates model context, and creates client
  connections.
* **MCP Client:** A connection handler created by the host that maintains a dedicated 1:1 relationship with
  a single MCP server—routing JSON-RPC messages, handling capability negotiation, and keeping server
  boundaries isolated.
* **MCP Server:** A focused program or service that exposes data or actions to clients (for example,
  wrapping a local filesystem, database, or external REST API). Servers do not get visibility into the
  host's full conversation or other servers.

---

### 2. What MCP Servers and Clients Expose (Primitives)

MCP organizes capabilities around **primitives** negotiated during protocol/capability exchange:

#### Server Primitives

* **Tools:** Executable actions the model can invoke (with a name, description, and input schema) and
  receive structured results back. Usually gated by host/user approval when actions have side effects.
* **Resources:** Contextual data or read-only/referenced content (files, records, docs, URIs) that can be
  surfaced to the client/host and optionally subscribed to for updates.
* **Prompts:** Predefined prompt templates (often accepting arguments) that a server can advertise to help
  users or clients kick off common workflows.

#### Client Features & Extensions

* **Elicitation:** Lets a server ask the client/user for extra information or confirmation mid-flow when
  needed.
* **Notifications & Async/Long-Running Extensions:** Supports one-way notifications (such as list/resource
  updates) and extensions like long-running task handles so clients can check status and fetch results later
  without blocking.

---

### 3. Transports: Local vs. Remote

MCP separates the **data/RPC layer** (JSON-RPC 2.0 messages) from the **transport layer**:

* **STDIO:** Launches a local process and communicates over standard input/output. Common for local
  developer tools and CLI-backed servers.
* **HTTP / Streamable HTTP:** Used for remote or networked MCP servers, supporting standard web auth (such
  as OAuth / bearer tokens / headers). *(Earlier HTTP+SSE setups were superseded by Streamable HTTP in MCP's
  2025 spec update.)*

---

### 4. Practical Takeaways When Using MCP in an Agent

* **Design tools for agent clarity, not raw API dumps:** Exposing 80 raw REST endpoints with huge JSON
  payloads wastes context and confuses tool selection. Focused MCP tools with clear descriptions and tight
  schemas work much better.
* **Treat external MCP servers like untrusted boundaries:** Check where a server comes from, scope
  credentials/permissions tightly (read-only first when exploring), and keep human approval on destructive
  or external-side-effect actions.
* **Start small in OpenCode:** Connect one well-scoped MCP server (such as docs, search, or a read-only
  issue/repo tool) so you see how tool schemas, outputs, and context size affect your agent loop before
  adding many servers.

-------------------

## Design a STDIO MCP server 

A small, self-contained **STDIO MCP server** (`notes-mcp`) and how to wire it into **OpenCode**.

Because the server runs over **STDIO**, OpenCode spawns it as a local child process and exchanges
**JSON-RPC** messages over `stdin` and `stdout`. 

A critical rule for STDIO servers is to **never write logs or debug prints to `stdout`** send any logging to
`stderr` so JSON-RPC messages stay clean.

---

### 1. Design a Small STDIO MCP Server (`notes-mcp`)

This server manages local Markdown notes inside a configured directory (`NOTES_DIR`, defaulting to
`./notes`). It exposes:

* **Tool `create_note`:** Creates or updates a `.md` note with a title and body.
* **Tool `search_notes`:** Searches note filenames and text for a query string.
* **Resource `notes://index`:** Returns a quick list of available notes.

#### Project Layout

```text
notes-mcp/
├── pyproject.toml
└── server.py

```

#### `pyproject.toml`

```toml
[project]
name = "notes-mcp"
version = "0.1.0"
requires-python = ">=3.11"
dependencies = [
  "mcp>=1.2.0",
]

```

#### `server.py`

```python
import logging
import os
import re
from pathlib import Path
from mcp.server.fastmcp import FastMCP

# Log to stderr only; stdout carries JSON-RPC frames over STDIO.
logging.basicConfig(level=logging.INFO, stream=sys.stderr if "sys" in globals() else None)
logger = logging.getLogger("notes-mcp")

mcp = FastMCP("notes-mcp")


def _notes_dir() -> Path:
    base = Path(os.environ.get("NOTES_DIR", "./notes")).resolve()
    base.mkdir(parents=True, exist_ok=True)
    return base


def _safe_slug(title: str) -> str:
    slug = re.sub(r"[^a-zA-Z0-9_-]+", "-", title.strip().lower()).strip("-")
    return slug or "untitled"


@mcp.tool()
def create_note(title: str, content: str) -> str:
    """Create or overwrite a Markdown note in NOTES_DIR."""
    root = _notes_dir()
    target = (root / f"{_safe_slug(title)}.md").resolve()
    if root not in target.parents:
        raise ValueError("Invalid note path")
    target.write_text(f"# {title}\n\n{content.strip()}\n", encoding="utf-8")
    return f"Saved note to {target}"


@mcp.tool()
def search_notes(query: str) -> list[dict[str, str]]:
    """Search notes by case-insensitive substring match."""
    root = _notes_dir()
    needle = query.lower()
    matches: list[dict[str, str]] = []
    for path in sorted(root.glob("*.md")):
        text = path.read_text(encoding="utf-8")
        if needle in path.name.lower() or needle in text.lower():
            preview = " ".join(text.splitlines()[:3])[:160]
            matches.append({"file": path.name, "preview": preview})
    return matches


@mcp.resource("notes://index")
def list_notes_resource() -> str:
    """List available Markdown notes in NOTES_DIR."""
    root = _notes_dir()
    files = sorted(p.name for p in root.glob("*.md"))
    return "\n".join(files) if files else "(no notes yet)"


if __name__ == "__main__":
    mcp.run(transport="stdio")

```

*(Note: add `import sys` at the top of `server.py` if you pass `stream=sys.stderr` explicitly to
`logging.basicConfig`.)*

---

### 2. Configure and Test It in OpenCode

In OpenCode, local MCP servers use `"type": "local"` with a `"command"` array (executable first, followed by
arguments), optional `"cwd"`, and optional `"environment"` variables using `{env:VAR}` syntax.

#### Option A: Project Config (`opencode.jsonc` at Repo Root)

Place this in your project root so the local server is scoped to that workspace:

```jsonc
{
  "$schema": "https://opencode.ai/config.json",
  "mcp": {
    "servers": {
      "notes": {
        "type": "local",
        "command": ["uv", "--directory", "/path/to/notes-mcp", "run", "server.py"],
        "environment": {
          "NOTES_DIR": "{env:NOTES_DIR}"
        }
      }
    }
  }
}

```

*(If you do not use `uv`, point `"command"` to your virtualenv Python binary, such as
`["/path/to/notes-mcp/.venv/bin/python", "/path/to/notes-mcp/server.py"]`.)*

#### Option B: Add via CLI

You can also register a local STDIO server from the command line:

```bash opencode mcp add notes --env NOTES_DIR=/tmp/opencode-notes -- uv --directory /path/to/notes-mcp run
server.py

```

#### Verify It Works

1. **Check registered servers:** Run `opencode mcp list` to confirm `notes` is listed.
2. **Test the command standalone first:** Run `uv --directory /path/to/notes-mcp run server.py` directly in
   your terminal to make sure dependencies and paths work before OpenCode spawns it.
3. **Prompt OpenCode to use a tool:** Ask something like *"Create a note titled 'MCP Check' with a 2-bullet
   summary of STDIO transport"* and check that OpenCode invokes `create_note` and writes the `.md` file into
   `NOTES_DIR`.

---

### Quick Guardrails for Local STDIO Servers

* **Keep `stdout` pure:** Any stray `print(...)` on `stdout` can break JSON-RPC parsing.
* **Scope filesystem writes:** Restrict file operations to an explicit directory (like `NOTES_DIR`) and
  sanitize filenames so path traversal is blocked.
* **Treat repo configs carefully:** Project-level MCP configs with `"type": "local"` execute commands on
  your machine—only run configs from repositories you trust.

 -------------------

### Add test to MCP server:

Here is a `pytest` test file (`test_server.py`) for the `notes-mcp` STDIO server that exercises both the
underlying tool/resource functions and a real **end-to-end STDIO client/server round-trip** over
`stdin`/`stdout` (without touching your real notes directory).

---

### 1. Add `pytest` to `pyproject.toml`

Add a dev dependency so you can run tests cleanly inside the `notes-mcp` environment:

```toml
[project]
name = "notes-mcp"
version = "0.1.0"
requires-python = ">=3.11"
dependencies = [
  "mcp>=1.2.0",
]

[dependency-groups]
dev = [
  "pytest>=8.0.0",
]

```

---

### 2. Add `test_server.py`

Save this in `notes-mcp/test_server.py`:

```python
import sys
from pathlib import Path
import pytest
from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

import server


def test_create_search_and_resource_with_isolated_dir(tmp_path: Path, monkeypatch: pytest.MonkeyPatch):
    notes_dir = tmp_path / "notes"
    monkeypatch.setenv("NOTES_DIR", str(notes_dir))

    saved_msg = server.create_note("STDIO Notes", "Runs over stdin and stdout.")
    assert "stdio-notes.md" in saved_msg
    assert (notes_dir / "stdio-notes.md").exists()

    matches = server.search_notes("stdout")
    assert len(matches) == 1
    assert matches[0]["file"] == "stdio-notes.md"

    index_text = server.list_notes_resource()
    assert index_text == "stdio-notes.md"


@pytest.mark.anyio
async def test_stdio_client_server_roundtrip(tmp_path: Path):
    notes_dir = tmp_path / "stdio_notes"
    repo_root = Path(__file__).resolve().parent

    params = StdioServerParameters(
        command=sys.executable,
        args=[str(repo_root / "server.py")],
        env={"NOTES_DIR": str(notes_dir)},
    )

    async with stdio_client(params) as (read_stream, write_stream):
        async with ClientSession(read_stream, write_stream) as session:
            await session.initialize()

            tools = await session.list_tools()
            tool_names = {t.name for t in tools.tools}
            assert {"create_note", "search_notes"}.issubset(tool_names)

            call_res = await session.call_tool(
                "create_note",
                arguments={"title": "Protocol Check", "content": "JSON-RPC works over STDIO."},
            )
            assert not call_res.isError

            search_res = await session.call_tool(
                "search_notes",
                arguments={"query": "JSON-RPC"},
            )
            assert not search_res.isError
            assert "protocol-check.md" in str(search_res.content)

            resource_res = await session.read_resource("notes://index")
            assert "protocol-check.md" in str(resource_res.contents)

```

---

### 3. Run the Tests

Run from `notes-mcp/`:

```bash
uv run pytest

```

*(Or `pytest` directly if `pytest` and `mcp` are installed in your active environment.)*

### Why Testing Both Ways Helps

* **Unit check (`tmp_path` + `monkeypatch`):** Fast and deterministic for verifying slug sanitization, file
  writes, search matching, and `NOTES_DIR` isolation without spawning subprocesses.

* **STDIO round-trip test (`stdio_client` + `ClientSession`):** Verifies the real protocol handshake, tool
  listing/invocation, and resource reading over `stdin`/`stdout`—catching issues like stray `stdout` prints
  that break JSON-RPC framing.

-------------------------

# How to Use AIAgents in work automation/assistance. 

In a **1G 400G SmartNIC software team** inside an IC design house, the right approach is **high-leverage,
tightly bounded adoption**: let AI agents accelerate code navigation, boilerplate, test generation, static
analysis, and architecture/design drafts—while keeping **compilers, static analyzers, lab/hardware testbeds,
profilers, and human domain experts** as the source of truth for timing, registers/DMA behavior, RoCEv2/RDMA
protocol edge cases, and line-rate performance.

Your division leader already set a strong precedent by using an agent to **review and redesign a 3rd-party
solution** for NIC changes. That shows leadership is open to architectural acceleration—and gives you a
natural way to expand from "one-off redesigns" into **repeatable team workflows**.

---

### 1. Where AI Agents Help Most Across 1G–400G NIC Software

Different layers of your stack have different risk profiles and feedback loops:

* **Rust Control Plane, Telemetry & Tooling (`AGENTS.md` + `SKILL.md`):**

Great fit for agents. Rust's compiler and borrow checker catch many memory/lifetime mistakes immediately,
and agents can quickly scaffold CLI tools, netlink/ethtool/devlink wrappers, configuration parsers, and
unit/property tests.

* **Linux Netdev / eBPF / XDP Programs:**

Agents are strong at drafting XDP/TC/eBPF program structure, verifier-friendly bounds checks, map layouts,
and packet-parsing helpers—**but** the eBPF verifier and real traffic/packet-generator tests must judge
validity. At 100G–400G, small instruction or cache-line mistakes matter far more than syntax.

* **RDMA / RoCEv2 & Offload / SmartNIC Datapaths:**

Useful for tracing state machines, queue-pair/CQ/MR lifecycle code, congestion-control/ECN/PFC parameter
plumbing, and summarizing complex specs or 3rd-party stacks. Be cautious letting an agent invent protocol
state transitions, memory-ordering semantics, or hardware descriptor layouts without spec and test
verification.

* **Optimization, Profiling & Testing:**

Agents excel at writing benchmark harnesses, parsing `perf` / flamegraph / packet-capture / test logs,
proposing hypotheses for bottlenecks (cache misses, NUMA cross-talk, ring sizing, IRQ/NAPI tuning,
batching), and generating regression test cases. **Every optimization claim must be measured on target
hardware or a faithful test harness**, never accepted on "looks faster" reasoning.

---

### 2. How to Structure Agent Primitives for a NIC Software Team

Since you have already worked with `AGENTS.md`, `SKILL.md`, and MCP, map them to real team needs:

* **`AGENTS.md` (Hardware & Kernel Guardrails):**

Encode non-negotiables at the repo/directory level: `unsafe` rules and `// SAFETY:` invariants,
kernel/driver API conventions, endianness/alignment/DMA rules, no fabricated register/counter values, and
required build/test/lint checks before finishing.

* **`SKILL.md` (Repeatable Engineering Playbooks):**

Package recurring workflows as skills so everyone gets consistent results:

* *3rd-party code review & adaptation* (building on your division leader's workflow: mapping
  upstream/3rd-party assumptions to your NIC's rings, queues, or offload model).

* *XDP/eBPF program + user-space loader checklist* (verifier bounds, map ABI alignment, graceful
  capability/attach error handling).

* *Benchmark & regression test harness creation* (reproducible test setup, baseline vs. candidate
  comparison, avoiding cherry-picked runs).


* **MCP Servers (Connected to Internal Context Safely):** Connect agents to read-only or controlled sources
  where helpful—such as internal docs/specs, issue trackers, CI/test logs, or local knowledge bases—while
  keeping write/hardware access gated.

---

### 3. A Practical Rollout Approach (Building on the Division Leader's Example)

1. **Standardize what worked in the 3rd-party redesign:** Ask or observe how the division leader structured
   prompts, context, and verification when adapting that 3rd-party solution. Turn the repeatable parts into
   a shared `SKILL.md` and `AGENTS.md` conventions so the whole team benefits.

2. **Start with low-risk, high-signal tasks:** Use agents first on test harnesses, log/trace analysis,
   refactoring user-space Rust code, and drafting design options—tasks where output is easy to verify and
   mistakes are cheap to catch.

3. **Set clear IC/IP and security boundaries early:** In an IC design house, check company policy before
   pasting proprietary RTL/spec details, unpublished silicon errata, or restricted 3rd-party code into
   external model APIs. Prefer approved enterprise/self-hosted or local endpoints where required, and keep
   secrets/keys out of agent context.

4. **Pair every agent change with a hard verification gate:** Require `cargo test` / `clippy` / kernel or
   eBPF builds, verifier checks, or lab/CI test runs—and treat "agent says it's optimal" as a hypothesis
   until profiled.

---

### What to Watch Out For in NIC Work

* **Plausible-sounding hardware/kernel assumptions:** Models can smoothly hallucinate kernel helper
  behavior, driver hooks, or NIC offload details. Always verify against kernel headers, docs, and actual
  hardware/tests.
* **Micro-optimization blindness:** At 100G–400G, performance lives in memory layout, batching, cache
  locality, interrupts, and DMA/PCIe behavior—not just clean-looking code.


-----------

## Design a 3rd party NIC code review SKILL.md 

Here is a `SKILL.md` workflow for reviewing and adapting third-party networking or SmartNIC code in a
Linux/Rust/eBPF/RDMA codebase, building on the precedent set by your division leader.

---

### `skills/review-3p-nic-code/SKILL.md`

```markdown
---
name: review-3p-nic-code
description: >
  Review, audit, and adapt third-party or upstream networking/NIC code (Rust,
  C/kernel, eBPF/XDP, RDMA/RoCEv2) for 1G-400G SmartNIC software. Load when
  evaluating an external library, driver/stack patch, or redesigning 3rd-party
  code to fit internal hardware and repo invariants.
metadata:
  domain: nic-networking
---

# Review and Adapt 3rd-Party NIC Code

Read `AGENTS.md` first for repository rules, build commands, and hardware/safety
guardrails. Never treat external code or model claims about hardware/kernel
behavior as verified without checking sources, builds, or tests.

## 1. Establish Provenance & Constraints

- Record the exact source, version/commit, and license of the 3rd-party code.
  Flag license or IP/confidentiality incompatibilities before integrating.
- Identify the target layer(s): control plane/Rust tooling, netdev/eBPF/XDP,
  RDMA/RoCEv2 transport/offload, or profiling/test harnesses.
- List mismatches against local architecture (queue/ring model, NUMA/IRQ
  assumptions, kernel version/verifier limits, endianness/alignment, missing
  hardware features, or unsupported link speeds up to 400G).

## 2. Audit Correctness, Safety, and Performance Risks

- **Memory & concurrency:** Check lifetimes, ownership, `unsafe` blocks and
  `// SAFETY:` invariants, atomics/memory ordering, locks in hot/interrupt
  paths, and DMA/buffer ownership rules.
- **Protocol & state edge cases:** For RoCEv2/RDMA, XDP/eBPF, or netdev paths,
  check packet bounds/verifier rules, error/retry/timeout paths, congestion
  control assumptions, and partial/out-of-order/rollover states.
- **High-speed datapath impact (1G-400G):** Flag per-packet allocations or
  locks, cache-line bouncing, cross-NUMA access, batching regressions, and
  unbounded work in fast paths.
- **Telemetry & error honesty:** Ensure missing hardware/counter support stays
  explicit (`N/A` or error status) rather than silently faking values.

## 3. Redesign / Adapt in Bounded Slices

- Prefer wrapping, isolating, or adapting clean interfaces over massive
  untested rewrites. Keep changes scoped to the target NIC integration.
- Align public/wire/ABI structs, config options, and error types with `AGENTS.md`
  and existing repo conventions.
- Do not invent register offsets, hardware behavior, or kernel symbol/helper
  semantics; mark anything unconfirmed in code comments or review notes.

## 4. Verify & Report Findings

- Run repository build, test, and lint checks required by `AGENTS.md` (such as
  `cargo test`, `cargo clippy`, `cargo fmt --check`, or eBPF/kernel build checks).
- Add targeted unit or synthetic/harness tests for the adapted logic and edge
  cases.
- Present the review as:
  1. **Compatibility & Risk Findings** (ordered by severity, with file/symbol references).
  2. **Recommended Adaptation / Redesign Plan** (concrete changes and trade-offs).
  3. **Verification Status** (what passed, what was not run, and what requires hardware/lab testing).

```

---

### How to Use This Alongside Your Division Leader's Example

* **Before porting:** Run an agent in a read-only/review pass with this skill to map where the 3rd-party
  assumptions clash with your 1G–400G NIC model.
* **During redesign:** Keep each adaptation slice small so you can inspect diffs and verify
  compiler/test/lab results step by step.

-----------

## Plan a agent workflow for Lprofiling/benchmarking 

At 1G–400G line rates, an AI agent can quickly write benchmark harnesses, parse profiling output, and
suggest hypotheses—but **a speedup claim is never valid until measured on a controlled target with
reproducible configuration and verified counters**. On high-speed NICs, throughput and tail latency depend
heavily on IRQ/queue affinity, NUMA placement, interrupt coalescing, ring sizing, eBPF/XDP attach mode and
map lookups, and CPU/power states—not just code syntax.

---

### 1. Core Rule: Never Trust an Unverified Speedup

Treat an agent's performance claim as **invalid** unless all four hold:

1. **Apples-to-apples environment:** Identical kernel/driver/firmware versions, link speed, frame/payload
   sizes, queue/IRQ layout, NUMA pinning, and power/C-state/governor settings between baseline and
   candidate.
2. **Real bottleneck check:** Confirm whether the workload was NIC/PCIe/ring-bound, CPU/IRQ-bound, or
   generator/client-bound (for example, a traffic generator or socket loop saturating before the NIC or eBPF
   path does).
3. **Packet-rate + tail-latency + drop accounting:** Measure packets per second (Mpps) and throughput
   alongside drops/errors (`ethtool -S`, `/proc/net/softnet_stat`, `tc -s`, or XDP/ring-buffer drop
   counters) and latency percentiles (p50/p99/p99.99), since batching or coalescing can raise throughput
   while hurting tail latency.
4. **Repeatability & variance:** Run multiple trials (not a single warm/cold run) and report medians/spread
   rather than cherry-picked peaks.

---

### 2. Five-Stage Agent Workflow for Profiling, Benchmarks & Test Harnesses

#### Stage 1: Snapshot & Lock the Environment

Have the agent capture and print a **benchmark metadata manifest** before changing code—and require baseline
vs. candidate runs to match it:

* Link speed, duplex, driver, firmware, and ring/coalescing/RSS settings (`ethtool`, `ethtool -i`, `ethtool
  -g`, `ethtool -c`).
* NUMA topology, IRQ/CPU affinity, CPU frequency/power/C-state settings, and kernel version.
* For XDP/eBPF: confirm driver vs. generic/SKB attach mode (`ip link`), JIT status, and map/verifier
  behavior.

#### Stage 2: Build Deterministic Harnesses (Local First, Lab/Target Second)

* **Fast local/CI harnesses:** Use synthetic test fixtures, mock/sysfs trees, unit/integration tests, and
  `pktgen` or `xdp-bench` where appropriate so the agent can iterate rapidly without touching shared lab
  hardware.
* **Target 1G–400G harnesses:** Have the agent generate repeatable benchmark scripts (e.g., `iperf3`,
  packet/RDMA/RoCEv2 test runs, fixed duration/packet counts, pinned cores) that output machine-readable
  logs so results are compared systematically rather than eyeballed.

#### Stage 3: Profile Before Optimizing

Ask the agent to collect **evidence** rather than guessing optimizations:

* CPU/hot-path symbols and off-CPU/lock/cache clues (`perf`, flamegraphs, `bpftrace` / `bpftool`).
* Queue/drop/softirq counters (`ethtool -S`, `/proc/net/softnet_stat`, `ip -s link`) so you know *where*
  packets stall or drop.
* Require the agent to state a **testable hypothesis** (e.g., *"reducing per-packet map hash/LPM lookups or
  aligning per-CPU counters to cache lines will lower cycles/packet under small-packet load"*) before
  editing code.

#### Stage 4: Make One Scoped Change at a Time

* Keep each optimization attempt narrow (one struct layout, map type, batching/ring change, or affinity rule
  per run) so cause and effect stay clear.
* Enforce safety and correctness invariants in parallel: no bounds/verifier regressions, no `unsafe` without
  `// SAFETY:` comments, no fabricated counters (`N/A` when unavailable), and clean `cargo test` / `clippy`
  / build checks.

#### Stage 5: Re-Verify, Diff Metrics, and Reject False Wins

* Re-run the exact same benchmark harness for **Baseline → Candidate → Baseline** (checking for thermal
  throttling or drift).
* Have the agent produce a **before/after table** covering throughput/Mpps, drops/errors, latency
  percentiles, and any trade-offs (e.g., higher latency from larger batching/coalescing, or extra
  memory/complexity).
* If gains are within run-to-run noise or introduce drops/complexity not justified by the numbers, **revert
  or discard** the change instead of keeping speculative tweaks.

---

### 3. Suggested `SKILL.md` Structure for This Workflow

If you codify this into `skills/nic-perf-bench/SKILL.md`, give it four clear sections:

1. **Baseline & Environment Lock:** Record NIC/driver/FW, NUMA/IRQ/CPU state, and XDP/eBPF attach mode
before any run.
2. **Hypothesis & Harness:** State what bottleneck is targeted, what metric/counter proves improvement, and
run a reproducible test script.
3. **Single-Change Experiment Loop:** Apply one bounded change, run standard build/unit/verifier checks, and
collect multi-run numbers + drops/percentiles.
4. **Verification Gate:** Reject unverified speedups; label any unmeasured or lab-pending claim explicitly
as unverified.

----------------

## Draft the profiling and benchmark SKILL.md

`SKILL.md` for Linux NIC profiling, benchmarking, and test harnesses, followed by concrete `AGENTS.md`
guardrails for **XDP/eBPF** and **RoCEv2/RDMA** on 1G–400G SmartNICs.

---

### 1. Profiling & Benchmark Workflow (`skills/nic-perf-bench/SKILL.md`)

```markdown
---
name: nic-perf-bench
description: >
  Profile, benchmark, and build repeatable test harnesses for 1G-400G Linux
  NIC/SmartNIC software (Rust, eBPF/XDP, RDMA/RoCEv2, netdev) without
  accepting unverified speedup claims. Load when investigating bottlenecks,
  running benchmarks, or adding performance/regression tests.
metadata:
  domain: nic-perf-testing
---

# NIC Profiling, Benchmarks & Test Harnesses

Read `AGENTS.md` first for workspace rules, build commands, and hardware/safety
guardrails. Never claim a speedup or optimization win unless backed by
reproducible measurements, drop/error accounting, and controlled comparison.

## 1. Snapshot Baseline Environment

Before changing code or declaring a baseline, capture and record:
- **NIC & stack:** link speed/duplex, driver, firmware, ring sizes (`ethtool -g`),
  coalescing (`ethtool -c`), RSS/queue counts, and offload states (`ethtool -k`).
- **Host & datapath placement:** kernel version, NUMA topology, IRQ/CPU core
  pinning, CPU frequency governor/C-states, and XDP/eBPF attach mode
  (driver vs. generic/SKB) or RDMA device/GID/QP configuration.
- **Test scope:** packet/message sizes, concurrency/flows, duration, and
  whether the run is local/synthetic or on target 1G-400G hardware.

## 2. Measure Before Changing Code

- Collect bottleneck and loss evidence first: CPU/hot-path profiles (`perf`,
  flamegraphs), eBPF/NIC stats (`bpftool`, `ethtool -S`), softirq/drop counters
  (`/proc/net/softnet_stat`, `ip -s link`, `tc -s`), or RDMA/RoCEv2 counters.
- Verify the bottleneck is actually in the target component rather than a
  saturated traffic generator, under-provisioned queues, or unpinned cores.
- State a concrete **hypothesis** naming the suspected cost (e.g., cache-line
  contention, map lookup overhead, per-packet allocation, or lock wait) and
  which exact metric will prove improvement.

## 3. Build Reproducible Harnesses & Run Controlled Trials

- Put repeatable benchmark/test harnesses in the repo so anyone can rerun
  the exact workload; keep unprivileged unit/synthetic/mock tests separate from
  root/CAP_BPF/hardware/lab tests.
- Change **one variable at a time** between baseline and candidate.
- Run multiple trials (e.g., Baseline -> Candidate -> Baseline) rather than a
  single run, and record median/spread across:
  1. Throughput (Gbps) and packet/message rate (Mpps / ops/s).
  2. Drops, retries, errors, and verifier/attach/counter health.
  3. Latency percentiles (p50, p99, p99.9+) where applicable.

## 4. Enforce the Speedup & Verification Gate

- Run standard repository checks (`cargo test`, `cargo clippy`, `cargo fmt --check`,
  or required kernel/eBPF builds) and note anything skipped due to environment
  or hardware limits.
- **Reject or revert** changes that do not show a real improvement beyond run
  noise or that trade away correctness, tail latency, or drop behavior without
  explicit approval.
- Report results with a clear **Baseline vs. Candidate** summary, measured
  trade-offs, and explicit labels for any **unverified / lab-pending** claims.

```

---

### 2. `AGENTS.md` Guardrails for XDP/eBPF and RoCEv2/RDMA

Drop these rules into your `AGENTS.md` (and adapt file/crate names to your repo) so agents respect
packet-processing, verifier, and transport invariants automatically:

```markdown
## XDP / eBPF Guardrails

- **Verifier & packet bounds:** Every packet/header access must satisfy
  explicit bounds checks (`data + len <= data_end`) before dereferencing;
  avoid unbounded loops and keep stack usage minimal.
- **Datapath discipline:** Keep XDP/eBPF hot paths lean—avoid unnecessary map
  lookups per packet, expensive helpers, or heavy work inside fast paths;
  prefer per-CPU maps/counters where appropriate and guard against concurrent
  map updates or truncation/loss in ring/perf buffers.
- **ABI & capability honesty:** Keep shared kernel/user structs (`#[repr(C)]`,
  explicit alignment/endianness, no `unsafe` transmute mismatches) in sync.
  Never assume root/`CAP_BPF`/`CAP_PERFMON`, specific kernel helpers, or
  driver-mode XDP support; report attach or capability failures explicitly
  and keep unit/synthetic tests runnable without privileges.

## RoCEv2 / RDMA Guardrails

- **Transport & memory-ordering safety:** Never guess RDMA/RoCEv2 state
  transitions, QP/CQ/MR lifecycle rules, completion ordering, or memory
  barriers/fences; verify against specifications, driver/verbs/RDMA APIs,
  and tests.
- **Wire, alignment & endianness:** Enforce explicit network/wire byte order
  and struct layout/alignment on headers, descriptors, and buffers.
- **Error, retry & congestion paths:** Handle retries, timeouts, PSN/sequence
  edge cases, CQ error completions, and congestion/ECN/PFC behavior explicitly
  rather than assuming lossless happy-path delivery.
- **No fabricated metrics:** Report missing NIC/RDMA/RoCEv2 counters or
  unsupported offload capabilities as `N/A` or unavailable—never synthesize
  values.

```

---

### How This Fits Together in Practice

* **`AGENTS.md`** blocks unsafe shortcuts (missing bounds checks, guessed RDMA state transitions, unverified
  capability assumptions, or faked counters) on every task.
* **`nic-perf-bench` (`SKILL.md`)** forces a structured experiment loop whenever someone asks to "optimize"
  or "benchmark" a 1G–400G path—keeping false speedups out of your codebase.

-----------------

## Verification, Integration, and Accountability :

When AI agents generate code and diffs much faster than humans can verify them, **writing code stops being
the main bottleneck—verification, integration, and accountability become the constraint**. Industry data
shows that even when teams produce more commits and PRs with AI, review queues, review time, and rework can
climb if verification capacity and workflows aren't adapted alongside generation.

In a **1G–400G SmartNIC software team**, that gap is even sharper because "it compiles and passes a unit
test" is far from proving datapath safety, RDMA/RoCEv2 correctness, eBPF verifier compliance, or line-rate
performance.

---

### 1. How the Bottleneck Shifts

* **Generation is cheap; trust is expensive:** Agents can draft modules, wrappers, and test scaffolding
  quickly, but plausible-looking code can hide subtle race conditions, wrong memory ordering, bad
  bounds/verifier logic, or line-rate regressions.
* **Review fatigue is a real failure mode:** If engineers are flooded with large, frequent agent-generated
  changes, rubber-stamping or missing subtle flaws becomes a risk.
* **Automation must carry the first-pass load:** Humans cannot manually inspect every line at high volume;
  automated gates (compilers, linters, verifiers, unit/synthetic tests, and lab harnesses) must filter out
  obvious defects before human review starts.

---

### 2. What Engineers Are Left to Carry Out

Rather than typing every line from scratch, engineers shift toward **specifying, bounding, verifying, and
owning risk**:

* **Problem framing & acceptance criteria:** Turning vague feature requests or hardware/protocol changes
  into clear requirements, invariants, failure modes, and "done" criteria.
* **Architecture & boundary design:** Deciding module boundaries, ring/queue/buffer ownership, ABI layouts,
  and where hardware/kernel/user-space responsibilities split.
* **Test & harness design (especially adversarial/edge cases):** Writing unit tests, synthetic fixtures,
  fault/drop/rollover tests, and reproducible benchmark/lab harnesses—and catching when an agent weakens or
  games a test.
* **High-signal code & diff review:** Focusing human attention on concurrency, `unsafe` invariants, protocol
  state transitions, security/IP boundaries, and datapath impact rather than formatting or boilerplate.
* **Hardware, lab & incident debugging:** Investigating real NIC behavior, packet drops, tail latency,
  verifier rejections, or field/lab anomalies where simulated or static reasoning isn't enough.

---

### 3. What Engineering Managers Are Left to Carry Out

Managers shift from tracking "how much code or how many PRs shipped" to **protecting verification bandwidth,
risk tiering, and team sustainability**:

* **Balance generation velocity against review & lab capacity:** Watch review queue times, rework/churn, and
  lab/testbed contention—not just PR or commit counts. A team can easily outrun its reviewers and shared NIC
  testbeds.
* **Enforce risk-tiered verification:** Not every change needs the same ceremony. Low-risk tooling or docs
  can use lighter gates; core datapath, eBPF/XDP, RDMA/RoCEv2, or hardware-facing changes require strict
  review, test evidence, and lab sign-off.
* **Keep changes small and reviewable:** Encourage scoped slices and clear PR/change hygiene so reviewers
  aren't facing huge, sprawling diffs.
* **Invest in verification infrastructure & shared skills:** Allocate time and budget to CI speed, synthetic
  test environments, benchmark repeatability, and shared `AGENTS.md` / `SKILL.md` playbooks—replicating what
  worked in your division leader's 3rd-party redesign across the team.
* **Set governance, IP/security rules, and accountability:** Define what code/specs can be shared with AI
  tools, when human sign-off is mandatory, and make clear that **the engineer/team merging the code owns
  correctness and production/lab impact**.

---

### 4. Practical Rule of Thumb for Your Team

Let agents accelerate **drafting, exploration, and test/harness creation**, keep **automated checks** as the
tireless first filter, and reserve **human engineering judgment** for architecture, subtle protocol/hardware
edge cases, performance proof, and final sign-off.

----------

## lightweight PR & verification checklist :

Here is a practical PR review and verification checklist tailored to a **1G–400G SmartNIC software team**
(Rust, Linux netdev/eBPF/XDP, RDMA/RoCEv2, telemetry/tooling) using AI coding agents. It separates
**baseline checks required for every PR** from **tiered verification** so high-risk datapath/protocol
changes get thorough scrutiny without slowing down low-risk tooling or docs.

---

### 1. Baseline Checklist (Every PR, Regardless of Risk)

* **Scope & diff hygiene:** Changes match the requested task, avoid unrelated refactors or giant
  AI-generated dumps, and keep `unsafe` blocks minimal with explicit `// SAFETY:` comments.
* **No silent fabrication or swallowed errors:** Missing hardware counters/sensors/capabilities surface as
  `N/A` or explicit error/unavailable states—never faked numbers or silently ignored failures.
* **IP, license & secret safety:** No proprietary specs/errata/restricted code leaked into prompts or
  commits, license headers/rules are intact, and no secrets/keys/tokens are included.
* **Automated gates passed:** Compiler, linter, formatter, and unit/synthetic tests run cleanly (e.g.,
  `cargo test`, `cargo clippy`, `cargo fmt --check`, and relevant build scripts), with any skipped checks
  explicitly noted.
* **Test integrity verified:** Tests actually assert meaningful behavior and edge cases rather than
  weakening assertions, mocking away real failure modes, or passing only because of permissive stubs.

---

### 2. Risk Tiers: Low-Risk vs. High-Risk Changes

| Dimension | Low-Risk Changes | High-Risk Changes |
| --- | --- | --- |
| **Examples** | CLI flags/formatting, TOML/config defaults, docs/comments, non-hot-path telemetry/dashboard rendering, synthetic test fixtures, isolated non-critical tools | eBPF/XDP programs or kernel hooks, RoCEv2/RDMA state/QP/CQ/MR/CC/error paths, ring/DMA/buffer/IRQ/NAPI/batching logic, shared kernel-user ABI structs, "performance optimization" PRs |
| **Primary Failure Mode** | Minor CLI/config UX bug, stale doc, or cosmetic display issue | Verifier rejection, packet loss/drops, deadlock/race/memory corruption, protocol stall/error storm, or latency/throughput regression at 1G–400G |
| **Required Depth** | Fast automated checks + focused diff spot-check | Full invariant audit, adversarial/edge-case tests, and lab/benchmark evidence where applicable |

---

### 3. Low-Risk PR Checklist (Fast Path)

* **Interface & config compatibility:** Defaults, validation rules, and CLI/config options remain
  backward-compatible or clearly documented.
* **Graceful degradation:** Missing files, unprivileged environments, or absent optional features still fail
  cleanly without panics.
* **Focused human spot-check:** Reviewer checks key logic and new tests without spending time line-by-line
  on boilerplate or formatting.

---

### 4. High-Risk PR Checklist (Strict Gate)

* **Kernel / eBPF / XDP safety:**
* Packet/header accesses have explicit bounds checks (`data + len <= data_end`), bounded loops, and safe
  stack/map usage.
* Kernel-user shared structs/ABIs (`#[repr(C)]`, alignment, endianness, size/tag constants) match on both
  sides.
* Attach/capability failures (`CAP_BPF`, `CAP_PERFMON`, kernel symbol or driver/XDP mode differences) are
  handled non-fatally and reported accurately.


* **RDMA / RoCEv2 & concurrency correctness:**
* Queue/ring/descriptor ownership, atomics/memory ordering, lock scopes, and error/retry/timeout/rollover
  paths are checked against specs and existing drivers.
* Hot/interrupt/datapath code avoids per-packet allocations, blocking/locks in bad contexts, or unnecessary
  cross-NUMA/cache-line bounce.


* **Verification & speedup proof (when claiming perf gains):**
* Targeted unit + synthetic/edge-case tests cover boundary, error, and rollover cases.
* Any throughput/latency/optimization claim includes baseline-vs.-candidate runs on matching
  config/environment, tracking **Gbps/Mpps, drops/errors, and latency percentiles (p50/p99/p99.9+)**—with
  unmeasured lab items marked explicitly as pending.


* **Named human sign-off:** At least one domain-qualified engineer reviews the critical path/risks and
  explicitly signs off on correctness and trade-offs.

---

### How to Adopt This Without Friction

* **Paste the relevant tier into your PR template** so authors attach the exact verification evidence
  reviewers expect.
* **Treat "AI-assisted" as neutral on trust:** A fast AI draft still has to clear the same risk bar—the
  checklist simply tells reviewers *where* to spend their scarce attention.

-----------

### Draft ready to use pull_request_template.md

Draft a ready-to-use .github/pull_request_template.md using this low-risk vs. high-risk NIC checklist.

```markdown
## Summary

<!-- Describe what this PR changes, why it is needed, and which layer(s) it touches
     (e.g., Rust user-space/telemetry, eBPF/XDP, RDMA/RoCEv2, test harness, docs). -->

## Risk Tier

Select one:

- [ ] **Low-Risk:** CLI/config/defaults, docs/comments, non-hot-path rendering/tooling, synthetic fixtures, or isolated non-critical changes.
- [ ] **High-Risk:** eBPF/XDP programs or hooks, RoCEv2/RDMA state/QP/CQ/MR/CC/error paths, ring/DMA/buffer/IRQ/NAPI/batching logic, shared kernel-user ABI structs, or any "performance optimization" change.

---

## Baseline Checklist (Required for All PRs)

- [ ] **Scope & diff hygiene:** Changes are scoped to the task, free of unrelated refactors/blobs, and keep `unsafe` minimal with explicit `// SAFETY:` comments.
- [ ] **Honest telemetry & errors:** Missing hardware counters/sensors/capabilities surface as `N/A` or explicit unavailable/error states—never faked or silently swallowed.
- [ ] **IP, license & secret safety:** No proprietary specs/errata/restricted code leaked into prompts or commits, license headers/rules are intact, and no secrets/keys/tokens are included.
- [ ] **Automated checks run:** Relevant build, lint, format, and unit/synthetic tests pass (e.g., `cargo test`, `cargo clippy --all-targets`, `cargo fmt --check`, eBPF/kernel builds), with any skipped checks noted below.
- [ ] **Test integrity:** Tests assert real behavior and edge cases without weakening assertions or masking failure modes.

---

## Low-Risk Checklist (Complete if Low-Risk)

- [ ] **Compatibility:** Config keys/defaults, CLI flags, and public interfaces stay compatible or are documented.
- [ ] **Graceful fallback:** Missing files/attributes, unprivileged runs, or absent optional features fail safely without panics.
- [ ] **Focused review:** Diff is clean and concise for a targeted spot-check.

---

## High-Risk Checklist (Complete if High-Risk)

- [ ] **eBPF / XDP safety:** Bounds checks (`data + len <= data_end`), bounded loops, stack/map safety, and kernel-user ABI layout (`#[repr(C)]`, size/alignment/endianness) are verified; attach/capability errors fail gracefully.
- [ ] **RDMA / RoCEv2 & concurrency:** Queue/ring/descriptor ownership, memory ordering/atomics, lock discipline, error/retry/timeout/rollover handling, and hot-path allocation/NUMA/cache impact are checked.
- [ ] **Benchmark & speedup proof (if claiming perf gains):** Includes matching baseline vs. candidate runs reporting **Gbps/Mpps, drops/errors, and latency percentiles (p50/p99/p99.9+)**, with unverified/lab-pending items explicitly labeled.
- [ ] **Domain sign-off:** Identified the specific high-risk areas/edge cases for a domain-qualified reviewer to sign off on.

---

## Verification & Environment Notes

- **Commands / tests run:**
- **Skipped checks / hardware & privilege limits:**
- **Benchmark / lab results (if applicable):**

```

---------
### How engineers/reviewers use .github/pull_request_template.md in code reviews without slowing down PRs.
Here is a concise team guide on using `.github/pull_request_template.md` in a SmartNIC software workflow so
PRs move fast while high-risk changes get thorough verification.

---

### How to Use `.github/pull_request_template.md` Without Slowing Down PRs

#### 1. Pick the Risk Tier Honestly Before Opening the PR

* **Default to Low-Risk only when the blast radius is genuinely small** (CLI/config/defaults, docs,
  non-hot-path rendering/tooling, synthetic fixtures).
* **Mark High-Risk immediately** if the PR touches eBPF/XDP programs or hooks, RoCEv2/RDMA
  state/QP/CQ/MR/CC/error paths, rings/DMA/buffers/IRQ/NAPI/batching, shared kernel-user ABI structs, or
  claims a performance/optimization win.
* **Split mixed PRs when practical:** Keep config/doc/test-harness prep separate from datapath/eBPF/RDMA
  changes so small PRs merge quickly and risky PRs get focused review.

#### 2. Fill Out Evidence, Not Just Checkboxes

* Treat unchecked items or vague notes as **incomplete context**, not automatic blame—an author can
  explicitly write *"Skipped eBPF attach test: no CAP_BPF/root in CI; unit + synthetic sysfs tests passed"*
  rather than faking a check.
* For **performance/optimization PRs**, paste or link matching baseline vs. candidate numbers (**Gbps/Mpps,
  drops/errors, p50/p99/p99.9+**) and mark any lab/target runs still pending as **unverified /
  lab-pending**.

#### 3. How Reviewers Spend Their Time

* **On Low-Risk PRs (fast path):** Confirm scope, check graceful fallback/compatibility, and verify that
  CI/unit tests actually ran. Don't spend cycles nitpicking style that formatters/linters already enforce.
* **On High-Risk PRs (targeted deep dive):** Ignore boilerplate first and go straight to the **risky
  invariants**:
* Bounds checks (`data + len <= data_end`), loop limits, and `#[repr(C)]` ABI matching on eBPF/XDP.
* Queue/ring ownership, memory ordering, lock scopes, retry/rollover/error paths, and per-packet
  allocation/NUMA impact on RoCEv2/RDMA and hot paths.
* Test integrity (did the agent or author weaken assertions or mask errors to get a green run?).



#### 4. Keep Review Loops Tight

* **Ask for concrete proof when a claim is strong:** If a PR claims a speedup or hardware/protocol fix
  without supporting evidence, ask for the specific test, trace, or benchmark run before approving.
* **Approve scoped slices incrementally:** When a large redesign is split into clean, verifiable PRs,
  approve each verified slice promptly so queues don't pile up.


-----------

### Playbook: `SKILL.md` for using AIAgents for debugging and regression. 

Here is a short playbook (`skills/nic-lab-triage/SKILL.md`) for using AI agents during **1G–400G NIC lab
debugging and regression triage** so agents help narrow down symptoms and build reproducers without
prematurely locking onto a guessed root cause.

---

### `skills/nic-lab-triage/SKILL.md`

```markdown
---
name: nic-lab-triage
description: >
  Use AI agents during Linux NIC/SmartNIC lab debugging and regression triage
  (eBPF/XDP, RDMA/RoCEv2, netdev, Rust control/telemetry) to organize
  evidence, form falsifiable hypotheses, and build reproducers without
  jumping to unverified root causes.
metadata:
  domain: nic-lab-triage
---

# NIC Lab Debugging & Regression Triage

Read `AGENTS.md` first for workspace rules, build commands, and hardware/safety
guardrails. Treat every root-cause explanation from an agent as a **hypothesis**
until backed by observed logs, counters, traces, or a reproducible test.

## 1. Lock Symptom, Baseline & Change Scope

Before asking the agent to diagnose a failure or regression:
- Capture the exact **symptom** (packet drops, verifier rejection, QP/CQ error,
  tail-latency spike, throughput drop, hang/crash) and **when it occurs**
  (link speed, load profile, flow count, duration, or cold vs. warm run).
- Record the **environment & delta**: kernel/driver/FW versions, ring/IRQ/NUMA/
  XDP/RoCEv2 settings, last known-good commit/config, and candidate changes.
- Separate **confirmed facts** from **unverified guesses**—never let the agent
  rewrite log lines or invent counters/status codes (`N/A` if missing).

## 2. Rank Falsifiable Hypotheses (No Single-Cause Tunnel Vision)

- Require the agent to list **2–4 competing hypotheses** across plausible
  layers (e.g., generator/client saturation, IRQ/NUMA/queue imbalance, eBPF
  verifier/map/bounds/batching behavior, RDMA/RoCEv2 retries/ECN/PFC/QP state,
  or user-space telemetry/polling/serialization).
- For **each hypothesis**, require:
  1. Why it fits the observed evidence.
  2. Which specific signal (`dmesg`, `ethtool -S`, `/proc/net/softnet_stat`,
     `bpftool`, RDMA counters, `perf`/`bpftrace`, packet capture) would **confirm**
     or **refute** it.

## 3. Build Minimal Reproducers & Controlled Bisection

- Have the agent create a **minimal, repeatable reproducer or bisect script**
  (unit/synthetic test, controlled traffic/RDMA run, or git/config bisect)
  rather than editing multiple datapath files blindly.
- Change **one variable at a time** and keep lab/privilege/hardware
  requirements explicit so another engineer or CI run can reproduce it.

## 4. Verify Fix & Check for Side Effects

- Once a fix is applied, re-run the **exact reproducer** plus relevant unit,
  lint, and build checks (`cargo test`, `cargo clippy --all-targets`,
  `cargo fmt --check`, eBPF/kernel builds).
- Check for **side effects** (new drops, higher p99/p99.9+ latency, lower
  peak throughput, or error masking) before calling the issue resolved.
- State clearly what is **confirmed in the lab**, what **remains unverified**,
  and any **follow-up hardware/spec checks** needed.

```

---

### How to Use This in a Live Lab Session

* **Feed sanitized evidence, not raw noise:** Paste the exact failure signature, last-good vs. regression
  commit/config, and relevant counters/traces so the agent doesn't guess from thin air.
* **Force falsification:** Ask *"What observation would prove this hypothesis wrong?"* before testing a
  fix—it stops agents from chasing clever-sounding explanations that don't match NIC/kernel behavior.

-------------

### compact Lab Triage Template :

Here is a compact **Lab Triage Template** you can copy and paste into an agent session during **1G–400G
NIC** debugging or regression triage. It keeps facts, counters, and hypotheses separated so the agent does
not invent values or lock onto a single guess.

```markdown ## Lab Triage Snapshot

- **Symptom:** <!-- Exact failure: drops, tail latency spike, throughput drop, verifier error, QP/CQ error,
  hang, crash -->
- **Trigger / Workload:** <!-- Link speed (1G-400G), packet/msg size, flows/QPs, duration, cold vs. warm -->
- **Baseline vs. Change:** <!-- Last-known-good commit/config vs. current commit/config -->

## Environment

- **Kernel / Driver / FW:** <!-- `uname -r`, driver version, NIC firmware -->
- **NIC / Datapath Config:** <!-- Ring/coalescing/RSS, NUMA/IRQ/CPU pinning, XDP mode (driver/SKB/offload)
  or RoCEv2/RDMA setup -->

## Observed Counters & Logs

- **Key Counters / Errors:** <!-- Paste only observed values; use `N/A` if unavailable (`ethtool -S`,
  `/proc/net/softnet_stat`, `ip -s link`, `tc -s`, RDMA/QP/CQ counters, `bpftool`, `dmesg`) -->

## Candidate Hypotheses (2-4)

1. **H1:** <!-- Hypothesis & layer --> — *Confirm if:* <!-- signal --> | *Refute if:* <!-- signal -->
2. **H2:** <!-- Hypothesis & layer --> — *Confirm if:* <!-- signal --> | *Refute if:* <!-- signal -->
3. **H3:** <!-- Hypothesis & layer --> — *Confirm if:* <!-- signal --> | *Refute if:* <!-- signal -->

## Ask for This Session

<!-- e.g., Rank hypotheses, propose a minimal reproducer/bisect command, or check specific code paths
without editing yet. -->

```

---

### Quick Tip When Pasting

* **Redact sensitive/proprietary details first:** Strip internal IP addresses/hostnames, proprietary
  register/errata notes, or restricted code before pasting into any external or shared tool.
* **Pair with `nic-lab-triage`:** If you use `skills/nic-lab-triage/SKILL.md`, this block drops straight
  into **Stage 1 & Stage 2** so the agent starts from verified observations rather than guesses.

-----------

### A realistic filled-out ex of the lab triage template for a high-rate pkt drop or RoCEv2 regression.

Here is a filled-out example of the lab triage template for a **100G RoCEv2 / XDP datapath regression**
where small-packet throughput drops and PFC/ECN or retry counters rise after a candidate change. (All
counter values here are illustrative examples for the scenario—always paste real observed outputs from your
lab run.)

```markdown ## Lab Triage Snapshot

- **Symptom:** 100G RoCEv2 small-message (256B) throughput drops ~28% with p99.9 latency jumping from 14 us
  to 190 us under sustained multi-QP load; no kernel panic or link flap.
- **Trigger / Workload:** 100GbE link, 64 active RoCEv2 QPs, 256B RDMA write/send bursts, 60s steady-state
  runs (warm).
- **Baseline vs. Change:** Last-known-good `a4c91b2` vs. candidate `f81e04d` (adds XDP/eBPF
  telemetry/steering hook and updates queue/buffer batching).

## Environment

- **Kernel / Driver / FW:** Linux `6.8.x` (example), NIC driver `v3.14.2`, FW `28.39.1002` (example).
- **NIC / Datapath Config:** 100GbE link up, RSS/queues pinned to NUMA node 0 cores (`2-17`), XDP attached
  in `drv` (native) mode, RoCEv2 over VLAN with ECN/PFC enabled.

## Observed Counters & Logs

- **Key Counters / Errors:**
  - `ethtool -S`: `rx_discards_phy` flat at `0`, `rx_ring_drops` increased 4.5x on queues `8-15`, PFC pause
    frames on priority 3 rose during run.
  - `/proc/net/softnet_stat`: `time_squeeze` incremented sharply on CPUs pinned to queues `8-15`.
  - RDMA/RoCEv2 counters: `np_ecn_marked_roce_packets` and retransmission/retry counters rose alongside
    throughput dip; `dmesg` shows `N/A` (no new errors).
  - XDP/eBPF per-CPU map counter: `N/A` (not yet queried in this run).

## Candidate Hypotheses (2-4)

1. **H1 (NUMA / Core Pinning Mismatch):** Candidate change shifted worker/IRQ or eBPF map access onto NUMA
node 1 or non-pinned cores for queues `8-15`, causing cross-socket memory latency and `time_squeeze`. —
*Confirm if:* `mpstat` / `perf` or IRQ affinity shows node-1/unpinned execution or high remote NUMA misses
on queues `8-15`. | *Refute if:* All IRQs, softirqs, and workers stay strictly on NUMA-0 pinned cores.
2. **H2 (XDP / eBPF Hot-Path Cost or Map Contention):** New XDP hook adds per-packet map lookup/lock
contention or larger stack/instruction cost at high pps, slowing NAPI poll budget on queues `8-15`. —
*Confirm if:* `perf` / `bpftool prog profile` shows high cycles in the XDP program or `softnet_stat`
`time_squeeze` disappears when XDP is detached. | *Refute if:* Detaching XDP on `f81e04d` leaves the drop
and latency spike unchanged.
3. **H3 (Batching / Ring / PFC Interaction):** Larger RX/TX batching or ring sizing change increases
burstiness, triggering PFC pause or ECN marking that stalls RoCEv2 QPs under 256B load. — *Confirm if:*
Reverting batching/ring parameters while keeping XDP hook restores baseline throughput and lowers PFC/ECN
counts. | *Refute if:* Drops and p99.9 latency stay elevated even with baseline batching/ring settings.

## Ask for This Session

Do not edit files yet. Rank H1-H3, suggest the fastest 2-step check to separate XDP vs. queue/batching/NUMA
causes, and draft a minimal reproducible test command for the lab.

```

---

### Why This Example Works Well in Practice

* **Separates symptoms from causes:** Lists exact counter shifts (`rx_ring_drops`, `time_squeeze`, PFC/ECN)
  without claiming they *prove* the root cause on their own.
* **Makes falsification explicit:** Every hypothesis states what would *refute* it—preventing the agent from
  chasing an XDP bug when the real issue is a queue/batching or NUMA mismatch.
* **Keeps unknown data honest:** Marks unqueried counters (`dmesg` errors, XDP map stats) explicitly rather
  than guessing.



