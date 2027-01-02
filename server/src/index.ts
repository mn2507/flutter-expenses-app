import { env } from "cloudflare:workers";
import { passOn, report } from "./problems.ts";

/**
 * Keeps people signed in to Google in the web app.
 *
 * A web page alone can only get access to Google Drive for an hour at a time.
 * This server exchanges a sign-in for a lasting permission and hands the page
 * a fresh one-hour token whenever it asks. It stores nothing: the permission
 * is kept, encrypted, in a cookie in the user's own browser. The data itself
 * goes straight between the browser and Google Drive.
 *
 * With the app lock on, the page sends a secret that it only has once the user
 * unlocked. The cookie then remembers its hash and is worthless without it.
 *
 * It also passes on the problem reports of people who agreed to send them.
 */

const SCOPE = "https://www.googleapis.com/auth/drive.appdata";
const SESSION = "__Host-session";
const LOGIN = "__Host-login";
// The longest a browser keeps a cookie. It is renewed on every use.
const SESSION_SECONDS = 400 * 24 * 60 * 60;

/** What the session cookie holds. */
interface Session {
	refreshToken: string;
	/** Hash of the secret the page has to send, when the app lock is on. */
	lock?: string;
}

/** What Google's token address answers, as far as it is used here. */
interface GoogleAnswer {
	access_token?: string;
	expires_in?: number;
	refresh_token?: string;
	scope?: string;
	error?: string;
}

export default {
	async fetch(request): Promise<Response> {
		try {
			return await route(request, new URL(request.url));
		} catch (error) {
			report("server", error instanceof Error ? error : { name: "Unknown" });
			throw error;
		}
	},
} satisfies ExportedHandler;

async function route(request: Request, url: URL): Promise<Response> {
	switch (`${request.method} ${url.pathname}`) {
		case "GET /auth/login":
			return fromElsewhere(request) ? redirect("/") : login(url);
		case "GET /auth/callback":
			return callback(request, url);
		case "POST /auth/token":
			return sameSite(request, url) ? token(request, url) : new Response(null, { status: 403 });
		case "POST /auth/logout":
			return sameSite(request, url)
				? answer(204, null, clearCookie(SESSION))
				: new Response(null, { status: 403 });
		case "POST /api/problem":
			return sameSite(request, url) ? passOn(request) : new Response(null, { status: 403 });
		default:
			return new Response("Not found", { status: 404 });
	}
}

/** Whether a link on another site led here. Only the app starts a login. */
function fromElsewhere(request: Request): boolean {
	const site = request.headers.get("Sec-Fetch-Site");
	return site === "cross-site" || site === "same-site";
}

/** Sends the user to Google. */
async function login(url: URL): Promise<Response> {
	const state = randomText();
	const verifier = randomText();
	const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier));
	const google = new URL("https://accounts.google.com/o/oauth2/v2/auth");
	google.search = new URLSearchParams({
		client_id: env.GOOGLE_CLIENT_ID,
		redirect_uri: `${url.origin}/auth/callback`,
		response_type: "code",
		scope: SCOPE,
		state,
		code_challenge: toBase64Url(new Uint8Array(digest)),
		code_challenge_method: "S256",
		// Google only gives a lasting permission when it asks for consent.
		access_type: "offline",
		prompt: "select_account consent",
	}).toString();
	return redirect(
		google.href,
		`${LOGIN}=${state}.${verifier}; Path=/; Max-Age=600; Secure; HttpOnly; SameSite=Lax`,
	);
}

/** Google sends the user back here. */
async function callback(request: Request, url: URL): Promise<Response> {
	const failed = () => redirect("/?signin=failed", clearCookie(LOGIN));
	const [state, verifier] = (readCookie(request, LOGIN) ?? "").split(".");
	const code = url.searchParams.get("code");
	if (!state || !verifier || !code || url.searchParams.get("state") !== state) {
		return failed();
	}
	const granted = await askGoogle({
		grant_type: "authorization_code",
		code,
		code_verifier: verifier,
		redirect_uri: `${url.origin}/auth/callback`,
	});
	const refreshToken = granted.body.refresh_token;
	// The user can untick the access to Drive and still continue.
	const allowed = (granted.body.scope ?? "").split(" ").includes(SCOPE);
	if (typeof refreshToken !== "string" || !allowed) {
		console.error(
			JSON.stringify({
				event: "sign_in_failed",
				status: granted.status,
				error: granted.body.error,
			}),
		);
		// Not when the user left access to Drive unticked, or opened an old address again.
		if (granted.status !== 200 && granted.body.error !== "invalid_grant") {
			reportGoogle("sign_in", granted);
		}
		return failed();
	}
	return redirect("/?signin=done", clearCookie(LOGIN), await sessionCookie({ refreshToken }));
}

