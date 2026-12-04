import * as path from "node:path";
import type { ExtensionAPI } from "@oh-my-pi/pi-coding-agent";
import { unwrapHashlineHeaderPath } from "@oh-my-pi/pi-coding-agent";

// Mirrors the nvim config (conform.nvim + nvim-lint) so agent edits end up in the same
// shape as editor saves. Steps run in order after each successful write/edit.
// LSP formatting is off globally (`lsp.formatOnWrite: false`), so these hooks are the formatter of record.
const MAX_OUTPUT = 4000;
// Generous compared to conform's 500ms (which is for interactive saves); cold starts of prettier/ruff can be slow.
const TIMEOUT_MS = 15_000;
// Basenames nvim detects as zsh (no extension).
const ZSH_BASENAMES = new Set([".zshrc", ".zshenv", ".zprofile", ".zlogin", ".zlogout"]);

type Step = { kind: "format" | "lint"; cmd: string[] } | { kind: "trim" };

async function stepsFor(file: string): Promise<Step[]> {
	const ext = path.extname(file).toLowerCase();
	if (ZSH_BASENAMES.has(path.basename(file))) return [{ kind: "format", cmd: ["shfmt", "-ln=zsh", "-w", file] }];
	switch (ext) {
		case ".lua":
			return [{ kind: "format", cmd: ["stylua", file] }];
		case ".py":
			// Same order as conform: ruff_fix, ruff_format, ruff_organize_imports.
			// --force-exclude: honour ruff's excludes even though we pass explicit paths.
			return [
				{ kind: "format", cmd: ["ruff", "check", "--fix", "--force-exclude", file] },
				{ kind: "format", cmd: ["ruff", "format", "--force-exclude", file] },
				{ kind: "format", cmd: ["ruff", "check", "--select", "I", "--fix", "--force-exclude", file] },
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
				{ kind: "lint", cmd: ["tombi", "lint", "--quiet", file] },
			];
		case ".md":
			// .mdx intentionally not matched: nvim has no formatter/linter for mdx, so it gets trim only.
			return [
				{ kind: "format", cmd: ["prettier", "--write", file] },
				{ kind: "lint", cmd: ["markdownlint", file] },
			];
		case ".json":
		case ".jsonc":
			return [{ kind: "format", cmd: ["prettier", "--write", file] }];
		case ".yml":
		case ".yaml": {
			const steps: Step[] = [{ kind: "format", cmd: ["prettier", "--write", file] }];
			const text = await Bun.file(file).text();
			if (text.includes("AWSTemplateFormatVersion") || /Type:\s*['"]?AWS::/.test(text)) {
				steps.push({ kind: "lint", cmd: ["cfn-lint", file] });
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

async function run(cmd: string[], cwd: string): Promise<{ code: number; output: string } | undefined> {
	if (!Bun.which(cmd[0])) return undefined;
	const signal = AbortSignal.timeout(TIMEOUT_MS);
	const proc = Bun.spawn(cmd, { cwd, stdout: "pipe", stderr: "pipe", signal });
	const [stdout, stderr, code] = await Promise.all([
		new Response(proc.stdout).text(),
		new Response(proc.stderr).text(),
		proc.exited,
	]);
	if (signal.aborted) return { code: 124, output: `${cmd[0]} timed out after ${TIMEOUT_MS / 1000}s` };
	return { code, output: (stdout + stderr).trim().slice(0, MAX_OUTPUT) };
}

export default function formatLint(pi: ExtensionAPI) {
	pi.on("tool_result", async (event, ctx) => {
		if (event.isError) return;
		if (event.toolName !== "write" && event.toolName !== "edit") return;
		const target = (event.input as { path?: unknown } | undefined)?.path;
		if (typeof target !== "string") return;
		const file = path.resolve(ctx.cwd, unwrapHashlineHeaderPath(target));

		const notes: string[] = [];
		// Report a missing tool once per edit, not once per step that uses it.
		const reportedMissing = new Set<string>();
		for (const step of await stepsFor(file)) {
			if (step.kind === "trim") {
				await trimTrailingWhitespace(file);
				continue;
			}
			const result = await run(step.cmd, ctx.cwd);
			if (!result) {
				if (!reportedMissing.has(step.cmd[0])) {
					reportedMissing.add(step.cmd[0]);
					notes.push(`${step.cmd[0]} not found in PATH; skipped ${step.kind} for ${path.basename(file)}`);
				}
				continue;
			}
			if (result.code !== 0 || step.kind === "lint") {
				if (result.output) notes.push(`${step.cmd[0]} ${step.kind} (${path.basename(file)}):\n${result.output}`);
			}
		}
		if (notes.length === 0) return;
		return { additionalContext: notes.join("\n\n") };
	});
}
