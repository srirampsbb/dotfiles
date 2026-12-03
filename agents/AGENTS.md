# Agent Instructions

## Output Style

- Keep all explanations and responses concise and direct. Avoid unnecessary preamble.

## Post-Edit Workflow

- when you are done modifying all files for the current task, run:
  ```bash
  ~/.dotfiles/bin/lint
  ```
- process the output and fix any linter errors until the script says something like "Done: all checks completed"
- when creating a PR or CR, check if the branch name or the repo root contains a jira ticket of the form clstr-xxxx or eng-xxxx in it. If it does, after creating the PR/CR, ask if I want to update the ticket with the link to PR/CR. If say yes, add the URL as a comment to the ticket using env var  JIRA_BASE_URL for the JIRA endpoint and env var JIRA_TOKEN as the token. If the call to JIRA fails, describe why. timeout in 5 seconds. don't retry
