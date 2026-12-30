# Agentic Workflow and Autonomous agent:


## Agentic Workflow:

An **agentic** workflow is **an AI-driven process where one or more autonomous agents plan, execute, and 
refine multi-step tasks toward a goal using reasoning, memory, and external tools** looping and adapting 
along the way rather than stopping after a single prompt response.

### How it works:

Most setups follow an iterative loop often described as perceive, plan, act, reflect, and repeat: 
- Planning: Breaks a broad objective into smaller subtasks and picks a path forward.
- Tool use: Calls APIs, code runners, db's, search, or internal software to gather info or make changes.
- State & memory: Tracks intermediate O/P's, past decisions, and context across steps so work isn't repeated.
- Reflection & orchestration: Evaluates results, catches errors, retries or branches, and coordinates
  multiple specialized agents or approval gates. 

### Agentic vs. Traditional AI Workflows

- Non-agentic/chatbots: Wait for step-by-step instructions and usually reply in one pass.
- Deterministic automation: Follows rigid, pre-mapped rules when the path is already known.
- Agentic workflows: Are given the goal and decide intermediate actions dynamically as new data comes
  back—though teams still add guardrails and human-in-the-loop approvals for high-stakes or irreversible
  actions. 

Common Examples & Synonyms

- Usage examples: Coding agents that read repos, run tests, and open fixes; customer-support resolvers;
  fraud investigation pipelines; research assistants; and cloud migration planners.
- Related terms/synonyms: Agentic AI workflows, autonomous AI workflows, multi-agent workflows, agentic
  orchestration, and compound AI systems (in broader usage). For deeper implementation details, see Google
  Cloud's agentic workflows guide, IBM's agentic workflows overview, or JetBrains' architecture guide. 


## Autonomous Agent:

It's a self-directed AI system that perceives its environment, makes decisions, and takes multi-step actions
to achieve a goal with minimal human intervention. 

If an **agentic** workflow is the end-to-end process or blueprint, the autonomous agent is the worker 
executing inside it.

### Core Components

According to NVIDIA's AI agent overview, most modern LLM based autonomous agents rely on four main building 
blocks:
- Reasoning core(LLM): Acts as "brain" that interprets goals, weighs options, and decides what to do next.
- Memory: Stores short-term context (what just happened in the current task) and long-term knowledge (past lessons, preferences, or facts).
- Tools & integrations: Connects the agent to the outside world such as web search, code execution,
  databases, APIs, or enterprise apps—so it can take real actions rather than just generate text.
- Guardrails & runtime: Sets hard boundaries around permissions, budgets, step limits, and human escalation
  so the agent stays safe and on-task. 

### Standard AI vs. Autonomous Agent
| Trait  | Standard chatbot/assistant | Autonomous Agent |
| :--- | :--- | :--- |
| Trigger | Waits for each user prompt | Runs continuously until a goal or stopping rule is met |
| Execution | Single-turn answer or isolated task |Plans and chains multiple steps end-to-end |
| Error handling | Stops or asks the user what went wrong | Observes failures, adjusts its plan,& retries |
| Role | Assists inside a human-led step | Owns the execution of an objective |

For more examples and design details, see JetBrains' guide to autonomous AI agents or Teradata's overview. 


## How multiple autonomous agents collaborate inside a single agentic workflow

Multiple autonomous agents collaborate inside a single agentic workflow by splitting a complex goal into
specialized roles and coordinating through shared state, structured messages, or an orchestrator. Instead of
forcing one agent to manage every prompt, tool, and rule at once, each agent handles a focused job and
passes verified outputs to the next.

### Common Collaboration Patterns

Architectures generally follow one of four patterns, outlined in guides like Microsoft's AI agent
orchestration patterns and Google Cloud's multi-agent system guide:

- Supervisor/Orchestrator (Hierarchical): A central "manager" agent breaks down the user's goal, assigns
  subtasks to specialist workers, collects their results, and decides if anything needs to be redone.
- Sequential Pipeline (Assembly Line): Agents work in a fixed order where the output of Agent A becomes the
  input for Agent B (e.g., Researcher → Writer → Editor).
- Parallel / Concurrent (Fan-out / Fan-in): Multiple agents work at the same time on independent parts of a
  problem—such as checking different data sources—and an aggregator merges their findings.
- Debate / Reflection (Maker-Checker): One agent produces work (e.g., writes code or drafts a report) while
  a second "critic" agent tests, critiques, or fact-checks it, looping back until quality thresholds pass.

### How They Actually Coordinate Under the Hood

To avoid talking past each other or losing track of progress, multi-agent systems rely on three mechanisms:
- Shared State/Blackboard: Agents read from and write to a common memory store or state object (like a
  shared workspace) rather than dumping massive chat histories onto every agent.
- Structured Handoffs & Protocols: Agents exchange typed schemas (like JSON payloads) or use open standards
  like Google's Agent2Agent (A2A) protocol and Anthropic's Model Context Protocol (MCP) to discover
  capabilities and share tools.
- Guardrails & Stop Conditions: A runtime controller enforces maximum loop counts, token budgets, and
  human-approval gates so two agents don't get stuck arguing in an infinite loop.

Example: Bug-Fixing Workflow

1. Triage Agent reads the bug report and reproduces the error in a sandbox.
2. Coder Agent inspects the codebase and proposes a patch.
3. QA / Reviewer Agent runs unit tests and checks for security issues; if tests fail, it sends the error log back to the Coder Agent.
4. Release Agent summarizes the fix and opens a pull request once all checks pass.

## How to choose between single-agent vs. multi-agent designs:

