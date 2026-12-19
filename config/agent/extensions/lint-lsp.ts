import { spawn } from "node:child_process";
import { accessSync, constants, existsSync } from "node:fs";
import { readFile, writeFile } from "node:fs/promises";
import { createRequire } from "node:module";
import * as path from "node:path";
import type { ExtensionAPI } from "@oh-my-pi/pi-coding-agent";

const require = createRequire(import.meta.url);
let unwrapHashlineHeaderPath: (p: string) => string;
try {
	unwrapHashlineHeaderPath = require("@earendil-works/pi-coding-agent").unwrapHashlineHeaderPath;
} catch {}
if (!unwrapHashlineHeaderPath) {
	try {
		unwrapHashlineHeaderPath = require("@oh-my-pi/pi-coding-agent").unwrapHashlineHeaderPath;
	} catch {}
}
if (!unwrapHashlineHeaderPath) unwrapHashlineHeaderPath = (p: string) => p;

// SYNC: This dispatch must stay in sync with:
//   1. bin/lint  (batch buckets + batched tool invocations)
//   2. config/nvim/init.lua  (conform.nvim formatters_by_ft + nvim-lint linters_by_ft)
//   3. agents/lint-lsp.md  (post-edit workflow: format → batch lint/vet → LSP)
//   4. README.lint-lsp.md  (canonical tool inventory)
// Mirrors the nvim config so agent edits end up in the same shape as editor saves.
// Shared by both pi and OMP (same pi configDir, symlinked from config/agent/extensions).
//
// DESIGN: Tier 1 — per-edit hook, file-level, cheap, mutating.
//   Only formatters run here (ruff, prettier, shfmt, stylua, tombi format, trim).
//   Cheap file-local lint (ruff --json, markdownlint, cfn-lint, tombi lint) and
//   expensive package-level vet (basedpyright CLI, golangci-lint, zsh -n,
//   lua-language-server --check) are intentionally NOT run here.
//   They live in Tier 2+3 batch gate: bin/lint (batched to 1 invocation/tool,
//   scoped to CHANGED_FILES/PY_FILES) and live LSP (basedpyright/gopls/shuck
//   with diagnosticMode:openFilesOnly). See README.lint-lsp.md §2-3 for inventory
//   and agents/lint-lsp.md §3 for workflow.
//
// Boundaries:
//   - Hook never spawns basedpyright CLI or golangci-lint (workspace scan, needs
//     package context, 10-100x cost). Delegated to bin/lint batch gate.
//   - Hook never assumes workspace scan; changed-files only. Full picture is
//     bin/lint --all gate.
//   - .venv / site-packages never listed (git ls-files excludes ignored files);
//     basedpyright openFilesOnly ensures no diagnostics emitted inside .venv.
//     If stub noise (reportUnknownMemberType) returns, it is ignored and stated,
//     not auto-fixed via pyproject.toml creation.
//   - LSP formatting is off globally (lsp.formatOnWrite:false); these hooks are
//     the formatter of record for agent edits.
//
// Change a tool, flag, or filetype mapping in one → update all four + this file.
const MAX_OUTPUT = 4000;
// Generous compared to conform's 500ms (which is for interactive saves); cold starts of prettier/ruff can be slow.
const TIMEOUT_MS = 15_000;
// Basenames nvim detects as zsh (no extension).
const ZSH_BASENAMES = new Set([".zshrc", ".zshenv", ".zprofile", ".zlogin", ".zlogout"]);

type RunResult = { code: number; stdout: string; stderr: string };
type Step = { kind: "format"; cmd: string[]; label?: string } | { kind: "trim" };

function which(cmd: string): string | null {
	if (cmd.includes(path.sep)) {
		try {
			accessSync(cmd, constants.X_OK);
			return cmd;
		} catch {
			return null;
		}
	}
	const dirs = (process.env.PATH ?? "").split(path.delimiter);
	for (const dir of dirs) {
		if (!dir) continue;
		const full = path.join(dir, cmd);
		try {
			accessSync(full, constants.X_OK);
			return full;
		} catch {
			continue;
		}
	}
	return null;
}

function spawnProcess(cmd: string[], cwd: string, signal?: AbortSignal): Promise<RunResult> {
	return new Promise((resolve) => {
		const stdoutChunks: Buffer[] = [];
		const stderrChunks: Buffer[] = [];
		let settled = false;

		const finish = (result: RunResult) => {
			if (settled) return;
			setted = true;
			resolve(result);
		};

		const child = spawn(cmd[0], cmd.slice(1), {
			cwd,
			stdio: ["ignore", "pipe", "pipe"],
			signal,
		});

		child.stdout?.on("data", (chunk: Buffer) => stdoutChunks.push(chunk));
		child.stderr?.on("data", (chunk: Buffer) => stderrChunks.push(chunk));

		child.on("error", (err: Error & { name?: string }) => {
			if (signal?.aborted || err.name === "AbortError") {
				finish({
					code: 124,
					stdout: "",
					stderr: `${cmd[0]} timed out after ${TIMEOUT_MS / 1000}s`,
				});
				return;
			}
			finish({
				code: 1,
				stdout: Buffer.concat(stdoutChunks).toString("utf8"),
				stderr: Buffer.concat(stderrChunks).toString("utf8") || err.message,
			});
		});

		child.on("close", (code) => {
			if (signal?.aborted) {
				finish({
					code: 124,
					stdout: "",
					stderr: `${cmd[0]} timed out after ${TIMEOUT_MS / 1000}s`,
				});
				return;
			}
			finish({
				code: code ?? 1,
				stdout: Buffer.concat(stdoutChunks).toString("utf8"),
				stderr: Buffer.concat(stderrChunks).toString("utf8"),
			});
		});
	});
}

