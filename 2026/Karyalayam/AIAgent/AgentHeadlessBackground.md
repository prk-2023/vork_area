# How to Run Agent in headless background mode:


 OpenCode can run headless in the background to analyze eBPF/XDP logs or financial securities data using a free model, as long as you give it a non-interactive permission config and an incremental disk-checkpoint workflow.
Because both XDP logs and market time-series data can easily blow past a free model's context window (and daily token quota), the key is making the agent write Python scripts to process the data locally rather than dumping raw CSVs/logs into the LLM prompt.

1. Safe Background Config (opencode.jsonc)

Create a dedicated analysis folder so the agent can run unattended without stalling on approval prompts or touching files outside your workspace.
jsonc
{
  "$schema": "https://opencode.ai",
  "permission": {
    "read": "allow",
    "edit": "allow",
    "glob": "allow",
    "grep": "allow",
    "list": "allow",
    "bash": {
      "*": "ask",
      "python3 *": "allow",
      "awk *": "allow",
      "wc *": "allow",
      "head *": "allow",
      "tail *": "allow",
      "ls *": "allow"
    },
    "webfetch": "deny"
  }
}
Use code with caution.
• Why "*": "ask" on bash matters: In headless mode (opencode run), any "ask" command is automatically rejected instead of hanging forever—so your whitelist (python3 *, awk *, etc.) lets it crunch data freely while blocking destructive shell commands (rm, curl, etc.).

2. How to Launch It in the Background

Run inside tmux or with nohup so you can close your terminal and check back hours later:
bash
nohup opencode run \
  --model opencode/deepseek-v4.1-flash-1214-free#high \
  "Follow instructions in PROMPT.md" \
  > agent_run.log 2>&1 &
Use code with caution.
(Tip: Start with #high instead of #max so your free daily quota lasts much longer across multi-step tool calls.)

3. The PROMPT.md Template (Prevents Context & Quota Loss)

Put your prompt in a file so the agent always has a north star, even after OpenCode auto-compacts the conversation:
markdown
You are an autonomous data analyst working unattended.

Rules:
1. NEVER read large raw log or CSV files directly into context. Inspect only the first 20 lines (`head`), then write small Python scripts (`scripts/`) to aggregate, filter, and compute metrics.
2. First, create `PLAN.md` with 5–8 discrete analysis steps.
3. Execute one step at a time. After EVERY step:
   - Append your findings, tables, and anomalies to `REPORT.md`.
   - Mark the step `[x]` in `PLAN.md`.
4. If `PLAN.md` already exists, read `PLAN.md` and `REPORT.md` first and resume from the first unchecked `[ ]` item.

Dataset: `./data/`
Goal: [Analyze XDP drop spikes & IP patterns OR Analyze OHLCV volatility, drawdowns, and volume anomalies]
Use code with caution.

Domain-Specific Tips for Your Two Datasets

• eBPF / XDP Logs: Tell the agent to parse timestamps, XDP actions (XDP_DROP, XDP_PASS, XDP_REDIRECT), packet rates (pps), and source CIDR clusters via Python/Pandas or awk—never let it cat a multi-megabyte ring-buffer dump.
• Financial Securities Data: Instruct it to output intermediate summary tables (Sharpe, max drawdown, rolling volatility, regime shifts) into JSON/Markdown per ticker so you can inspect the exact numbers when you later upgrade the model to Gemini or Claude for deeper thesis synthesis.
(Note: For financial data, treat free-model outputs strictly as a technical practice pipeline—always verify calculations independently before making any real-world trading decisions.)
If you'd like, let me know:
• Which dataset you want to test first (XDP logs or stock OHLCV/tick data)
• Rough file size and format (e.g., 500MB text log, Parquet, CSV)
I can tailor a starter PROMPT.md with the exact metrics and Python helper constraints for that dataset.