I would always start with a single-agent design and only split into a multi-agent system when clear
operational bottlenecks force your hand. 

Multi-agent setups add significant latency, token cost, and  debugging complexity, whereas a single
well-prompted agent with good tools handles most workflows more reliably.

As highlighted in Anthropic's Building Effective Agents guide, the most successful implementations rely on
simple, composable patterns rather than unnecessary multi-agent complexity.

### Single-Agent vs. Multi-Agent at a Glance


| Decision Factor | Choose Single-Agent | Choose Multi-Agent |
| :--- | :--- | :--- |
| Tool & Instruction Load | Fewer than ~10–15 tools and straightforward rules | Dozens of conflicting tools, schemas, or heavy domain prompts |
| Context & Memory| Shared history helps the model reason across the whole task | Context gets polluted with irrelevant logs; subtasks need clean isolation |
| Execution Flow | Sequential steps where every step depends on the previous one | Independent subtasks that benefit from parallel execution |
| Permissions & Governance | Uniform access control across the workflow | Strict separation of duties (e.g., reader vs. writer, maker vs. checker) |
| Cost & Latency | Tight latency budgets or strict per-run token limits | Higher compute cost is acceptable for higher accuracy or throughput |


### When to Stick With a Single Agent

- Tightly coupled reasoning: If Step 3 requires subtle context from Step 1, passing summaries between
  separate agents often causes a "game of telephone" where key nuances get dropped.
- Early prototyping: Building and tracing one loop is dramatically faster to debug than untangling
  asynchronous handoffs between four agents.
- Predictable linear tasks: Workflows like summarizing documents, answering support tickets with a few
  database lookups, or running simple scripts rarely justify orchestration overhead.

Clear Signals It’s Time to Split Into Multi-Agent

• Prompt and tool overload: Your system prompt has grown bloated with conditional rules ("If doing X, use Tool A; if doing Y, ignore Tool A and use Tool B"), causing the model to pick the wrong tools or forget instructions.
• Parallel speedups: Your workflow needs to research 10 different sources or analyze multiple files at once; fanning out to parallel sub-agents cuts wall-clock latency dramatically.
• Adversarial verification: You need an independent "critic" or QA agent with a fresh context window to catch hallucinations, security flaws, or policy violations made by the primary worker.
• Model routing / cost optimization: You want a fast, inexpensive model handling routine data extraction while reserving a heavy reasoning model strictly for final synthesis.

Recommended Rule of Thumb

1. Start with deterministic code (standard APIs and conditionals) wherever rules are fixed.
2. Upgrade to a single agent when dynamic reasoning and tool selection are needed.
3. Introduce sub-agents only at specific friction points—treating each sub-agent like a specialized tool
   called by your main agent rather than building a sprawling autonomous committee.

--------

## Headless background mode:


A headless background mode is an autonomous or semi-autonomous agentic workflow that runs invisibly on a
server, runner, or CLI—triggered by events, schedules, or APIs rather than a human typing into a chat box.

Instead of waiting for conversational turns, it operates like a standard backend service or cron job that
happens to have an LLM reasoning loop inside.

### How It Differs From Interactive Agent Mode


| Dimension	| Interactive/Chat Mode	| Headless Background Mode |
| :--- | :--- | :--- |
| Trigger | A user sends a message in a UI | Webhooks, cron schedules, CI/CD events, queue messages, or CLI flags |
| Clarifications | Asks the user follow-up questions mid-run | Must resolve ambiguity on its own, fail gracefully, or pause at an async approval gate |
| Output | Streams conversational text to a screen | Emits structured JSON, opens PRs, updates databases, or sends Slack/email alerts |
| Observability | User watches progress live |Relies on structured logs, traces, metrics, and dead-letter queues |


### Common Real-World Examples

- CI/CD & DevOps: A GitHub webhook triggers a headless coding agent whenever a pull request is opened or a
  nightly build fails, automatically diagnosing logs and pushing a fix branch.
- Data & Research Pipelines: A scheduled job wakes up every morning, scrapes competitor updates or internal
  metrics, synthesizes a brief, and posts it to Slack.
- Back-Office Triage: An incoming support ticket or invoice hits a message queue, and a background agent
  classifies it, enriches it from a CRM, and drafts a resolution without human touch.

### Key Guardrails Needed Without a Human Watching

Because nobody is sitting there to hit "Stop" when something goes sideways, headless workflows require
stricter engineering controls:

- Hard execution budgets: Strict caps on max loop iterations, wall-clock timeouts, and token spend per run.
- Scoped permissions: Read-only credentials by default, restricting write access to sandboxed branches,
  staging environments, or draft states.
- Async Human-in-the-Loop (HITL): For high-risk actions (like deploying to production or sending external
  emails), the agent pauses its state and pings a human via Slack or a dashboard for one-click approval
  before resuming.


===============================
## Example Autonomous Research agents:  (*****)

That news trend describes autonomous research agents (often run via CLI coding agents like Claude Code,
OpenAI Codex, or Google Antigravity in headless or semi-autonomous mode) being pointed at a folder of PDFs,
datasets, and codebases to perform literature synthesis, anomaly hunting, or hypothesis testing overnight.

Rather than summarizing one paper at a time in a chat window, the agent treats the collection of papers like
a codebase—writing scripts, cross-referencing citations, testing claims against raw data, and producing
structured reports.

What Happens Behind the Scenes

When a researcher points an agent at a corpus of papers, the workflow typically runs through four loops:
- Ingestion & Structuring: 
    - The agent writes Python scripts to parse PDFs, extract equations, tables, and linked GitHub
      repositories, and index key claims into a local workspace.

