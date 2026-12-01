import { defineConfig } from "vitest/config";

// Plain Node tests of the Worker's door, with Cloudflare Access faked.
export default defineConfig({
  test: { environment: "node", include: ["test/**/*.test.ts"] },
});
