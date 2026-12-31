import { exports } from "cloudflare:workers";
import { afterEach, beforeEach, expect, it, vi } from "vite-plus/test";

const SITE = "https://app.example";
const SCOPE = "https://www.googleapis.com/auth/drive.appdata";

let google: {
	access_token?: string;
	expires_in?: number;
	refresh_token?: string;
	scope?: string;
	error?: string;
};
let asked: Array<URLSearchParams>;

beforeEach(() => {
	google = {
		access_token: "short",
		expires_in: 3599,
		refresh_token: "lasting-secret",
		scope: SCOPE,
	};
	asked = [];
	vi.stubGlobal("fetch", async (input: string, init: RequestInit) => {
		expect(input).toBe("https://oauth2.googleapis.com/token");
		asked.push(new URLSearchParams(String(init.body)));
		return Response.json(google, { status: google.error === undefined ? 200 : 400 });
	});
});
afterEach(() => vi.unstubAllGlobals());

const call = (path: string, init: RequestInit = {}) =>
	exports.default.fetch(new Request(SITE + path, { redirect: "manual", ...init }));
const post = (path: string, cookie = "", origin = SITE, extra: Record<string, string> = {}) =>
	call(path, { method: "POST", headers: { Origin: origin, Cookie: cookie, ...extra } });
const cookies = (r: Response) => r.headers.getSetCookie().map((c) => c.split(";")[0] ?? "");

async function signIn(): Promise<{ back: Response; session: string }> {
	const away = await call("/auth/login");
	const state = new URL(away.headers.get("Location") ?? "").searchParams.get("state") ?? "";
	const back = await call(`/auth/callback?code=abc&state=${state}`, {
		headers: { Cookie: cookies(away)[0] ?? "" },
	});
	return { back, session: cookies(back).find((c) => c.startsWith("__Host-session=")) ?? "" };
}

it("asks Google for lasting access to the app's own folder only", async () => {
	const url = new URL((await call("/auth/login")).headers.get("Location") ?? "");
	expect(url.origin).toBe("https://accounts.google.com");
	expect(url.searchParams.get("scope")).toBe(SCOPE);
	expect(url.searchParams.get("access_type")).toBe("offline");
	expect(url.searchParams.get("redirect_uri")).toBe(`${SITE}/auth/callback`);
});

it("signs in, then gives the page short-lived tokens", async () => {
	const { back, session } = await signIn();
	expect(back.headers.get("Location")).toBe("/?signin=done");
	expect(asked[0]?.get("code_verifier")).toBeTruthy();
	const set = back.headers.getSetCookie().find((c) => c.startsWith("__Host-session="));
	expect(set).toContain("HttpOnly");
	expect(set).toContain("SameSite=Strict");
	expect(set).not.toContain("lasting-secret");

	const r = await post("/auth/token", session);
	expect(await r.json()).toEqual({ access_token: "short", expires_in: 3599 });
	expect(asked[1]?.get("refresh_token")).toBe("lasting-secret");
});

it("refuses a return from Google that this browser did not start", async () => {
	const away = await call("/auth/login");
	const r = await call("/auth/callback?code=abc&state=other", {
		headers: { Cookie: cookies(away)[0] ?? "" },
	});
	expect(r.headers.get("Location")).toBe("/?signin=failed");
	expect(asked).toHaveLength(0);
});

it("does not start a login for a link on another site", async () => {
	for (const site of ["cross-site", "same-site"]) {
		const r = await call("/auth/login", { headers: { "Sec-Fetch-Site": site } });
		expect(r.headers.get("Location")).toBe("/");
		expect(r.headers.getSetCookie()).toEqual([]);
	}
	const own = await call("/auth/login", { headers: { "Sec-Fetch-Site": "same-origin" } });
	expect(own.headers.get("Location")).toContain("https://accounts.google.com/");
});

it("does not sign in when access to Drive was left unticked", async () => {
	google.scope = "openid";
	expect((await signIn()).back.headers.get("Location")).toBe("/?signin=failed");
});

it("refuses other sites, missing cookies and changed cookies", async () => {
	const { session } = await signIn();
	expect((await post("/auth/token", session, "https://evil.example")).status).toBe(403);
	expect((await post("/auth/logout", session, "https://evil.example")).status).toBe(403);
	expect((await post("/auth/token")).status).toBe(401);
	expect((await post("/auth/token", `${session.slice(0, -4)}AAAA`)).status).toBe(401);
});

it("signs out when Google ends the permission, but not when Google is down", async () => {
	const { session } = await signIn();
	google = { error: "internal_failure" };
	const down = await post("/auth/token", session);
	expect(down.status).toBe(502);
	expect(down.headers.getSetCookie()).toEqual([]);

	google = { error: "invalid_grant" };
	const ended = await post("/auth/token", session);
	expect(ended.status).toBe(401);
	expect(ended.headers.getSetCookie()[0]).toContain("__Host-session=; Path=/; Max-Age=0");
});

it("needs the page's secret once the app lock was used, until it is turned off", async () => {
	const { session } = await signIn();
	const unlocked = { "X-Lock": "secret" };
	const locked = cookies(await post("/auth/token", session, SITE, unlocked))[0] ?? "";

	const wrong: Array<Record<string, string>> = [{}, { "X-Lock": "" }, { "X-Lock": "wrong" }];
	for (const extra of wrong) {
		for (const path of ["/auth/token", "/auth/token?lock=off"]) {
			const r = await post(path, locked, SITE, extra);
			expect(r.status).toBe(401);
			expect(await r.json()).toEqual({ error: "locked" });
			expect(r.headers.getSetCookie()).toEqual([]);
		}
	}
	expect(asked).toHaveLength(2);
	expect((await post("/auth/token", locked, SITE, unlocked)).status).toBe(200);

	const open = cookies(await post("/auth/token?lock=off", locked, SITE, unlocked))[0] ?? "";
	expect((await post("/auth/token", open)).status).toBe(200);
});
