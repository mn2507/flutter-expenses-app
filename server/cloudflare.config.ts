import { bindings, defineConfig } from "cf/config";
import * as entrypoint from "./src/index.ts" with { type: "cf-worker" };

export default defineConfig({
	worker: {
		name: "whalespend",
		compatibilityDate: "2026-12-17",
		entrypoint,
		domains: ["whalespend.mutwo.dev"],
		// Everything else is a file of the web app, served without running code.
		assets: { runWorkerFirst: ["/auth/*", "/api/*"] },
		observability: {
			enabled: true,
			// Addresses of sign-in requests hold one-time codes.
			redactQueryString: true,
			logs: { enabled: true },
			traces: { enabled: true, headSamplingRate: 0.05 },
		},
		env: {
			GOOGLE_CLIENT_ID: bindings.secret(),
			GOOGLE_CLIENT_SECRET: bindings.secret(),
			// Encrypts the cookie. Any long random text; changing it signs everyone out.
			COOKIE_SECRET: bindings.secret(),
		},
	},
});
