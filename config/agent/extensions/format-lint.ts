import { mkdtemp, rm } from "node:fs/promises";
import * as os from "node:os";
import * as path from "node:path";
import type { ExtensionAPI } from "@oh-my-pi/pi-coding-agent";
import { createRequire } from "node:module";
const require = createRequire(import.meta.url);
let unwrapHashlineHeaderPath: (p: string) => string;
try {
  unwrapHashlineHeaderPath = require("@oh-my-pi/pi-coding-agent").unwrapHashlineHeaderPath;
} catch {
  unwrapHashlineHeaderPath = require("@earendil-works/pi-coding-agent").unwrapHashlineHeaderPath;
}
if (!unwrapHashlineHeaderPath) {
  try { unwrapHashlineHeaderPath = require("@earendil-works/pi-coding-agent").unwrapHashlineHeaderPath; } catch {}
}
if (!unwrapHashlineHeaderPath) unwrapHashlineHeaderPath = (p: string) => p;

// Mirrors the nvim config (conform.nvim + nvim-lint) so agent edits end up in the same shape as editor saves.
// Shared by both pi and OMP (same .pi configDir, symlinked from config/agent/extensions).
// Formatters run after each successful write/edit. LSP formatting is off globally (`lsp.formatOnWrite: false`),
// so these hooks are the formatter of record.
// Lint runs after formatting and reports only findings on lines this tool call added or changed.
const MAX_OUTPUT = 4000;
// Generous compared to conform's 500ms (which is for interactive saves); cold starts of prettier/ruff can be slow.
const TIMEOUT_MS = 15_000;
// Basenames nvim detects as zsh (no extension).
const ZSH_BASENAMES = new Set([".zshrc", ".zshenv", ".zprofile", ".zlogin", ".zlogout"]);

type Finding = { line: number; text: string };
type RunResult = { code: number; stdout: string; stderr: string };
type Step =
	| { kind: "format"; cmd: string[]; label?: string }
	| { kind: "lint"; cmd: string[]; label: string; parse: (r: RunResult) => Finding[] }
	| { kind: "trim" };

// Tools print nothing (not "[]") when clean in some modes, so empty stdout means no findings.
function parseJson<T>(stdout: string): T[] {
	return stdout.trim() ? (JSON.parse(stdout) as T[]) : [];
}

const ruffFindings = (r: RunResult): Finding[] =>
	parseJson<{ code: string; message: string; location: { row: number } }>(r.stdout).map((d) => ({
		line: d.location.row,
		text: `${d.code} ${d.message}`,
	}));

const markdownlintFindings = (r: RunResult): Finding[] =>
	parseJson<{ lineNumber: number; ruleNames: string[]; ruleDescription: string; errorDetail: string | null }>(
		r.stdout,
	).map((d) => ({
		line: d.lineNumber,
		text: `${d.ruleNames[0]} ${d.ruleDescription}${d.errorDetail ? `: ${d.errorDetail}` : ""}`,
	}));

const cfnFindings = (r: RunResult): Finding[] =>
	parseJson<{ Rule: { Id: string }; Message: string; Location: { Start: { LineNumber: number } } }>(r.stdout).map(
		(d) => ({ line: d.Location.Start.LineNumber, text: `${d.Rule.Id} ${d.Message}` }),
	);

// `--diagnostics-format github` writes one `::error file=…,line=N,…::message` line per diagnostic to stderr.
const tombiFindings = (r: RunResult): Finding[] =>
	[...r.stderr.matchAll(/^::\w+ [^\n]*?\bline=(\d+)[^\n]*?::(.*)$/gm)].map((m) => ({
		line: Number(m[1]),
		text: m[2],
	}));

