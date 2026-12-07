# Changelog

## 1.0.0 - 2026-12-07
- Skill `multi-agent-delegate`: delegates to Antigravity `agy` (Gemini 4 Hydrogen/Neon), Codex and OpenCode with automatic fallback on quota/rate-limit/network errors.
- Windows (`delegate.ps1`, `probe.ps1`) and macOS/Linux (`delegate.sh`, `probe.sh`) routers; installers `install.ps1` / `install.sh`.
- Modes `read`, `write`, `turbo`; exit code 4 when a headless agent is blocked on a permission, so Claude asks you instead of escalating.
- Real Antigravity CLI detection by capability (skips the dead npm Gemini CLI shim).
- Architecture diagram drawn with the paper-visualization figkit (`assets/`, source in `assets/src/architecture.py`).
