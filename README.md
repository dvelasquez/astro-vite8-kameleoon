# Kameleoon Node.js SDK + Astro + Vite 8 — Reproduction Repository

This repository reproduces a CJS/ESM compatibility issue with the Kameleoon Node.js SDK satellite packages when used with Astro (SSR) and Vite 8 in a production deployment.

## Versions

| Dependency | Version |
|---|---|
| `@kameleoon/nodejs-sdk` | 5.20.0 |
| `@kameleoon/nodejs-requester` | 1.2.0 |
| `@kameleoon/nodejs-event-source` | 1.1.0 |
| `@kameleoon/nodejs-visitor-code-manager` | 1.1.0 |
| `astro` | 6.1.0 |
| `vite` | 8.0.3 |
| `@astrojs/node` | 10.0.4 |
| Node.js | >= 22.12.0 |
| pnpm | >= 10 |

## The Problem

When building an Astro SSR application that uses the Kameleoon Node.js SDK and deploying **only the build output** (without `node_modules`) — which is a standard deployment pattern for SSR apps (e.g., Docker) — the application fails at runtime with:

```
Error [ERR_MODULE_NOT_FOUND]: Cannot find package '@kameleoon/nodejs-sdk'
imported from /app/dist/server/chunks/index_XXXXX.mjs
```

### Root Cause

The Kameleoon package ecosystem has an **asymmetry in module formats**:

| Package | `exports` map | ESM build | CJS build |
|---|---|---|---|
| `@kameleoon/nodejs-sdk` | **Yes** (`require` + `import`) | **Yes** (`nodejs-sdk.es.min.js`) | Yes (`nodejs-sdk.cjs.min.js`) |
| `@kameleoon/nodejs-requester` | No | **No** | Yes (only `dist/index.js`) |
| `@kameleoon/nodejs-event-source` | No | **No** | Yes (only `dist/index.js`) |
| `@kameleoon/nodejs-visitor-code-manager` | No | **No** | Yes (only `dist/index.js`) |

This asymmetry causes the following behavior during Vite's SSR build:

1. **`@kameleoon/nodejs-sdk`** has a proper `exports` map with an `"import"` condition. Vite recognizes it as ESM-capable and **leaves it as an external dependency** — the build output emits:
   ```js
   import { KameleoonClient } from "@kameleoon/nodejs-sdk";
   ```

2. **The satellite packages** (`nodejs-requester`, `nodejs-event-source`, `nodejs-visitor-code-manager`) are CJS-only with no `exports` map and no ESM build. Vite **bundles them inline** with CJS interop helpers. However, their bundled code still contains internal `require("@kameleoon/nodejs-sdk")` calls.

3. **At runtime** in a production deployment where only `dist/` is present (no `node_modules`), both the top-level ESM `import` and the bundled CJS `require` of `@kameleoon/nodejs-sdk` fail because the package simply doesn't exist on disk.

### Why It Works in Development

In development mode (`astro dev`), this issue does **not** occur because:
- Vite's dev server automatically shims CJS-to-ESM on the fly
- All packages are available in `node_modules`

The problem only manifests in **production builds** when deployed without `node_modules`.

## Reproducing the Issue

### Prerequisites

- Node.js >= 22.12.0
- pnpm >= 10

### Quick Reproduction (automated)

```bash
# 1. Clone and install
pnpm install

# 2. Run the reproduction script
./scripts/reproduce.sh
```

The script will:
1. Build the project (`pnpm build`)
2. Copy **only** `dist/` to a clean temp directory (simulating a Docker deployment without `node_modules`)
3. Start the Node.js server from that clean directory
4. Make a request to trigger the error
5. Display the error output

### Expected Output

