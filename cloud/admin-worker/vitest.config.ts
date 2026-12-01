import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { defineConfig, type Plugin } from "vitest/config";

const TEXT = "?as-text";

/**
 * The Worker imports the console's files as text (the Text rule in
 * wrangler.jsonc). Here they load the same way, but only for the Worker:
 * the console's own logic (static/review.mjs) is still imported as a real
 * module by its tests.
 */
function staticAsText(): Plugin {
  return {
    name: "static-as-text",
    enforce: "pre",
    resolveId(source, importer) {
      if (importer?.endsWith("/src/index.ts") && source.startsWith("../static/")) {
        return resolve(importer, "..", source) + TEXT;
      }
      return null;
    },
    load(id) {
      if (!id.endsWith(TEXT)) return null;
      return `export default ${JSON.stringify(readFileSync(id.slice(0, -TEXT.length), "utf8"))};`;
    },
  };
}

// Plain Node tests of the Worker's door and the console's logic.
export default defineConfig({
  plugins: [staticAsText()],
  test: { environment: "node", include: ["test/**/*.test.ts"] },
});
