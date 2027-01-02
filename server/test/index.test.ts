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
afterEach(() => {
	vi.unstubAllGlobals();
	vi.unstubAllEnvs();
});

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

it("passes reports of the page on to Sentry without anything of the visitor", async () => {
	vi.stubEnv("PROD", true);
	const sent: Array<[string, RequestInit]> = [];
	vi.stubGlobal("fetch", async (to: string, init: RequestInit) => {
		sent.push([to, init]);
		return new Response();
	});
	const headers = { Origin: SITE, Cookie: "__Host-session=x", "CF-Connecting-IP": "203.0.113.7" };
	const problem = (body: string, extra = {}) =>
		call("/api/problem", { method: "POST", headers: { ...headers, ...extra }, body });

	expect((await problem("{}\n{}")).status).toBe(204);
	const [to, init] = sent[0] ?? ["", {}];
	expect(new URL(to).host).toBe("o4512654469693440.ingest.de.sentry.io");
	expect(init.headers).toEqual({ "Content-Type": "application/x-sentry-envelope" });
	expect(await new Response(init.body).text()).toBe("{}\n{}");

	expect((await problem("{}", { Origin: "https://evil.example" })).status).toBe(403);
	expect((await problem("x".repeat(300_000))).status).toBe(413);
	expect(sent).toHaveLength(1);
});

it("reports that Google refused, without what it said", async () => {
	const { session } = await signIn();
	vi.stubEnv("PROD", true);
	const sent: Array<string> = [];
	vi.stubGlobal("fetch", async (to: string, init: RequestInit) => {
		if (to.startsWith("https://oauth2.googleapis.com/")) {
			return Response.json({ error: "Secret text of Google" }, { status: 500 });
		}
		sent.push(String(init.body));
		return new Response();
	});
	expect((await post("/auth/token", session)).status).toBe(502);
	expect((await post("/auth/token", session)).status).toBe(502);
	expect(sent).toHaveLength(1);
	expect(sent[0]).toContain('"value":"Answered 500 "');
	expect(sent[0]).toContain('"infer_ip":"never"');
	expect(sent[0]).not.toMatch(/secret/i);
});