```
=== Server output ===
[@astrojs/node] Server listening on http://localhost:4321

[ERROR] Error [ERR_MODULE_NOT_FOUND]: Cannot find package '@kameleoon/nodejs-sdk'
imported from /private/tmp/astro-kameleoon-deploy/dist/server/chunks/index_XXXXX.mjs
    at Object.getPackageJSONURL (node:internal/modules/package_json_reader:316:9)
    at packageResolve (node:internal/modules/esm/resolve:768:81)
    at moduleResolve (node:internal/modules/esm/resolve:858:18)
    ...

=== ERROR REPRODUCED ===
```

### Manual Reproduction

```bash
# 1. Build
pnpm build

# 2. Copy only dist/ to a clean directory (simulates Docker deployment)
rm -rf /tmp/astro-deploy
mkdir -p /tmp/astro-deploy
cp -r dist /tmp/astro-deploy/dist
cp -r public /tmp/astro-deploy/public

# 3. Start the server
cd /tmp/astro-deploy
HOST=0.0.0.0 PORT=4321 node ./dist/server/entry.mjs

# 4. In another terminal, make a request to trigger the error
curl http://localhost:4321/
```

### Using Docker

```bash
pnpm build
docker build -t kameleoon-repro .
docker run -p 4321:4321 kameleoon-repro
# Then visit http://localhost:4321 or curl it
```

## Repository Structure

This is a **pnpm workspace** that mimics a real-world monorepo where the Kameleoon dependencies are **transitive** (not direct dependencies of the Astro app):

```
├── package.json                    # Astro app — depends on @example/kameleoon (workspace package)
├── astro.config.mjs                # Minimal config, no workarounds applied
├── src/
│   └── pages/
│       └── index.astro             # SSR page that uses the Kameleoon SDK
├── packages/
│   └── kameleoon/
│       ├── package.json            # Declares @kameleoon/* as direct dependencies
│       └── src/
│           └── server.ts           # Initializes KameleoonClient with all required externals
├── scripts/
│   └── reproduce.sh                # One-command reproduction script
├── Dockerfile                      # Simulates production deployment (dist/ only)
├── pnpm-workspace.yaml             # Workspace config with vite 8.0.3 override
└── README.md
```

The key structural detail: the Astro app (`package.json` at root) depends on `@example/kameleoon` (workspace package in `packages/kameleoon/`), which **in turn** depends on all `@kameleoon/*` packages. This mirrors our production monorepo where a shared package wraps the Kameleoon SDK.

## Current Workaround

In our production monorepo, we work around this with a conditional `ssr.noExternal` in `astro.config.mjs`:

```js
const isDev = process.argv.includes('dev');

export default defineConfig({
  vite: {
    ssr: {
      // Kameleoon doesn't provide an ESM build for its satellite packages.
      // In dev mode, Vite shims CJS→ESM on the fly, but in production we
      // need noExternal so Vite bundles everything with CJS interop helpers.
      noExternal: isDev ? [] : ['@kameleoon/*'],
    },
  },
});
```

This forces Vite to bundle **all** `@kameleoon/*` packages (including the SDK itself) into the output with CJS interop helpers, making the build self-contained.

**Downsides of this workaround:**
- Increases bundle size by inlining the entire SDK
- Requires environment-aware configuration (`isDev` check)
- Using `noExternal` in dev mode causes other Vite errors, so it must be toggled off for development

## Suggested Fix

The satellite packages should ship dual CJS/ESM builds and include a proper `exports` map in their `package.json`, consistent with the main SDK:

```json
{
  "main": "dist/index.cjs.js",
  "module": "dist/index.es.js",
  "exports": {
    ".": {
      "types": "./dist/index.d.ts",
      "require": "./dist/index.cjs.js",
      "import": "./dist/index.es.js"
    }
  }
}
```

This would make Vite handle all Kameleoon packages uniformly — either all bundled or all external — eliminating the asymmetry that causes the runtime error.

Alternatively, if the satellite packages remain CJS-only, the main `@kameleoon/nodejs-sdk` should also be CJS-only (remove the `"import"` condition from its `exports` map) so that Vite treats all packages the same way and bundles them all together.