/** Gives the page a token that works for about an hour. */
async function token(request: Request, url: URL): Promise<Response> {
	const session = await readSession(request);
	if (session === null) {
		return answer(401, { error: "signed_out" });
	}
	const secret = request.headers.get("X-Lock");
	const lock = secret ? await hash(secret) : undefined;
	if (session.lock !== undefined && session.lock !== lock) {
		return answer(401, { error: "locked" });
	}
	const { refreshToken } = session;
	const granted = await askGoogle({ grant_type: "refresh_token", refresh_token: refreshToken });
	if (granted.body.error === "invalid_grant") {
		// The user took the permission away, or it was not used for months.
		return answer(401, { error: "signed_out" }, clearCookie(SESSION));
	}
	if (typeof granted.body.access_token !== "string") {
		console.error(
			JSON.stringify({ event: "renew_failed", status: granted.status, error: granted.body.error }),
		);
		reportGoogle("renew", granted);
		return answer(502, { error: "google_unavailable" });
	}
	return answer(
		200,
		{ access_token: granted.body.access_token, expires_in: granted.body.expires_in },
		await sessionCookie({
			refreshToken,
			lock: url.searchParams.get("lock") === "off" ? undefined : lock,
		}),
	);
}

async function askGoogle(
	fields: Record<string, string>,
): Promise<{ status: number; body: GoogleAnswer }> {
	try {
		const response = await fetch("https://oauth2.googleapis.com/token", {
			method: "POST",
			body: new URLSearchParams({
				...fields,
				client_id: env.GOOGLE_CLIENT_ID,
				client_secret: env.GOOGLE_CLIENT_SECRET,
			}),
		});
		return { status: response.status, body: await response.json() };
	} catch {
		return { status: 0, body: { error: "unreachable" } };
	}
}

/** Google's answer is only repeated when it is a word of the standard, such as "invalid_client". */
function reportGoogle(
	area: string,
	{ status, body }: { status: number; body: GoogleAnswer },
): void {
	const word = /^[a-z_]{1,40}$/.exec(String(body.error))?.[0] ?? "";
	report(area, { name: "BadAnswer" }, `Answered ${status} ${word}`);
}

/** Whether the request comes from the web app itself, not from another site. */
function sameSite(request: Request, url: URL): boolean {
	return request.headers.get("Origin") === url.origin;
}

function redirect(location: string, ...cookies: Array<string>): Response {
	const headers = new Headers({ Location: location, "Cache-Control": "no-store" });
	for (const cookie of cookies) {
		headers.append("Set-Cookie", cookie);
	}
	return new Response(null, { status: 302, headers });
}

function answer(status: number, body: unknown, cookie?: string): Response {
	const headers = new Headers({
		"Cache-Control": "no-store",
		"X-Content-Type-Options": "nosniff",
	});
	if (cookie !== undefined) {
		headers.append("Set-Cookie", cookie);
	}
	return body === null
		? new Response(null, { status, headers })
		: Response.json(body, { status, headers });
}

function readCookie(request: Request, name: string): string | undefined {
	for (const part of (request.headers.get("Cookie") ?? "").split("; ")) {
		if (part.startsWith(`${name}=`)) {
			return part.slice(name.length + 1);
		}
	}
	return undefined;
}

function clearCookie(name: string): string {
	return `${name}=; Path=/; Max-Age=0; Secure; HttpOnly; SameSite=Lax`;
}

/** Reads the cookie: the permission, after the hash and a space with a lock. */
async function readSession(request: Request): Promise<Session | null> {
	const text = await unseal(readCookie(request, SESSION) ?? "");
	if (text === null) {
		return null;
	}
	const [first, second] = text.split(" ");
	return second === undefined ? { refreshToken: text } : { refreshToken: second, lock: first };
}

async function sessionCookie({ refreshToken, lock }: Session): Promise<string> {
	const text = lock === undefined ? refreshToken : `${lock} ${refreshToken}`;
	return `${SESSION}=${await seal(text)}; Path=/; Max-Age=${SESSION_SECONDS}; Secure; HttpOnly; SameSite=Strict`;
}

async function hash(text: string): Promise<string> {
	const bytes = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
	return toBase64Url(new Uint8Array(bytes));
}

async function cookieKey(): Promise<CryptoKey> {
	const bytes = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(env.COOKIE_SECRET));
	return crypto.subtle.importKey("raw", bytes, "AES-GCM", false, ["encrypt", "decrypt"]);
}

async function seal(text: string): Promise<string> {
	const iv = crypto.getRandomValues(new Uint8Array(12));
	const data = await crypto.subtle.encrypt(
		{ name: "AES-GCM", iv },
		await cookieKey(),
		new TextEncoder().encode(text),
	);
	return `${toBase64Url(iv)}.${toBase64Url(new Uint8Array(data))}`;
}

async function unseal(sealed: string): Promise<string | null> {
	const [iv, data] = sealed.split(".");
	if (!iv || !data) {
		return null;
	}
	try {
		const text = await crypto.subtle.decrypt(
			{ name: "AES-GCM", iv: fromBase64Url(iv) },
			await cookieKey(),
			fromBase64Url(data),
		);
		return new TextDecoder().decode(text);
	} catch {
		return null;
	}
}

function randomText(): string {
	return toBase64Url(crypto.getRandomValues(new Uint8Array(32)));
}

function toBase64Url(bytes: Uint8Array): string {
	return btoa(String.fromCharCode(...bytes))
		.replaceAll("+", "-")
		.replaceAll("/", "_")
		.replaceAll("=", "");
}

function fromBase64Url(text: string): Uint8Array<ArrayBuffer> {
	return Uint8Array.from(atob(text.replaceAll("-", "+").replaceAll("_", "/")), (c) =>
		c.charCodeAt(0),
	);
}
