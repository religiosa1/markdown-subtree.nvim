# Markdown Subtree

> [!IMPORTANT]
> This plugin is now a part of [mdorg.nvim](https://github.com/religiosa1/mdorg.nvim),
> which provides an org-mode like editing experience for markdown: tables, headings,
> lists and links. This repository is archived, all further development happens there.
>
> You can still use only this part of it: install `religiosa1/mdorg.nvim` and replace
> `require("markdown-subtree")` with `require("mdorg.subtree")`, see
> [its docs](https://github.com/religiosa1/mdorg.nvim/blob/master/docs/subtree.md).
> It requires Neovim 0.13+.

Neovim plugin for org-mode style subtree editing of markdown headings.

A subtree is a heading with everything below it, up to the next heading of the
same or a higher level, trailing blank lines included, as in Emacs' org-mode.
Every action works on the subtree whose heading owns the cursor line, so the
cursor may be anywhere in its body.

It provides actions to:

- Promote / demote every heading of a subtree (`org-promote-subtree`,
  `org-demote-subtree`)
- Promote / demote a single heading (`org-do-promote`, `org-do-demote`)
- Go to the next / previous sibling heading
  (`org-forward-heading-same-level`, `org-backward-heading-same-level`)
- Move a subtree up / down past its sibling (`org-move-subtree-up`,
  `org-move-subtree-down`)
- Insert a heading of the same level after the subtree (`org-insert-heading`)
- Delete a subtree into a register (`org-cut-subtree`)
- Refile a subtree under another heading of the buffer, or of any markdown file
  in the project, picked with `vim.ui.select` (`org-refile`)
- Select a subtree or its body as a textobject, natively or through mini.ai

Behaviour, including the error messages, follows org-mode in `emacs -Q`:

- Moving never leaves the parent heading: past the first or the last sibling
  it's an error.
- Promoting a level 1 heading or demoting past level 6 is an error, nothing
  is changed. Skipped levels stay skipped.
- Refile appends the subtree as the last child of the target, shifting its
  levels, or to the end of a file at level 1. Like org, it leaves the
  buffers modified, set `refile.write` to write them.

It doesn't bind any keys. All actions can be undone.

## How it works?

Treesitter only lists the headings, so headings in code blocks, html blocks,
front matter, list items or block quotes don't count. Subtree ranges are then
computed from heading levels, as treesitter's `section` nodes don't account for
setext headings.

Setext headings (`Title` underlined with `===` or `---`) are converted to ATX
(`# Title`) once their level changes, as setext can only do levels 1 and 2,
and when an edit puts them right below a non-blank line, which they would join
as a paragraph.

## Installation

Requires Neovim 0.11+; the markdown treesitter parser ships with Neovim.

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  "religiosa1/markdown-subtree.nvim",
  ft = { "markdown" },
  opts = {},
  keys = {
    { "<localleader>sh", function() require("markdown-subtree").promote() end, ft = "markdown", desc = "Promote subtree" },
    { "<localleader>sl", function() require("markdown-subtree").demote() end, ft = "markdown", desc = "Demote subtree" },
    { "<localleader>sk", function() require("markdown-subtree").move_up() end, ft = "markdown", desc = "Move subtree up" },
    { "<localleader>sj", function() require("markdown-subtree").move_down() end, ft = "markdown", desc = "Move subtree down" },
    { "<localleader>sd", function() require("markdown-subtree").delete() end, ft = "markdown", desc = "Delete subtree" },
    { "<localleader>sr", function() require("markdown-subtree").refile() end, ft = "markdown", desc = "Refile subtree" },
    { "<localleader>sR", function() require("markdown-subtree").refile({ scope = "dir" }) end, ft = "markdown", desc = "Refile subtree to project" },
    { "ah", function() require("markdown-subtree").select_textobject("a") end, mode = { "x", "o" }, ft = "markdown", desc = "Subtree" },
    { "ih", function() require("markdown-subtree").select_textobject("i") end, mode = { "x", "o" }, ft = "markdown", desc = "Subtree body" },
  },
}
```

## Configuration

Defaults:

```lua
{
  refile = {
    -- write both files after refiling into another file; org-refile leaves them modified
    write = false,
    -- markers of the directory `refile({ scope = "dir" })` searches for targets
    root_markers = { ".git", ".obsidian" },
  },
}
```

## API

All actions return `true` when they acted. Otherwise they report why with
`vim.notify` and return `false`.

- `promote()`, `demote()`: change the level of every heading in the subtree.
- `promote_heading()`, `demote_heading()`: change the level of the heading
  under the cursor only, leaving its children as they are. The cursor must be
  on the heading line.
- `move_up()`, `move_down()`: swap the subtree with its sibling; the cursor goes
  to its heading.
- `delete({ register? })`: delete the subtree linewise. The register defaults
  to `v:register`; numbered registers shift as with `dd`. `"_"` discards it.
- `refile({ scope? })`: pick a target and refile the subtree there. `scope` is
  `"buffer"` (default) or `"dir"`: every `.md`/`.markdown` file under the
  project root (see `refile.root_markers`, falls back to the file's directory),
  skipping hidden directories and `node_modules`.
- `next_sibling(count?)`, `prev_sibling(count?)`: go to the heading of the same
  level under the same parent, `count` (default `v:count1`) times
  (`org-forward-heading-same-level`, `org-backward-heading-same-level`). From a
  body line they start from its heading; past the last sibling they stay on the
  last one there is.
- `insert_heading()`: add an empty heading after the subtree, at the level of
  its heading, and start insert mode at its end. Before the first heading it
  adds a level 1 heading right above it. As `org-insert-heading` with
  `org-insert-heading-respect-content` (doom emacs' `M-RET`), without org's
  blank line guessing: blank lines ending the subtree stay above the new
  heading, and one more separates it from what follows.
- `in_subtree()`: whether the cursor is on or below a heading.
- `is_heading()`: whether the cursor is on a heading line.
- `select_textobject(ai_type)`: for `x`/`o` mappings. `"a"` selects the whole
  subtree, `"i"` its body without the heading and trailing blank lines. A count,
  or repeating it in visual mode, selects the enclosing subtrees.
- `mini_ai_regions(ai_type)`: the same as a
  [mini.ai](https://github.com/nvim-mini/mini.ai) custom textobject:

  ```lua
  custom_textobjects = { h = require("markdown-subtree").mini_ai_regions }
  ```

## Tests

```sh
make test
```
