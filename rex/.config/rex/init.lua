-- Rex config, migrated from ~/.tmux.conf (prefix ctrl+s).
-- Ghostty, kitty and iTerm2 had no key bindings to migrate.

-- ~/.tmux.conf:17 send the prefix through to the program
rex.bind("ctrl+s>ctrl+s", "pane.send_key", { key = "ctrl+s" })

-- ~/.tmux.conf:24 new tab
rex.bind("ctrl+s>c", "client.tab.new")

-- ~/.tmux.conf:25-28 splits
rex.bind("ctrl+s>shift+\\", "pane.split", { direction = "right" })
rex.bind("ctrl+s>\\", "pane.split", { direction = "right" })
rex.bind("ctrl+s>-", "pane.split", { direction = "down" })
rex.bind("ctrl+s>shift+-", "pane.split", { direction = "down" })

-- ~/.tmux.conf:31 reload config
rex.bind("ctrl+s>r", "client.config.reload")

-- ~/.tmux.conf:32-35 pane focus
rex.bind("ctrl+s>h", "pane.focus", { direction = "left" })
rex.bind("ctrl+s>l", "pane.focus", { direction = "right" })
rex.bind("ctrl+s>k", "pane.focus", { direction = "up" })
rex.bind("ctrl+s>j", "pane.focus", { direction = "down" })

-- ~/.tmux.conf:67 and :69 copy mode (Rex copy mode already has v and ctrl+v,
-- which covers ~/.tmux.conf:64-65)
rex.bind("ctrl+s>b", "pane.copy_mode.enter")
rex.bind("alt+up", "pane.copy_mode.enter")

-- ~/.tmux.conf:29-30 move tab, :37 next pane (tmux bind -r)
rex.bind("ctrl+s>shift+,", "client.tab.move", { direction = "backward" })
rex.bind("ctrl+s>shift+.", "client.tab.move", { direction = "forward" })
rex.bind("ctrl+s>tab", "pane.focus_next")

-- Repeat mode for the bind -r lines: ctrl+s ctrl+r enters, enter or escape leaves
rex.mode("repeat", { exclusive = true })
rex.bind("ctrl+s>ctrl+r", "client.mode.enter", { name = "repeat" })
rex.bind("repeat/enter", "client.mode.exit")
rex.bind("repeat/escape", "client.mode.exit")
rex.bind("repeat/shift+,", "client.tab.move", { direction = "backward" })
rex.bind("repeat/shift+.", "client.tab.move", { direction = "forward" })
rex.bind("repeat/tab", "pane.focus_next")

-- tmux's own prefix keys, which ~/.tmux.conf never rebound. Keys that file
-- rebinds or unbinds (p, l, r, space, b, tab, -, ") are left out.
local TAB_KEYS = 9
local DIRECTIONS = { "left", "right", "up", "down" }

rex.bind("ctrl+s>n", "client.tab.next")
for i = 1, TAB_KEYS do
  rex.bind("ctrl+s>" .. i, "client.tab.goto", { index = i })
end
rex.bind("ctrl+s>shift+5", "pane.split", { direction = "right" }) -- %
rex.bind("ctrl+s>z", "pane.zoom")
rex.bind("ctrl+s>x", "pane.close")
rex.bind("ctrl+s>shift+7", "client.tab.close") -- &
rex.bind("ctrl+s>,", "client.tab.rename")
rex.bind("ctrl+s>shift+4", "session.rename") -- $
rex.bind("ctrl+s>s", "session.switch")
rex.bind("ctrl+s>w", "pane.go_to")
rex.bind("ctrl+s>o", "pane.focus_next")
rex.bind("ctrl+s>[", "pane.copy_mode.enter")
rex.bind("ctrl+s>shift+1", "pane.move_to_new_tab") -- !
rex.bind("ctrl+s>shift+;", "client.palette.toggle") -- :
rex.bind("ctrl+s>shift+e", "pane.balance")
rex.bind("ctrl+s>shift+9", "session.previous") -- (
rex.bind("ctrl+s>shift+0", "session.next") -- )
for _, dir in ipairs(DIRECTIONS) do
  rex.bind("ctrl+s>" .. dir, "pane.focus", { direction = dir })
  rex.bind("ctrl+s>ctrl+" .. dir, "pane.resize", { direction = dir })
  rex.bind("repeat/" .. dir, "pane.focus", { direction = dir })
  rex.bind("repeat/ctrl+" .. dir, "pane.resize", { direction = dir })
end
