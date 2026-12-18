# Agent Instructions

## workspace layout

I use a multi-repo layout with the root at ~/work. only bare repos are fetched into ~/work/.bare/.
For each task create a worktree in ~/work/worktrees/ containing the jira ticket in its name.
confirm/get the jira ticket ID from the user before creating the worktree.

## Output Style

- Keep all explanations and responses concise and direct. Avoid unnecessary preamble.

## Post-Edit Workflow

- when you are done modifying all files for the current task, run:
  ```bash
  ~/.dotfiles/bin/lint
  ```
- process the output and fix any linter errors until the script says something like "Done: all checks completed"
- before pushing check whether the remote is GitHub or Gerrit and use appropriate commands
- when creating a GitHub PR or Gerrit CR, check if the branch name or the repo root contains a jira ticket of the form clstr-xxxx or eng-xxxx in it. If it does not, ask user for a jira ticket. Then update that jira ticket with a link to the CR/PR as a comment. CHange its state to In Progress. use env var JIRA_BASE_URL for the JIRA endpoint and env var JIRA_TOKEN as the token.
