# Efficiency controls

Run the examples in Command Prompt from the folder containing `Run.bat`. In PowerShell, use `.\Run.bat`. All changes are opt-in. Exit the client to discard launcher settings. Start `Run.bat CodexNative` or `Run.bat ClaudeNative` with no extra flags to return to ordinary client settings.

## Claude Code

`Run.bat ClaudeNative -Preset Focused -CompactHook -ResearchModel haiku -Project D:\Repo -DryRun -Json` previews a medium effort session, MCP tool search at 5%, a steady prompt prefix, on-demand reading and a read-only research agent. Remove the preview flags to launch. Review uses high effort, plan mode and deny rules for shell, edits and MCP. This reduces privileges without creating a security sandbox. Run only in trusted projects. Project changes the working directory for normal project settings discovery. No project file is written by cdswitch.

- `-Effort low|medium|high|xhigh|max` overrides the preset if the model supports that level. `-ResearchModel haiku|sonnet|opus|inherit` defines a reader the client can call on demand. Routed sessions allow only inherit. Explicit subagents can increase cost.
- Native skills remain on demand. `-DisableSkills` disables skills and slash commands. `-CompactHook` adds fixed instructions to PreCompact. Stable prefixes and a pinned model may help prompt reuse, without guaranteeing a cache hit.
- `-Rtk` adds a session-only Bash PreToolUse hook using the installed RTK executable. Review disallows that hook. Run Versions first. Use the Apache-2.0 **rtk-oss** Windows ZIP from [RTK releases](https://github.com/rtk-ai/rtk/releases). Verify the archive, retain LICENSE, extract and use the verified executable hash with `pwsh -NoProfile -File .\scripts\Manage-Tool.ps1 Install rtk -Binary D:\Tools\rtk.exe -Sha256 HASH`. Update and Uninstall work as for Magpie. The hook passes shell tool input to RTK, which can rewrite commands and maintain its own accounting data. Inspect policy and storage before use. No global init or bundled binary. RTK estimates output reduction, not dollars saved.

See Anthropic's [CLI](https://code.claude.com/docs/en/cli-reference), [environment variables](https://code.claude.com/docs/en/env-vars), [hooks](https://code.claude.com/docs/en/hooks) and [skills](https://code.claude.com/docs/en/skills). Older clients, hosted policies and gateways may limit options. Compatibility targets for inspection were Claude Code 2.1.358, Codex CLI 0.174.0, Magpie CLI 0.1.7747 and RTK OSS 1.4.0. Actual inference awaits human review.

## Route selection

Copy [the disabled example](../profiles/routes.example.json) outside the installation. Replace every placeholder using authorized local Magpie catalog IDs, verified capabilities and current provider billing records. Never put keys in this file. Supply a short UTC expiry, the actual available USD budget per route, USD per million uncached input, cached input and output tokens, an expected cached fraction, probability of one extra attempt and expected upgrade expense in USD. Tiers 1–3 are operator assessments from basic to frontier. Mark pinned true only for a single destination or a group verified for turn consistency, with equivalent authorized members. Availability, price, quota and pinning are operator assertions. cdswitch checks catalog membership and expiry, without reading account balances.

Start Magpie first. A routed preview checks the local catalog even with `-DryRun`.

`Run.bat CodexRouted -Policy Adaptive -Inventory D:\Private\routes.json -Task Complex -ContextTokens 50000 -OutputTokens 4000 -Reasoning -DryRun -Json`

| Policy | Admission |
| --- | --- |
| Native | Use a Native launch mode without a gateway |
| Economy | Least expected spend meeting task requirements |
| Balanced | Require tier 2 or higher |
| Frontier | Require tier 3 |
| Adaptive | Require tier 2 or higher for image, reasoning or more than 64k input tokens |

Every automatic policy requires tool support, enough context for input and output, current availability, verified capability, authorization and sufficient estimated budget. `-Image` and `-Reasoning` add hard filters. Complex requires tier 2 or above. Unknown (default), HighRisk, Refactor, Audit and Release require tier 3. Explicit Simple permits tier 1. The score multiplies blended input and output spend by one plus retry probability, then adds expected upgrade expense. Ties use model ID. A snapshot estimate cannot enforce a billing cap. The same selection lasts for the client launch. No automatic mid-turn retry, escalation or fallback occurs. Magpie owns upstream behavior and group configuration. For manual selection, supply `-Model` without `-Policy` or `-Inventory` to bypass automatic cost ranking. Do not use a manual route for sensitive tasks without independent verification.

## Scope and evidence

[CEB v1](../benchmarks/README.md) compares paired native and routed runs. No billing reduction has been demonstrated. [AnamaAura](https://github.com/styayur/AnamaAura) offers machine context over stdio MCP. [Glyphibe](https://github.com/styayur/glyphibe) offers repository analysis over CLI and MCP. Both use MPL-2.0. [OmniRoute-PS](https://github.com/styayur/OmniRoute-PS) offers an Apache-2.0 local proxy with overlapping routing responsibilities. Without paired benefit evidence they remain independent and disabled.
