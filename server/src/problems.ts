import { waitUntil } from "cloudflare:workers";

/**
 * Problem reports, for Sentry. Those of the page pass through here, so that
 * Sentry never sees who sent them and the page needs to reach nobody else. What
 * goes wrong in this server is added to them: the kind of error, where in the
 * code it happened and a fixed word, never anything of a request.
 */

/** Public: it only allows sending reports. */
const SENTRY =
	"https://o4512654469693440.ingest.de.sentry.io/api/4512703305613392/envelope/?sentry_version=7&sentry_key=1264d920694164445d78c6fb6dfd3e46";
const MOST_BYTES = 200_000;
const MOST_REPORTS = 5;

const reported = new Set<string>();

/** Nothing is sent while someone works on the server. */
async function send(envelope: BodyInit): Promise<void> {
	if (!import.meta.env.PROD) {
		return;
	}
	try {
		await fetch(SENTRY, {
			method: "POST",
			headers: { "Content-Type": "application/x-sentry-envelope" },
			body: envelope,
		});
	} catch {
		// Reports are a convenience.
	}
}

/** Passes on a report the page made. Of the request, only its content goes along. */
export async function passOn(request: Request): Promise<Response> {
	const parts: Array<Uint8Array<ArrayBuffer>> = [];
	let size = 0;
	const body: ReadableStream<Uint8Array<ArrayBuffer>> | null = request.body;
	for await (const part of body ?? []) {
		size += part.length;
		if (size > MOST_BYTES) {
			return new Response(null, { status: 413 });
		}
		parts.push(part);
	}
	await send(new Blob(parts));
	return new Response(null, { status: 204 });
}

/** Reports something wrong in this server, each cause once. [value] is text of our own. */
export function report(area: string, error: { name: string; stack?: string }, value = ""): void {
	const frames = [
		...(error.stack ?? "").matchAll(/at (?:(.+?) \()?\S*?([\w.-]+):(\d+):(\d+)\)?$/gm),
	]
		.map(([, name, file, line, column]) => ({
			function: name ?? "?",
			filename: file,
			lineno: Number(line),
			colno: Number(column),
			in_app: true,
		}))
		.toReversed();
	const cause = JSON.stringify([area, error.name, value, frames.at(-1)]);
	if (reported.size >= MOST_REPORTS || reported.has(cause)) {
		return;
	}
	reported.add(cause);
	const event = {
		event_id: crypto.randomUUID().replaceAll("-", ""),
		timestamp: Date.now() / 1000,
		platform: "javascript",
		level: "error",
		environment: "release",
		tags: { area },
		exception: {
			values: [{ type: error.name, value, ...(frames.length > 0 && { stacktrace: { frames } }) }],
		},
		contexts: { runtime: { name: "cloudflare" } },
		sdk: { name: "whalespend.server", version: "1", settings: { infer_ip: "never" } },
	};
	waitUntil(
		send(
			[{ event_id: event.event_id }, { type: "event" }, event]
				.map((line) => JSON.stringify(line))
				.join("\n"),
		),
	);
}