async function stepsFor(file: string, text: () => Promise<string>): Promise<Step[]> {
	const ext = path.extname(file).toLowerCase();
	if (ZSH_BASENAMES.has(path.basename(file))) return [{ kind: "format", cmd: ["shfmt", "-ln=zsh", "-w", file] }];
	switch (ext) {
		case ".lua":
			return [{ kind: "format", cmd: ["stylua", file] }];
		case ".py":
			// Same order as conform: ruff_fix, ruff_format, ruff_organize_imports. --exit-zero on fixes: only ruff
			// errors (exit 2) count as formatter failures; lint findings come from the lint step below.
			// --force-exclude: honour ruff's excludes even though we pass explicit paths.
			return [
				{ kind: "format", label: "ruff check", cmd: ["ruff", "check", "--fix", "--exit-zero", "--force-exclude", file] },
				{ kind: "format", label: "ruff format", cmd: ["ruff", "format", "--force-exclude", file] },
				{
					kind: "format",
					label: "ruff check",
					cmd: ["ruff", "check", "--select", "I", "--fix", "--exit-zero", "--force-exclude", file],
				},
				{
					kind: "lint",
					label: "ruff check",
					cmd: ["ruff", "check", "--output-format", "json", "--exit-zero", "--force-exclude", file],
					parse: ruffFindings,
				},
			];
		case ".go":
			return [{ kind: "format", cmd: ["goimports", "-w", file] }];
		case ".sh":
		case ".bash":
			return [{ kind: "format", cmd: ["shfmt", "-w", file] }];
		case ".zsh":
			return [{ kind: "format", cmd: ["shfmt", "-ln=zsh", "-w", file] }];
		case ".toml":
			return [
				{ kind: "format", cmd: ["tombi", "format", file] },
				{
					kind: "lint",
					label: "tombi lint",
					cmd: ["tombi", "lint", "--diagnostics-format", "github", file],
					parse: tombiFindings,
				},
			];
		// .mdx intentionally not matched: nvim has no formatter/linter for mdx, so it gets trim only.
		case ".md":
			return [
				{ kind: "format", cmd: ["prettier", "--write", file] },
				{ kind: "lint", label: "markdownlint", cmd: ["markdownlint", "--json", file], parse: markdownlintFindings },
			];
		case ".json":
		case ".jsonc":
			return [{ kind: "format", cmd: ["prettier", "--write", file] }];
		case ".yml":
		case ".yaml": {
			const steps: Step[] = [{ kind: "format", cmd: ["prettier", "--write", file] }];
			const content = await text();
			if (content.includes("AWSTemplateFormatVersion") || /Type:\s*['"]?AWS::/.test(content)) {
				steps.push({
					kind: "lint",
					label: "cfn-lint",
					cmd: ["cfn-lint", "--format", "json", "--non-zero-exit-code", "none", file],
					parse: cfnFindings,
				});
			}
			return steps;
		}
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
	const bytes = new Uint8Array(await Bun.file(file).arrayBuffer());
	if (bytes.includes(0)) return;
	let text: string;
	try {
		text = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
	} catch {
		return;
	}
	const trimmed = text.replace(/[ \t\v\f]+$/gm, "");
	if (trimmed !== text) await Bun.write(file, trimmed);
}

async function run(cmd: string[], cwd: string): Promise<RunResult | undefined> {
	if (!Bun.which(cmd[0])) return undefined;
	const signal = AbortSignal.timeout(TIMEOUT_MS);
	const proc = Bun.spawn(cmd, { cwd, stdout: "pipe", stderr: "pipe", signal });
	const [stdout, stderr, code] = await Promise.all([
		new Response(proc.stdout).text(),
		new Response(proc.stderr).text(),
		proc.exited,
	]);
	if (signal.aborted) return { code: 124, stdout: "", stderr: `${cmd[0]} timed out after ${TIMEOUT_MS / 1000}s` };
	return { code, stdout, stderr };
}

// 1-based inclusive line ranges of `file` that differ from `before` (null: the file did not exist).
async function changedRanges(before: Uint8Array | null, file: string, cwd: string): Promise<[number, number][]> {
	let oldPath = "/dev/null";
	let dir: string | undefined;
	try {
		if (before) {
			dir = await mkdtemp(path.join(os.tmpdir(), "format-lint-"));
			oldPath = path.join(dir, "before");
			await Bun.write(oldPath, before);
		}
		const proc = Bun.spawn(["git", "diff", "--no-index", "--no-ext-diff", "--no-color", "--unified=0", oldPath, file], {
			cwd,
			stdout: "pipe",
			stderr: "pipe",
		});
		const [out] = await Promise.all([new Response(proc.stdout).text(), proc.exited]);
		const ranges: [number, number][] = [];
		// Hunk header: `@@ -a[,b] +c[,d] @@`; d = 0 is a pure deletion, which adds no lines to report.
		for (const m of out.matchAll(/^@@ -\S+ \+(\d+)(?:,(\d+))? @@/gm)) {
			const start = Number(m[1]);
			const count = m[2] === undefined ? 1 : Number(m[2]);
			if (count > 0) ranges.push([start, start + count - 1]);
		}
		return ranges;
	} finally {
		if (dir) await rm(dir, { recursive: true, force: true });
	}
}

// The file a write/edit tool call targets, or undefined for other tools.
function targetFile(toolName: string, input: unknown, cwd: string): string | undefined {
	if (toolName !== "write" && toolName !== "edit") return undefined;
	const target = (input as { path?: unknown } | undefined)?.path;
	return typeof target === "string" ? path.resolve(cwd, unwrapHashlineHeaderPath(target)) : undefined;
}

export default function formatLint(pi: ExtensionAPI) {
	// Content of each write/edit target before its tool call, keyed by toolCallId. Lint is scoped to what the call changed.
	const beforeCall = new Map<string, Uint8Array | null>();

	pi.on("tool_call", async (event, ctx) => {
		const file = targetFile(event.toolName, event.input, ctx.cwd);
		if (!file) return;
		const existing = Bun.file(file);
		beforeCall.set(event.toolCallId, (await existing.exists()) ? new Uint8Array(await existing.arrayBuffer()) : null);
	});

	pi.on("tool_result", async (event, ctx) => {
		const before = beforeCall.get(event.toolCallId);
		beforeCall.delete(event.toolCallId);
		if (event.isError) return;
		const file = targetFile(event.toolName, event.input, ctx.cwd);
		if (!file || before === undefined) return;
		// Successful write whose file is gone since (deleted or moved): nothing to format.
		if (!(await Bun.file(file).exists())) return;

		const notes: string[] = [];
		// Report a missing tool once per edit, not once per step that uses it.
		const reportedMissing = new Set<string>();
		const name = path.basename(file);
		const lints: Extract<Step, { kind: "lint" }>[] = [];

		for (const step of await stepsFor(file, () => Bun.file(file).text())) {
			if (step.kind === "trim") {
				await trimTrailingWhitespace(file);
				continue;
			}
			if (step.kind === "lint") {
				lints.push(step);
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

		// Lint runs on the post-format file. Changed lines are measured against the pre-call content,
		// so formatter edits that touch old lines also count.
		if (lints.length > 0) {
			const ranges = await changedRanges(before, file, ctx.cwd);
			const isChanged = (line: number) => ranges.some(([from, to]) => line >= from && line <= to);
			for (const step of lints) {
				if (ranges.length === 0) break;
				const result = await run(step.cmd, ctx.cwd);
				if (!result) {
					if (!reportedMissing.has(step.cmd[0])) {
						reportedMissing.add(step.cmd[0]);
						notes.push(`${step.cmd[0]} not found in PATH; skipped ${step.label} for ${name}`);
					}
					continue;
				}
				const findings = step.parse(result);
				// Nonzero exit without findings: the tool failed, so say so rather than report nothing.
				if (result.code !== 0 && findings.length === 0) {
					const output = (result.stdout + result.stderr).trim().slice(0, MAX_OUTPUT);
					notes.push(`${step.label} failed (${name}):\n${output || `exit ${result.code}`}`);
					continue;
				}
				const fresh = findings.filter((f) => isChanged(f.line));
				if (fresh.length > 0) {
					notes.push(`${step.label} (${name}), lines you changed:\n${fresh.map((f) => `L${f.line}: ${f.text}`).join("\n")}`);
				}
			}
		}

		if (notes.length === 0) return;
		return { additionalContext: notes.join("\n\n") };
	});
}
