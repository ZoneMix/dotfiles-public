# shellcheck shell=bash
# Browser launch checks. Sourced by scripts/lint.sh, which defines fail and repo_files.

# The openers that place a window on the agent display and keep the owner's focus, and their tests.
BROWSER_OPENERS_RE='^system/local-bin/(agent-open-url|browser-open-guard|agent-display|agent-focus-guard|agent_cdp_window\.mjs|ardia-tab|ardia-park)$|^system/tests/browser-park/'

# A raw launch: open -a or -na with a browser, a browser binary run by path, or Python's webbrowser.open.
BROWSER_LAUNCH_RE='(^|[^A-Za-z-])open( +-[A-Za-z]+)* +-[A-Za-z]*a[A-Za-z]* +"?(Google Chrome|Chromium|Safari|Firefox|Microsoft Edge|Brave Browser|Arc|Ardia)'
BROWSER_LAUNCH_RE="$BROWSER_LAUNCH_RE"'|/Applications/[^ ]*\.app/Contents/MacOS/|webbrowser\.open\('

# Agent code and the docs agents copy commands from. The owner's own hotkeys (skhd) are not agent code.
browser_check_files() {
  repo_files '\.(sh|py|js|mjs|ts)$|^system/local-bin/[^./]+$|^(plugins|agents|claude)/.*\.md$' |
    grep -vE "$BROWSER_OPENERS_RE" || true
}

check_browser_launches() {
  local loc
  while IFS= read -r loc; do
    fail "$loc launches a browser directly, which opens it on the owner's main display and takes their focus; use agent-open-url [-a APP] URL, or ardia-tab PROFILE URL for Ardia, which open on the agent display in the background"
  done < <(browser_check_files | tr '\n' '\0' | xargs -0 grep -nE "$BROWSER_LAUNCH_RE" 2>/dev/null | cut -d: -f1-2 || true)
}
