# review.nvim

Leave inline review comments while reading a diff in Neovim. They're saved to a JSON file a coding agent watches, and the agent's replies show up next to the code as a thread.

```
you: <leader>rc on a line ──► .review/2026-11-25-feat-x-1.json ◄── agent (review-watch + skill)
     ◆ 💬 2 · agent replied ◄────────── file watcher ◄──────────── reply appended
```

## Install

Needs Neovim 0.11 or newer (tested on 0.12). With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "rhammock1/review.nvim",
  lazy = false,
  build = ":ReviewInstall claude", -- optional: sets up the agent side
  dependencies = {
    "nvim-lua/plenary.nvim",
    "nvim-telescope/telescope.nvim", -- for :ReviewList
    "sindrets/diffview.nvim",
  },
  opts = {},
}
```

Run `:checkhealth review` if something doesn't work.

## Workflow

1. Open a diff against your base branch, for example `:DiffviewOpen origin/main...HEAD --imply-local`. With `--imply-local`, the right side is your working tree. Comments work in ordinary file buffers too.
2. On a line or a visual selection, press `<leader>rc` and type your comment.
   - `<CR>` (normal) or `<C-s>` (insert) saves it as a **pending** draft. The agent ignores drafts.
   - `<C-p>` **posts** it right away and keeps the popup open as a conversation: replies appear as they arrive, and you can keep posting.
   - `q` / `<Esc>` (normal) cancels. Leaving the popup with text in it, or after posting, keeps it open.
   - `<C-e>` in a popup loads the pending comment (or an unsent draft reply) into the box to edit; `<CR>` saves it, `<C-p>` saves and posts (along with any other unsent replies on that comment). An edit interrupted by a crash comes back when you reopen the comment.
   - `<leader>rS` on a line or selection starts a comment with a ```` ```suggestion ```` block of that code to edit. In an open popup, `<C-g>s` adds one for the commented lines. The thread shows it as a diff, and the agent applies it as the replacement.
3. `<leader>rs` posts every pending comment, including draft replies.
4. In Claude Code, say "watch my review comments". The `review-comments` skill runs `review-watch` and replies to each posted comment.
   While the agent is on a comment, the thread and the line say it's working (if the agent marks it; the included skill does).
5. Replies appear as `◆ 💬 2 · agent replied`. Press `<leader>rc` on that line to open the thread and reply. Your reply sets the comment back to POSTED, and the agent picks it up again.
   - In the thread, `gf` or `<CR>` on a reference like `src/a.ts:42` opens it: inside the diff when it shows that file, otherwise in the code window (or a new tab if that window is a diff).
   - `<C-b>` / `<C-f>` scroll the thread from the reply box; `<C-w>k` / `<C-w>j` move between them.
6. `<leader>rl` lists comments (Telescope). `<leader>re` exports Markdown.

## Statuses and signs

| Sign | Status | Meaning |
|---|---|---|
| `◌` | PENDING | Draft. Only you can see it. |
| `●` | POSTED | Waiting for the agent. |
| `◆` | RESPONDED | The agent replied. |
| `✓` | RESOLVED | Done. Hidden unless `show_resolved`. |

Every line after the first that a comment covers gets a `▎` in its status color, so you can see what you've reviewed. Where comments overlap it shows the status that needs you most. It shares the sign column with plugins like gitsigns (use `signcolumn=auto:2` to see both), and with `signcolumn=number` it takes the place of those line numbers; set `range_bar = false` to turn it off.

`· outdated` after a comment means the code it was left on is no longer there, as on GitHub, so it's pinned to the stored line. Usually that's because the code was changed to address it.

## Keymaps and commands

