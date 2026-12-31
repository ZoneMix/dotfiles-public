/**
 * Tells a running Pi session when a skill it read has changed on disk since, through the same
 * ~/.local/bin/skill-watch script Claude Code and Codex call as hooks. A read or bash call that
 * touches a skill folder stamps it; each user prompt then gets one hidden message naming the
 * changed files. Any failure is skipped, so the extension never blocks a turn.
 */

import { execFileSync } from "node:child_process";
import { homedir } from "node:os";
import { join } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const SKILL_WATCH = join(homedir(), ".local", "bin", "skill-watch");

function skillWatch(mode: "record" | "check", hookInput: object): string {
  try {
    return execFileSync(SKILL_WATCH, [mode], { input: JSON.stringify(hookInput), timeout: 2000, encoding: "utf8" });
  } catch {
    return "";
  }
}

export default function skillWatchExtension(pi: ExtensionAPI) {
  pi.on("tool_result", async (event, ctx) => {
    if (event.toolName !== "read" && event.toolName !== "bash") return;
    skillWatch("record", { session_id: ctx.sessionManager.getSessionId(), tool_name: event.toolName, tool_input: event.input });
  });

  pi.on("before_agent_start", async (event, ctx) => {
    if (event.messageType !== "user") return;
    const out = skillWatch("check", { session_id: ctx.sessionManager.getSessionId(), hook_event_name: "UserPromptSubmit" });
    if (!out) return;
    try {
      const content = JSON.parse(out)?.hookSpecificOutput?.additionalContext;
      if (typeof content === "string" && content) return { message: { customType: "skill-watch", content, display: false } };
    } catch {
      return;
    }
  });
}
