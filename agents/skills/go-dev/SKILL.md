---
name: go-dev
description: Use for Go development tasks - coding, linting, LSP integration, and error fixing
compatibility:
  opencode: ">=1.0.0"
---

# Go Development Skill

## Purpose

When working with Go files (.go), use this skill to ensure proper coding, linting, LSP diagnostics handling, and error resolution.

## Workflow

### 1. coding guidelines

- First, understand the package structure in the repo and the functionality of each package
- When creating new functions, consider grouping them into packages where applicable. Then either fit them into existing packages or create new packages as needed
- For all functions - determine whether they need to be added to existing interfaces in the package or it would be better to create a new interface with specific functions added/modified in the worktree.
- Use mockery to generate mocks for interfaces and to 3rd party packages to the extent possible. make sure to modify generate targets in the nearest Makefile in the repo so the files get generated at build time. do NOT check in generated files. if any generated files are checked-in raise a user warning with the list.
- Write unit tests that achieve code coverage of at least 85%. Ensure unit tests are invoked as part of at least one target in a Makefile and ensure that target runs without issues.

### 2. Linting

After writing files, run `golangci-lint run` on changed packages:

```
golangci-lint run <package-path>
```

Analyze output and fix all reported errors. warnings can be skipped but list them and explain why.
If any error needs to touch more than 3 files, pause and ask for confirmation before proceeding.

### 3. Build Verification

Run `go build ./...` and `go vet ./...` to catch compilation errors and static issues.

### 4. LSP Integration

If LSP is enabled (`gopls`):

- Review diagnostic warnings/errors after writes
- Apply quick fixes suggested by `gopls`
- present a summary of what was fixed or not

### 5. Dependency Management

After modifying imports, run `go mod tidy` and verify dependencies with `go mod verify`.

## Notes

- Use `go version` to verify Go installation
- Include proper Go module documentation in comments