| Key | Command | |
|---|---|---|
| `<leader>rc` | `:ReviewComment` (range) | New comment, or open the thread on the current line (asks which when comments overlap; a visual selection always starts a new one) |
| `<leader>rv` | `:ReviewThread` | Show the thread under the cursor |
| `]r` / `[r` | `:ReviewNext` / `:ReviewPrev` | Next or previous comment in this file (takes a count) |
| `<leader>rS` | `:ReviewSuggest` (range) | New comment with a suggestion block of the line or selection |
| `<leader>rl` | `:ReviewList[!]` | Telescope list (`!` includes resolved) |
| `<leader>rs` | `:ReviewSubmit` | Post all pending |
| `<leader>re` | `:ReviewExport` | Markdown to a buffer and/or clipboard |
| | `:ReviewNew` | Start review `n+1` for this branch |
| | `:ReviewResolve` | Resolve the comment under the cursor |
| `<leader>r?` | `:ReviewHelp` | Keymap cheat-sheet popup |
| | `:ReviewInstall {agent}` | Install the agent side (`claude`) |

Keys in the Telescope picker:

| Key | Action |
|---|---|
| `<CR>` | Jump to the comment |
| `<C-r>` | Reply |
| `<C-e>` | Edit (pending comments and draft replies only) |
| `<M-d>` | Delete |
| `<M-r>` | Resolve or reopen |
| `<M-h>` | Show or hide resolved comments |

## Config

```lua
require("review").setup({
  dir = ".review",            -- relative to the repo toplevel
  ignore_review_dir = true,   -- add .review/ to .git/info/exclude
  post_on_submit = false,     -- true: the save keys post immediately
  export_target = "both",     -- "buffer" | "clipboard" | "both"
  show_resolved = false,
  range_bar = true,           -- false: mark only a comment's first line, not all of them
  peek = false,               -- true: preview a comment when the cursor rests on it ('updatetime')
  keymaps = { comment = "<leader>rc", thread = "<leader>rv", list = "<leader>rl",
              submit = "<leader>rs", export = "<leader>re", help = "<leader>r?",
              next = "]r", prev = "[r", suggest = "<leader>rS" },  -- false disables
  float_keymaps = { save_insert = { "<C-s>" }, save_normal = { "<CR>" },
                    post = { "<C-p>" }, cancel = { "q", "<Esc>" },
                    scroll_up = { "<C-b>" }, scroll_down = { "<C-f>" }, suggest = { "<C-g>s" }, edit = { "<C-e>" } },
  signs = { PENDING = "◌", POSTED = "●", RESPONDED = "◆", RESOLVED = "✓" },
})
```

Colors come from your theme. Override any of these groups: `ReviewYou`, `ReviewAgent`, `ReviewRef`, `ReviewTime`, `ReviewKey`, `ReviewBorder`, `ReviewAdded`, `ReviewRemoved`, `ReviewPENDING`, `ReviewPOSTED`, `ReviewRESPONDED`, `ReviewRESOLVED`.

## Agent side

The agent needs a skill, `skills/review-comments`, which holds:

- `SKILL.md`: the file format, status rules, and the atomic-write recipe for the agent.
- `scripts/review-watch`: blocks until new posted comments appear, then prints their ids (`--once`, `--interval`, `FILE`). Needs `jq`. Tests are in `tests/review_watch_test.sh`.

`:ReviewInstall {agent}` links it into place. It never replaces an existing file or directory, and it's safe to run again. Since it's a link, updating the plugin updates the skill.

| Agent | Installs to |
|---|---|
| `claude` | `~/.claude/skills/review-comments` (or under `$CLAUDE_CONFIG_DIR`) |

To add an agent, add an entry to `agents` in `lua/review/install.lua`.

## Development

```bash
./run_tests.sh                       # plenary busted suite (headless)
./run_tests.sh tests/merge_spec.lua  # one file
bash tests/review_watch_test.sh      # watcher script
REVIEW_TEST_DEPS=.deps ./run_tests.sh  # plugins from a folder (see the CI workflow for the pinned commits)
```

## License

[MIT](LICENSE)