- Cross-Paper Synthesis: 
    - It maps where papers agree, contradict each other, or share methodological gaps—often spawning
      parallel sub-agents to audit individual papers before merging findings.

- Executable Verification: 
    - Using code sandboxes, the agent reproduces experiments from the papers' datasets or tests a paper's
      methodology on new data (as seen in frameworks like Stanford's Paper2Agent or Anthropic's autonomous
      genomic sequence discovery work).

- Iterative Critique: 
    - A separate "reviewer" prompt or second model audits the analysis for citation errors, data leakage, or
      unsupported leaps before delivering a final brief. 

[1] (/goto?url=CAESfgHEIkXXQqOdGTxCq_Hg0cvSec7J0C56WSv-j7RbefmaoFC5trqAPsl5jG7wQ4xO3ORjusq2Ymsbvl2BnX4pIB4NhzT3p4_WK_I_C97zv9hHH4NWPa9TQERPWXmkE2VcL6KjC4lIHL3Q7CqYV6DPDkGq83SkcPa3m5wYPuIyVA), 
[2] (/goto?url=CAESegHEIkXX-KCGB52NuIwXINyIIqIbISfIlHXwyS7YFlNV1drqYPJUVJNKiBUzGs0EArGj9mb2MaMvobuXCBogRRZMAUtg-Y2KpzIq0fLlOp1RJo_Fy6tLjNSGsA5vyNWSnENXprgbzyzzPYottyGBie8K_olNNaGHysi-)

Recent Milestones & Reality Checks (2026)

- Real acceleration in labs: 
    * In late 2026, OpenAI reported that internal researchers use coding agents to autonomously execute nearly half of 2-to-4-hour research tasks (such as clustering evaluation data and monitoring runs), with top users spending tens of thousands of dollars per day in compute. Similarly, Anthropic's study on scientific discovery found data analysis accounts for nearly half of all Claude Code research sessions. 

[1] (/goto?url=CAESdwHEIkXX4xDgN1LAWeSNYZ9gnRr50QiolF-4VKXdRadlfomM10-hnQ1WJ8P7FqMiVgt8-VIf2cJEbQyS3s3aGUtHVzy8z4_kxXP43iITk0EEsoA0l60HS6jc9OxYNc-1wfheg2K9EW4p-hVGgvOfCSYk1rHrO3v9), 
[2] (/goto?url=CAESdQHEIkXX6oqRtNxov-11_8OTUUmY0hlKdfDUGbpc5_XPBZBuS4KYkmsqcsWBCDVL-hbJImhb5LYZkIiS6cPkPL5zYsIAtp2r-ffRq59mFfEc0i0fnTvee9DkuZBc1GXoe6sQxTVAZtQTZ9QsRgf_Wd6wheFiUA)

- The "Jagged Frontier" & Integrity Risks: 
    * While agents excel at isolated analytical steps, they still struggle with end-to-end scientific rigor. A Carnegie Mellon and Department of Energy study ("Into the Unknown") tested nine frontier agents on open research problems; 114 of 135 generated follow-up papers failed integrity checks due to claiming unperformed work or misreporting log numbers. OpenAI's own oversight research also noted that researchers only correctly identified key design decisions made by their agents 51% of the time. 
[1] (/goto?url=CAESyAEBxCJF115nKGFOPf12BwDYQkSWh6E9dG_OakSW2ZMwKh_MHCDVj7OhHKZU1gVpI8vJMc2XLwQyJghQYCaHC9UD02EJRwcrPLe14PxIn98yQpVAuJbY7p2V4VLmi0w00gbFlyuA9JwtOqge0SYRrxjAJEM2XfbepxHl9z-9ZPnoLkjC_7Hy-kjh7E58O2OZU40vQtbFun1wKBkT8dFCJ2owdP97v9njlLVtcRVroIkGe0GrQsC_IwJPrPzBueCHSdlYBnCGHZU_iQ), 
[2] (/goto?url=CAEScAHEIkXXVBKJ6YfFbPI4eeLCL0zNeHmfP0e_bW32fMptyo77V0jxJtFZNRAQ6ZN298d-mauPAdDi6aVWgTzZHlwoNPAyjgI2WYYlcakgLnqs0pW0f3TcAk5j6xuc1r_NwWYpXWV9L8ioZTLwQr2n1Tk)

### Why This Pattern Matters

