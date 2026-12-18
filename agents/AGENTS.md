# Agent Instructions

## Output Style

- Keep all explanations and responses concise and direct. Avoid unnecessary preamble.

## workspace layout

I use a multi-repo layout with the root at ~/work. only bare repos are fetched
into ~/work/.bare/.
For each task create a worktree in ~/work/worktrees/ containing the jira ticket
in its name.
confirm/get the jira ticket ID from the user before creating the worktree.

## Post-Edit Workflow

- After editing or creating code/config files (or when asked to validate code),
  read and follow `~/.agents/lsp-lint.md` to run `~/.dotfiles/bin/lint`, resolve
  LSP diagnostics, and emit the required summary.

- before committing/pushing code check whether the remote is GitHub or Gerrit
  and use appropriate commands
- when creating a GitHub PR or Gerrit CR, check if the branch name or the repo
  root contains a jira ticket of the form clstr-xxxx or eng-xxxx in it. If it
  does not, ask user for a jira ticket. Then update that jira ticket with a link
  to the CR/PR as a comment. CHange its state to In Progress. use env var
  JIRA_BASE_URL for the JIRA endpoint and env var JIRA_TOKEN as the token.
