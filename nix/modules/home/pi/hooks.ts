import { spawnSync } from "node:child_process";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";

const writingReview = "@writingReview@";
const commitWrapBefore = "@commitWrapBefore@";
const commitWrapAfter = "@commitWrapAfter@";
const commentReview = "@commentReview@";

const writingCommands: string[] = @writingCommands@;

const wrapCommands: string[] = @wrapCommands@;

type HookInput = {
	session: string;
	call: string;
	cwd: string;
	tool: string;
	input: {
		command?: string;
		file?: string;
		text?: string;
	};
};

function escapeRegExp(value: string): string {
	return value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function matchesCommand(command: string, prefixes: string[]): boolean {
	return prefixes.some((prefix) => {
		const pattern = new RegExp(`(?:^|[^A-Za-z0-9_])${escapeRegExp(prefix)}(?:\\s|$)`);
		return pattern.test(command);
	});
}

function hookInput(
	ctx: ExtensionContext,
	toolCallId: string,
	tool: string,
	input: HookInput["input"],
): HookInput {
	return {
		session: ctx.sessionManager.getSessionId(),
		call: toolCallId,
		cwd: ctx.cwd,
		tool,
		input,
	};
}

// If a hook fails, the tool call still goes ahead
function runHook(ctx: ExtensionContext, executable: string, input: HookInput): string | undefined {
	const result = spawnSync(executable, {
		cwd: input.cwd,
		input: JSON.stringify(input),
		encoding: "utf8",
		timeout: 10_000,
		maxBuffer: 4 * 1024 * 1024,
	});
	if (result.error || result.status !== 0) {
		ctx.ui.notify(`${executable} failed: ${result.error?.message ?? result.stderr.trim()}`, "warning");
		return undefined;
	}
	return result.stdout.trim();
}

function runHookJson(ctx: ExtensionContext, executable: string, input: HookInput): any | undefined {
	const output = runHook(ctx, executable, input);
	return output ? JSON.parse(output) : undefined;
}

function appendContext(result: any, context: string | undefined) {
	if (!context) return undefined;
	return {
		...result,
		content: [...result.content, { type: "text", text: context }],
	};
}

export default function hooksExtension(pi: ExtensionAPI): void {
	pi.on("tool_call", async (event, ctx) => {
		if (event.toolName !== "bash") return undefined;
		const command = event.input.command as string;
		const input = hookInput(ctx, event.toolCallId, event.toolName, { command });

		if (matchesCommand(command, writingCommands)) {
			const review = runHookJson(ctx, writingReview, input);
			if (review?.block === true) {
				return { block: true, reason: review.reason as string };
			}
		}

		if (matchesCommand(command, wrapCommands)) {
			runHook(ctx, commitWrapBefore, input);
		}
		return undefined;
	});

	pi.on("tool_result", async (event, ctx) => {
		if (event.toolName === "bash") {
			const command = event.input.command as string;
			if (!matchesCommand(command, wrapCommands)) return undefined;
			const input = hookInput(ctx, event.toolCallId, event.toolName, { command });
			const result = runHookJson(ctx, commitWrapAfter, input);
			return appendContext(event.result, result?.context as string | undefined);
		}

		if (event.toolName !== "edit" && event.toolName !== "write") return undefined;
		const inserted = event.toolName === "edit"
			? (event.input.edits as Array<{ newText: string }>).map((edit) => edit.newText).join("\n")
			: (event.input.content as string);
		const input = hookInput(ctx, event.toolCallId, event.toolName, {
			file: event.input.path as string,
			text: inserted,
		});
		const result = runHookJson(ctx, commentReview, input);
		return appendContext(event.result, result?.context as string | undefined);
	});
}