async function stepsFor(file: string): Promise<Step[]> {
	const ext = path.extname(file).toLowerCase();
	if (ZSH_BASENAMES.has(path.basename(file))) return [{ kind: "format", cmd: ["shfmt", "-ln=zsh", "-w", file] }];
	switch (ext) {
		case ".lua":
			return [{ kind: "format", cmd: ["stylua", file] }];
		case ".py":
			// Same order as conform: ruff_fix, ruff_format, ruff_organize_imports.
			// --exit-zero on fixes: only ruff hard errors (exit 2) count as failures.
			// --force-exclude: honour ruff's excludes even though we pass explicit paths.
			// No ruff --json lint here — Tier 2 batch (bin/lint) owns cheap lint; Tier 3
			// basedpyright CLI owns typecheck scoped to PY_FILES.
			return [
				{ kind: "format", label: "ruff check", cmd: ["ruff", "check", "--fix", "--exit-zero", "--force-exclude", file] },
				{ kind: "format", label: "ruff format", cmd: ["ruff", "format", "--force-exclude", file] },
				{
					kind: "format",
					label: "ruff check",
					cmd: ["ruff", "check", "--select", "I", "--fix", "--exit-zero", "--force-exclude", file],
				},
			];
		case ".go":
			// Per-file: goimports only. Package-level golangci-lint (supersedes vet) runs in
			// bin/lint batch to avoid cross-file false positives and package-context cost.
			return [{ kind: "format", cmd: ["goimports", "-w", file] }];
		case ".sh":
		case ".bash":
			return [{ kind: "format", cmd: ["shfmt", "-w", file] }];
		case ".zsh":
			return [{ kind: "format", cmd: ["shfmt", "-ln=zsh", "-w", file] }];
		case ".toml":
			return [{ kind: "format", cmd: ["tombi", "format", file] }];
		// .mdx intentionally not matched: nvim has no formatter/linter for mdx, so it gets trim only.
		case ".md":
			return [{ kind: "format", cmd: ["prettier", "--write", file] }];
		case ".json":
		case ".jsonc":
			return [{ kind: "format", cmd: ["prettier", "--write", file] }];
		case ".yml":
		case ".yaml":
			return [{ kind: "format", cmd: ["prettier", "--write", file] }];
		default:
			// Mirrors conform's `_` fallback: trim_whitespace for filetypes without a formatter.
			return [{ kind: "trim" }];
	}
}

// Same behaviour as conform's trim_whitespace, with three guards:
// - binary files (contain NUL) are left alone;
// - invalid UTF-8 is skipped rather than silently rewritten with replacement characters;
// - `\r` is not in the character class, so CRLF line endings are preserved.
async function trimTrailingWhitespace(file: string): Promise<void> {
	const bytes = await readFile(file);
	if (bytes.includes(0)) return;
	let text: string;
	try {
		text = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
	} catch {
		return;
	}
	const trimmed = text.replace(/[ \t\v\f]+$/gm, "");
	if (trimmed !== text) await writeFile(file, trimmed, "utf8");
}

async function run(cmd: string[], cwd: string): Promise<RunResult | undefined> {
	if (!which(cmd[0])) return undefined;
	const signal = AbortSignal.timeout(TIMEOUT_MS);
	return spawnProcess(cmd, cwd, signal);
}

// The file a write/edit tool call targets, or undefined for other tools.
function targetFile(toolName: string, input: unknown, cwd: string): string | undefined {
	if (toolName !== "write" && toolName !== "edit") return undefined;
	const target = (input as { path?: unknown } | undefined)?.path;
	return typeof target === "string" ? path.resolve(cwd, unwrapHashlineHeaderPath(target)) : undefined;
}

export default function formatLint(pi: ExtensionAPI) {
	pi.on("tool_result", async (event, ctx) => {
		if (event.isError) return;
		const file = targetFile(event.toolName, event.input, ctx.cwd);
		if (!file) return;
		// Successful write whose file is gone since (deleted or moved): nothing to format.
		if (!existsSync(file)) return;

		const notes: string[] = [];
		// Report a missing tool once per edit, not once per step that uses it.
		const reportedMissing = new Set<string>();
		const name = path.basename(file);

		for (const step of await stepsFor(file)) {
			if (step.kind === "trim") {
				await trimTrailingWhitespace(file);
				continue;
			}
			const result = await run(step.cmd, ctx.cwd);
			if (!result) {
				if (!reportedMissing.has(step.cmd[0])) {
					reportedMissing.add(step.cmd[0]);
					notes.push(`${step.cmd[0]} not found in PATH; skipped formatting for ${name}`);
				}
				continue;
			}
			if (result.code !== 0) {
				const output = (result.stdout + result.stderr).trim().slice(0, MAX_OUTPUT);
				notes.push(`${step.label ?? step.cmd[0]} (${name}):\n${output || `exit ${result.code}`}`);
			}
		}

		if (notes.length === 0) return;
		return { additionalContext: notes.join("\n\n") };
	});
}