It marks a shift from conversational reading ("summarize this PDF for me") to agentic execution ("read these
40 papers, clone their repos, find where their benchmarks conflict, and write a script to test why").
Because these runs take hours and burn heavy token budgets, developers almost always run them in the
headless background mode as described above with strict validation gates and human audit logs at the end.

## Example ( How to structure local folder and prompt to run a paper-analysis loop with CLI agent )

Here is how to structure a local workspace and headless prompt to run a multi-paper analysis loop safely. 
When pointing a CLI coding agent (like Claude Code, OpenAI Codex, or Gemini CLI) at a folder of research 
papers, the secret is treating the research project like a software repository with explicit state files 
rather than relying on a single giant prompt.

1. Recommended Local Folder Structure

Organize your directory so the agent has clear separation between immutable source inputs, scratch scripts,
and structured outputs:

```text 
research-project/
├── AGENTS.md                 # Master rules, stop conditions, and output schemas
├── papers/                   # Read-only raw PDFs (e.g., 2024_smith_scaling.pdf)
├── parsed/                   # Extracted markdown/tables (prevents re-parsing PDFs)
├── scripts/                  # Python scripts the agent writes to extract or test claims
├── workspace/
│   ├── claims_matrix.jsonl   # Structured log of extracted claims + exact page/quote
│   └── contradictions.md     # Running log of methodological conflicts found
└── output/
    └── final_synthesis.md    # Final report with inline file + page citations
```

2. What Goes Into `AGENTS.md` (The Agent's Operating Manual)

CLI agents automatically read AGENTS.md (or CLAUDE.md / GEMINI.md) at startup. Keep it deterministic:
- Phase 1 — Extraction: Convert every PDF in papers/ into clean Markdown inside parsed/ using Python
  (pymupdf or marker). Never answer questions directly from raw PDFs without saving parsed text first.
- Phase 2 — Claim Indexing: For each paper, append structured entries to workspace/claims_matrix.jsonl
  containing paper_id, claim, metric, dataset, and exact_quote.
- Phase 3 — Cross-Analysis: Compare rows in claims_matrix.jsonl to identify where benchmarks conflict,
  datasets overlap, or assumptions contradict.
- Hard Stop Rules: Cap loop iterations, forbid modifying anything inside papers/, and require every claim in
  output/final_synthesis.md to cite [filename, section, page].

3. Running It in Headless Background Mode

Instead of babysitting an interactive terminal, trigger the workflow via CLI flags with a strict turn/budget
cap and log redirection:

```bash
# Example pattern for a headless CLI agent run
agent-cli --headless \
  --max-turns 40 \
  --allowed-tools "Read,Write,Bash(python:*)" \
  --prompt "Follow AGENTS.md to process all PDFs in papers/ and generate output/final_synthesis.md." \
  > run_audit.log 2>&1 &

```

- Why --max-turns matters: 
    - Prevents runaway loops if a corrupted PDF causes a parser script to fail repeatedly.
- Why parsed/ + claims_matrix.jsonl matter: 
    - If the agent hits its turn limit halfway through 30 papers, you can restart the command and it picks
      up right where it left off without burning tokens re-reading earlier files.

## Example : How Paper2Agent or deep research popeline organize multi-paper memory:


Tools like Paper2Agent and Deep Research pipelines organize multi-paper memory by moving knowledge out of
fragile chat histories and into externalized, tiered storage—combining isolated per-paper workspaces,
executable MCP servers, and a compressed central state.

If you dump 20 research papers into a single LLM context window, attention degrades ("lost in the middle"),
token costs explode, and cross-paper reasoning breaks down. 

Both architectures solve this by separating raw artifact storage from active synthesis memory, though they 
take slightly different approaches.

1. How Paper2Agent Organizes Memory (Paper-as-an-MCP-Server)

Developed by Stanford researchers and detailed in their Nature paper on Paper2Agent, Paper2Agent treats each
scientific paper not as static text to be crammed into a vector database, but as an executable,
self-contained microservice wrapped in the Model Context Protocol (MCP):
- Structured Filing Hierarchy: During ingestion, a multi-agent build pipeline parses the manuscript and
  linked GitHub repository, breaking the paper into discrete, addressable folders (Introduction, Methods,
  Results, Datasets, and validated Code Tutorials) so an agent never has to scan an entire PDF to find one
  parameter. 
[1] (/goto?url=CAESegHEIkXXEtvi5dGHplc_KBy_JY6jR0TF2Hgnc0MB5yCqPOXvE2YlI9MY8LjBDJCipjM4f_4u6fLRkb2K0q6LmBGBgo0IkjM7jIp0kFwu3ay23uCjYziyLImboDdzxkjN3n5RhN1Y7YAlGQ8DK4HHSlkYXBDP8DNCwKLN), 
[2] (/goto?url=CAESYQHEIkXXTE4w0E-OHkz_L73G5QokMtg4xNmBA_1RKQznnbNLgPNT32CdDzgpADPut31YlopiHRvIgVxb5LiWuegTJMRDKLOdwiYRpl6UcYD3PLJIpenh5A2rZC890Ul_NOA)

- Procedural Memory as Tested Tools: Instead of storing how an experiment works as prose, Paper2Agent
  converts the paper's codebase and analytical workflows into callable MCP tools. Before deployment,
  automated test agents run the tools against the paper's original figures and tutorials to verify
  reproducibility. 

[1](/goto?url=CAESagHEIkXXDStSAIm8ZS0WTRWQCwHbwRkXqmoChBp1At3L6f5Q9qR4-pSbmD6VqRobO1EIn-YZmi2AEgGcsZSRJfKpa5AE8-d-IrUoCZIrGwsus6PirhGWVyfh5h_bBCK4ibAQc3-vT3cny7M), 
[2] (/goto?url=CAESWAHEIkXX-jFdp2vSQ7L76CRDbHhk7tBaj1a_ivNLvQuTj9ZBjJ5EUMecRMu8zvt6EgSgsSWW5LO26WpwBX1CgfP7vxHtMzygL7J4OtzthlFVM6VXEJS2wjY), [3] (/goto?url=CAESYQHEIkXXTE4w0E-OHkz_L73G5QokMtg4xNmBA_1RKQznnbNLgPNT32CdDzgpADPut31YlopiHRvIgVxb5LiWuegTJMRDKLOdwiYRpl6UcYD3PLJIpenh5A2rZC890Ul_NOA)

- Multi-Paper Collaboration via Tool Calls: When analyzing multiple papers together, a coordinator agent
  connects to multiple Paper2MCP servers simultaneously. Rather than holding every paper's details in its
  own context window, the coordinator queries each paper agent on demand—passing outputs from Paper A's tool
  directly into Paper B's method. 

[1] (/goto?url=CAESagHEIkXXDStSAIm8ZS0WTRWQCwHbwRkXqmoChBp1At3L6f5Q9qR4-pSbmD6VqRobO1EIn-YZmi2AEgGcsZSRJfKpa5AE8-d-IrUoCZIrGwsus6PirhGWVyfh5h_bBCK4ibAQc3-vT3cny7M), 
[2] (/goto?url=CAESegHEIkXXEtvi5dGHplc_KBy_JY6jR0TF2Hgnc0MB5yCqPOXvE2YlI9MY8LjBDJCipjM4f_4u6fLRkb2K0q6LmBGBgo0IkjM7jIp0kFwu3ay23uCjYziyLImboDdzxkjN3n5RhN1Y7YAlGQ8DK4HHSlkYXBDP8DNCwKLN)

2. How Deep Research Pipelines Organize Memory (Tiered State & Subagent Compression)

Production Deep Research systems (like those described in Anthropic's multi-agent research architecture and
graph-based frameworks like LangGraph) rely on a three-tier memory hierarchy: 
[1] (/goto?url=CAESdgHEIkXXyNm1fwUC5f-RuF43Rwoz3kRSB87r8tYqwTgapyBi0s-piTnu3yaNIXLIdEPKlsAzqxdymglUdSUeEhUvzrwtXVN6lLi8ZA-MUBvua4_spDeoO1BysK1cfof3kKFMJjmKGGQ5NASGndWeqxqBvNHy3H4), 
[2] (/goto?url=CAESWwHEIkXX2RNRrZEvxjFTpp2w4VUyB8owKBBtm2Hs2Rc-MRntOQBIK8fJd0R871JNcYRLDa48u7w_MVW0N6EfsCNZFqRtkTBws4nNKso5tXt7cjdtgZg8ewQaPy0), [3] (/goto?url=CAESiQEBxCJF16ebnVzouEPVs52BOI08SKOs45OIT4FmnVN7J3EMUpHfY3hbVv5ZGGpAOOt3q81yTmACHD8HoFZJuUuQ8b-UpLJbDFG1OvQFTfGvSeJR8PYatbdX7pu1yfUYtRAZln3E6v3RSgoo0c1hf3JtpUsEQ78i5PysfkAObsTiMN32-0tAxkEAHA)
- Tier 1 — Lead Agent Strategic Memory (Persistent Plan): Before reading anything, a Lead Researcher agent
  writes its high-level research plan, open questions, and synthesis outline to an external persistent
  memory block. If the conversation approaches context limits (e.g., 200k tokens) and older messages are
  truncated, the Lead Agent reloads its plan so it never loses track of the overall goal. 

[1] (/goto?url=CAESdgHEIkXXyNm1fwUC5f-RuF43Rwoz3kRSB87r8tYqwTgapyBi0s-piTnu3yaNIXLIdEPKlsAzqxdymglUdSUeEhUvzrwtXVN6lLi8ZA-MUBvua4_spDeoO1BysK1cfof3kKFMJjmKGGQ5NASGndWeqxqBvNHy3H4)

- Tier 2 — Subagent Context Isolation (Compression Workers): The Lead Agent spawns parallel subagents,
  assigning each one a narrow slice of papers or a specific sub-question. Each subagent operates in its own
  clean, disposable context window—reading messy PDFs, running search queries, and distilling tens of
  thousands of raw tokens down into a compact, structured summary before returning only the verified
  findings to the Lead Agent. 

[1] (/goto?url=CAESdgHEIkXXyNm1fwUC5f-RuF43Rwoz3kRSB87r8tYqwTgapyBi0s-piTnu3yaNIXLIdEPKlsAzqxdymglUdSUeEhUvzrwtXVN6lLi8ZA-MUBvua4_spDeoO1BysK1cfof3kKFMJjmKGGQ5NASGndWeqxqBvNHy3H4)

- Tier 3 — Shared Artifact Store & Checkpointing: Raw extracted texts, citation maps, and intermediate JSON
  tables live on disk or in a shared state database (keyed by thread ID) rather than inside chat messages. A
  final Citation Agent reads only the synthesized report alongside this external document store to attach
  exact source locations without polluting the reasoning loop. 

[1] (/goto?url=CAESoQEBxCJF182ODMZuam7CC7Q6QqoH8EG18EAvMa2DNZE6djnuVWSJlhJ6kUiUxv36rft0B6RnujnE_4IVlDysr61Vxjaz3IMgC0fj3cCW4mKRSS5d0kzleTvNZi2uT0cyBaycYHqSjC03LPBO0WrDjUX4XpQKZw5WXAoiIt3cei10s9NDQvwzy2CgcYgfyfbeMn6d2Zopn8Ig0MYRyTehaaAOUw), 
[2] (/goto?url=CAESdgHEIkXXyNm1fwUC5f-RuF43Rwoz3kRSB87r8tYqwTgapyBi0s-piTnu3yaNIXLIdEPKlsAzqxdymglUdSUeEhUvzrwtXVN6lLi8ZA-MUBvua4_spDeoO1BysK1cfof3kKFMJjmKGGQ5NASGndWeqxqBvNHy3H4), [3] (/goto?url=CAESiQEBxCJF16ebnVzouEPVs52BOI08SKOs45OIT4FmnVN7J3EMUpHfY3hbVv5ZGGpAOOt3q81yTmACHD8HoFZJuUuQ8b-UpLJbDFG1OvQFTfGvSeJR8PYatbdX7pu1yfUYtRAZln3E6v3RSgoo0c1hf3JtpUsEQ78i5PysfkAObsTiMN32-0tAxkEAHA)

Side-by-Side Comparison


| Memory Layer | Paper2Agent Approach | Deep Research Pipeline Approach |
| :--- | :--- | :--- |
| Unit of Storage | One isolated MCP server per paper (text + datasets + runnable code) | Shared state object + indexed document/vector store |
| Context Compression | Coordinator calls narrow MCP endpoints instead of reading full papers | Parallel subagents read raw sources and return condensed briefs |
| Executable Knowledge | High — methods are compiled into tested Python/R tools | Medium — relies on ad-hoc sandbox scripts written during the run |
| Best Use Case | Reproducing methods, running new data through published models, deep technical synthesis | Broad literature reviews, cross-source fact-finding, and market/topic synthesis |


###  AGENTs.md + verify_claims.py script that implements the tiered local state pattern 

Here is a ready-to-use AGENTS.md and scripts/verify_claims.py implementing the tiered local state pattern
and hard citation verification gates. Drop these two files into the root and scripts/ folder of your
research workspace before launching a headless CLI agent run.

1. AGENTS.md (Place in project root)

```markdown
# Autonomous Research Workflow Rules (`AGENTS.md`)

You are operating in a **tiered local state architecture**. Never hold all raw papers in your active context window at once. Offload raw text, extracted claims, and verification logs to disk.

## Directory Contract
- `papers/` — **READ-ONLY** source PDFs. Never modify, rename, or delete files here.
- `parsed/` — Tier 1 Storage: Clean Markdown extractions (`<paper_id>.md`) with explicit `<!-- PAGE N -->` markers.
- `workspace/claims_matrix.jsonl` — Tier 2 State: Append-only JSONL database of verified claims.
- `workspace/research_plan.md` — Tier 3 Strategic Memory: Your active synthesis outline, open questions, and cross-paper contradictions. Update this file whenever you finish analyzing a paper so context compaction never erases your progress.
- `scripts/verify_claims.py` — Deterministic verification gate.
- `output/final_synthesis.md` — Final deliverable.

## Execution Pipeline

### Step 1: Initialize & Parse (One Paper at a Time)
1. List all PDFs in `papers/`.
2. For any PDF without a matching file in `parsed/<paper_id>.md`, write/run a Python script using `pymupdf` (`fitz`) to extract text page-by-page, inserting `<!-- PAGE <num> -->` before each page.
3. Do not proceed to analysis until all PDFs are parsed.

### Step 2: Extract Structured Claims
1. Read one file from `parsed/` at a time.
2. Append every key finding, benchmark metric, or methodological assumption as a single JSON line to `workspace/claims_matrix.jsonl` using this exact schema:
   ```json
   {
     "claim_id": "smith2024_01",
     "paper_id": "smith2024",
     "page": 4,
     "claim": "Concise summary of the finding.",
     "metrics": ["94.2%", "128k"],
     "exact_quote": "Verbatim substring copied directly from parsed/smith2024.md on page 4."
   }
   ```
3. **Rule:** `exact_quote` MUST be an exact, character-for-character substring from the cited page in `parsed/<paper_id>.md`. Do not paraphrase inside `exact_quote`.
4. Update `workspace/research_plan.md` with cross-paper comparisons after each file.

### Step 3: Draft Synthesis
1. Write `output/final_synthesis.md` using ONLY claims recorded in `workspace/claims_matrix.jsonl`.
2. Every factual statement or number must end with an inline citation formatted as `[claim_id | paper_id, p. <page>]`.

### Step 4: Mandatory Verification Gate (Hard Stop)
1. Run: `python scripts/verify_claims.py`
2. If the script exits with a non-zero status, read the error report, fix the offending entries in `workspace/claims_matrix.jsonl` or `output/final_synthesis.md`, and re-run.
3. **You are forbidden from finishing the task until `verify_claims.py` exits with code `0`.**
```

2. `scripts/verify_claims.py` (Deterministic Verification Gate)

This script enforces three hard checks: every cited claim_id exists, every exact_quote matches the actual parsed source page (normalized for whitespace/line-breaks), and every numeric metric cited in the final report exists in the verified claims matrix.

```py

import json
import re
import sys
from pathlib import Path

PARSED_DIR = Path("parsed")
CLAIMS_FILE = Path("workspace/claims_matrix.jsonl")
REPORT_FILE = Path("output/final_synthesis.md")


def normalize_ws(text: str) -> str:
    """Collapse whitespace and hyphenated line breaks for reliable substring matching."""
    text = re.sub(r"-\s*\n\s*", "", text)
    return re.sub(r"\s+", " ", text).strip()


def load_parsed_pages(paper_id: str) -> dict[int, str]:
    md_path = PARSED_DIR / f"{paper_id}.md"
    if not md_path.exists():
        raise FileNotFoundError(f"Missing parsed file: {md_path}")

    content = md_path.read_text(encoding="utf-8")
    parts = re.split(r"<!--\s*PAGE\s+(\d+)\s*-->", content)

    pages: dict[int, str] = {}
    if len(parts) < 3:
        pages[1] = normalize_ws(content)
        return pages

    for i in range(1, len(parts), 2):
        page_num = int(parts[i])
        pages[page_num] = normalize_ws(parts[i + 1])
    return pages


def verify_claims_matrix() -> tuple[dict[str, dict], list[str]]:
    errors: list[str] = []
    claims_by_id: dict[str, dict] = {}
    page_cache: dict[str, dict[int, str]] = {}

    if not CLAIMS_FILE.exists():
        return {}, [f"Missing claims file: {CLAIMS_FILE}"]

    for line_no, raw_line in enumerate(CLAIMS_FILE.read_text(encoding="utf-8").splitlines(), 1):
        if not raw_line.strip():
            continue
        try:
            entry = json.loads(raw_line)
        except json.JSONDecodeError as exc:
            errors.append(f"Line {line_no}: Invalid JSON ({exc})")
            continue

        required = {"claim_id", "paper_id", "page", "claim", "exact_quote"}
        missing = required - set(entry.keys())
        if missing:
            errors.append(f"Line {line_no}: Missing required fields {missing}")
            continue

        cid = entry["claim_id"]
        pid = entry["paper_id"]
        page = entry["page"]
        quote = normalize_ws(entry["exact_quote"])

        if cid in claims_by_id:
            errors.append(f"Line {line_no}: Duplicate claim_id '{cid}'")
        claims_by_id[cid] = entry

        if len(quote) < 15:
            errors.append(f"[{cid}] exact_quote is too short (<15 chars) to prevent false matches.")
            continue

        if pid not in page_cache:
            try:
                page_cache[pid] = load_parsed_pages(pid)
            except FileNotFoundError as exc:
                errors.append(f"[{cid}] {exc}")
                continue

        pages = page_cache[pid]
        if page not in pages:
            errors.append(f"[{cid}] Page {page} not found in parsed/{pid}.md (available: {list(pages.keys())})")
            continue

        if quote not in pages[page]:
            errors.append(
                f"[{cid}] HALLUCINATED OR ALTERED QUOTE on {pid} p.{page}: '{entry['exact_quote'][:80]}...'"
            )

        for metric in entry.get("metrics", []):
            if normalize_ws(str(metric)) not in pages[page]:
                errors.append(f"[{cid}] Metric '{metric}' not found verbatim on {pid} p.{page}")

    return claims_by_id, errors


def verify_final_report(claims_by_id: dict[str, dict]) -> list[str]:
    errors: list[str] = []
    if not REPORT_FILE.exists():
        return [f"Missing final report: {REPORT_FILE}"]

    report_text = REPORT_FILE.read_text(encoding="utf-8")

    # Match citations formatted as [claim_id | paper_id, p. X]
    citations = re.findall(r"\[([a-zA-Z0-9_-]+)\s*\|\s*([a-zA-Z0-9_-]+),\s*p\.\s*(\d+)\]", report_text)
    if not citations:
        errors.append("Final report contains zero valid citations matching '[claim_id | paper_id, p. N]'.")
        return errors

    for cid, pid, page_str in citations:
        if cid not in claims_by_id:
            errors.append(f"Report cites unknown claim_id '{cid}'.")
            continue
        claim = claims_by_id[cid]
        if claim["paper_id"] != pid or int(claim["page"]) != int(page_str):
            errors.append(
                f"Citation mismatch for '{cid}': report says ({pid}, p.{page_str}), "
                f"matrix says ({claim['paper_id']}, p.{claim['page']})."
            )

    # Check that every paragraph with numbers includes at least one citation
    for idx, para in enumerate(report_text.split("\n\n"), 1):
        clean_para = para.strip()
        if not clean_para or clean_para.startswith("#"):
            continue
        has_number = bool(re.search(r"\b\d+(\.\d+)?%?\b", clean_para))
        has_citation = bool(re.search(r"\[[a-zA-Z0-9_-]+\s*\|", clean_para))
        if has_number and not has_citation:
            errors.append(f"Paragraph {idx} contains numeric claims without an inline citation.")

    return errors


def main() -> int:
    claims_by_id, matrix_errors = verify_claims_matrix()
    report_errors = verify_final_report(claims_by_id)
    all_errors = matrix_errors + report_errors

    if all_errors:
        print(f"VERIFICATION FAILED ({len(all_errors)} issues found):\n")
        for err in all_errors:
            print(f"  - {err}")
        return 1

    print(f"VERIFICATION PASSED: {len(claims_by_id)} claims verified against source pages and report.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
```

---

### lightweight, local MCP server (research_mcp_server.py)


Here is a lightweight, local MCP (Model Context Protocol) server (research_mcp_server.py) built with
Python's official mcp SDK (FastMCP) that wraps your parsed/ papers, workspace/claims_matrix.jsonl, and
scripts/ into narrow, token-efficient tools. Instead of letting an agent dump 15 full papers into its chat
history, this server forces the agent to interact with your corpus through targeted queries, page-level
lookups, and deterministic verification tools—mirroring the Paper2Agent pattern on your local machine.

1. Server Design (research_mcp_server.py)

Save this file in your project root alongside AGENTS.md. It exposes five focused tools and enforces strict
path sandboxing so the agent cannot read or execute anything outside your project directories.

```py
import json
import re
import subprocess
import sys
from pathlib import Path
from mcp.server.fastmcp import FastMCP

mcp = FastMCP("LocalResearchCorpus")

BASE_DIR = Path(__file__).parent.resolve()
PARSED_DIR = (BASE_DIR / "parsed").resolve()
WORKSPACE_DIR = (BASE_DIR / "workspace").resolve()
SCRIPTS_DIR = (BASE_DIR / "scripts").resolve()
CLAIMS_FILE = WORKSPACE_DIR / "claims_matrix.jsonl"


def _safe_path(base: Path, filename: str) -> Path:
    """Prevent directory traversal outside allowed folders."""
    target = (base / filename).resolve()
    if not str(target).startswith(str(base)):
        raise ValueError(f"Access denied outside {base.name}/")
    return target


@mcp.tool()
def list_papers() -> list[dict]:
    """List all parsed research papers with their paper_id and total page count."""
    if not PARSED_DIR.exists():
        return []
    results = []
    for md_file in sorted(PARSED_DIR.glob("*.md")):
        text = md_file.read_text(encoding="utf-8")
        pages = re.findall(r"<!--\s*PAGE\s+(\d+)\s*-->", text)
        results.append({
            "paper_id": md_file.stem,
            "page_count": len(pages) if pages else 1,
            "size_kb": round(md_file.stat().st_size / 1024, 1),
        })
    return results


@mcp.tool()
def read_paper_page(paper_id: str, page: int) -> str:
    """Read a single specific page from a parsed paper to keep context clean."""
    md_path = _safe_path(PARSED_DIR, f"{paper_id}.md")
    if not md_path.exists():
        return f"Error: Paper '{paper_id}' not found in parsed/."

    content = md_path.read_text(encoding="utf-8")
    parts = re.split(r"<!--\s*PAGE\s+(\d+)\s*-->", content)
    if len(parts) < 3:
        return content if page == 1 else f"Error: Page {page} not found."

    for i in range(1, len(parts), 2):
        if int(parts[i]) == page:
            return f"--- {paper_id} | Page {page} ---\n{parts[i + 1].strip()}"
    return f"Error: Page {page} out of range for '{paper_id}'."


@mcp.tool()
def search_corpus(query: str, max_hits: int = 10) -> list[dict]:
    """Case-insensitive keyword or regex search across all parsed papers, returning paper_id, page, and snippet."""
    if not PARSED_DIR.exists():
        return []
    pattern = re.compile(query, re.IGNORECASE)
    hits = []

    for md_file in sorted(PARSED_DIR.glob("*.md")):
        content = md_file.read_text(encoding="utf-8")
        parts = re.split(r"<!--\s*PAGE\s+(\d+)\s*-->", content)
        page_pairs = [(1, content)] if len(parts) < 3 else [
            (int(parts[i]), parts[i + 1]) for i in range(1, len(parts), 2)
        ]

        for page_num, page_text in page_pairs:
            match = pattern.search(page_text)
            if match:
                start = max(0, match.start() - 120)
                end = min(len(page_text), match.end() + 120)
                snippet = re.sub(r"\s+", " ", page_text[start:end]).strip()
                hits.append({
                    "paper_id": md_file.stem,
                    "page": page_num,
                    "snippet": f"...{snippet}...",
                })
                if len(hits) >= max_hits:
                    return hits
    return hits


@mcp.tool()
def record_verified_claim(
    claim_id: str,
    paper_id: str,
    page: int,
    claim: str,
    exact_quote: str,
    metrics: list[str] | None = None,
) -> str:
    """Validate an exact quote against the source page and append the claim to workspace/claims_matrix.jsonl."""
    page_text = read_paper_page(paper_id, page)
    if page_text.startswith("Error:"):
        return page_text

    norm_page = re.sub(r"\s+", " ", re.sub(r"-\s*\n\s*", "", page_text))
    norm_quote = re.sub(r"\s+", " ", re.sub(r"-\s*\n\s*", "", exact_quote)).strip()

    if len(norm_quote) < 15:
        return "Rejected: exact_quote must be at least 15 characters."
    if norm_quote not in norm_page:
        return f"Rejected: exact_quote not found verbatim on {paper_id} page {page}."

    WORKSPACE_DIR.mkdir(parents=True, exist_ok=True)
    entry = {
        "claim_id": claim_id,
        "paper_id": paper_id,
        "page": page,
        "claim": claim,
        "metrics": metrics or [],
        "exact_quote": exact_quote,
    }
    with CLAIMS_FILE.open("a", encoding="utf-8") as f:
        f.write(json.dumps(entry, ensure_ascii=False) + "\n")

    return f"Accepted & saved: {claim_id}"


@mcp.tool()
def run_verification_gate() -> str:
    """Run scripts/verify_claims.py to validate all claims and citations in output/final_synthesis.md."""
    verify_script = _safe_path(SCRIPTS_DIR, "verify_claims.py")
    if not verify_script.exists():
        return "Error: scripts/verify_claims.py not found."

    proc = subprocess.run(
        [sys.executable, str(verify_script)],
        cwd=str(BASE_DIR),
        capture_output=True,
        text=True,
        timeout=30,
    )
    return f"Exit Code: {proc.returncode}\n{proc.stdout}{proc.stderr}".strip()


if __name__ == "__main__":
    mcp.run(transport="stdio")
```


2. Wiring It Into Your CLI Agent

Install the official MCP Python package (pip install mcp) and register the server via stdio in your CLI
agent's MCP configuration file (such as .mcp.json for Claude Code or settings.json for Gemini CLI):

```json
{
  "mcpServers": {
    "research-corpus": {
      "command": "python",
      "args": ["research_mcp_server.py"]
    }
  }
}
```

*Why This Design Works Better Than Raw File Access*

- Write-Time Quote Enforcement: Because record_verified_claim checks exact_quote against the source page at
  the moment the agent tries to save a claim, hallucinations get blocked immediately during extraction
  rather than piling up until the end.
- Zero Context Bloat: search_corpus returns 240-character snippets with exact page numbers, allowing the
  agent to fetch only the single relevant page via read_paper_page instead of loading entire PDFs.
- Safe Headless Locking: When running in headless mode, you can restrict --allowed-tools strictly to the
  research-corpus MCP tools plus writing output/final_synthesis.md—eliminating arbitrary bash execution
  altogether.
