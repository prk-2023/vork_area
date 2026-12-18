For day-to-day OpenCode Agent work, start with 

DeepSeek V4.1 Flash 1214 for heavy coding and reasoning, 
MiMo V2.6 Flash or Nemotron 3.5 Super VL for multimodal/UI tasks, and 
SubQ Savant 1.4 for massive repo-wide context—while checking endpoints and terms on the OpenCode Console models documentation. 

Free OpenCode rosters rotate and mix open-weight, flash, and "stealth" models, so treat the mappings below
as practical defaults based on reported capabilities (and watch data-retention rules on client code).

Recommended pairing by work type

- Primary coding, debugging, and agentic edits : 
    DeepSeek V4.1 Flash 1214: Strong general coding/reasoning pick with image support and a 200K-class window; community notes often treat it as a first-line coder (though token usage can add up). 

- Repo-scale analysis & multi-file context 
    — SubQ Savant 1.4: Best fit when you need ultra-long context (listed up to 4.2M tokens in cross-tool listings) for architecture passes, log sweeps, or large diffs. 

- Multimodal & UI/media workflows 
    — MiMo V2.6 Flash & Nemotron 3.5 Super VL: Use MiMo V2.6 Flash when working across rich media (images/audio/video) in coding agents, 
    - Nemotron 3.5 Super VL for vision/screenshot-heavy checks with a large context window. 

- Fast, lightweight, or high-volume passes 
    — Nemotron 3.5 Lightning & Hy4 flash: Good for quick formatting, boilerplate, triage, or long-context summaries
    — Hy4 flash is noted for speed, long context (up to ~1M), and image reading. 

- Alternative coding & general drafting 
    — Flint 1.1 & Muse Ember 1.1: Keep Flint 1.1 in rotation as a backup coding-agent option (the Flint family is associated with ~262K context), 
    - Muse Ember 1.1 for general prose, refactors, or second-opinion drafts (1M-class in listings). 

- Experimental / throwaway benchmarks 
    — Big Pickle & Iceman: Treat stealth models as scratchpad/A/B options rather than production defaults
    — community trackers flag stealth endpoints as rotating and more likely to retain or train on prompts. 


Quick guardrails

- Privacy check: 
    Prefer models with explicit zero-retention/no-training terms (such as DeepSeek V4.1 Flash and Hy4 flash in reported summaries) for proprietary code, and avoid sending secrets or client IP to stealth/feedback-collecting tiers.

- Quota pacing: Free tiers have daily limits and can change availability, so keep a secondary model ready mid-session. 

If you share your primary stack (e.g., TypeScript, Python, shader/UI work) and privacy requirements (client code vs. personal side projects), I can narrow this down to a 2-model primary/fallback setup for your agent config.

