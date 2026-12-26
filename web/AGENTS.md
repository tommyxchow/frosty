# frostyapp.io

The landing page and privacy policy: Next.js App Router on Cloudflare Workers, through OpenNext. Each push to `main` publishes it, and no CI checks it first, so the checks below are the only ones.

## Commands

```bash
bun install
bun run dev
bunx --no-install next typegen       # once in a fresh checkout, or the next two fail
bun run typecheck && bun run lint
bun run format:check
bun run build
bun run preview                      # the real Workers build, on this machine
```

Run typecheck, lint, the format check, and the build before a pull request. Never run `bun run deploy` or `bun run upload`: they send the site to Cloudflare from your machine.

Bun installs packages and runs scripts, and Next.js itself runs on Node. Write `bun run <script>` in full, since `bun build` is Bun's own bundler. For an installed tool, write `bunx --no-install <tool>`: plain `bunx` downloads whatever has that name on npm when it isn't installed, and `opennextjs-cloudflare` there is a stranger's package.

## Gotchas

- Next.js here may be newer than what you know. Its docs for the installed version are in `node_modules/next/dist/docs/`, and `llms.txt` there is the index.
- The shadcn components are built on `@base-ui/react`, not Radix, so there's no `asChild`. Look in `src/components/ui/` before making your own, and add one with `bunx --no-install shadcn add <component>`.
- React Compiler is on, so don't add `useMemo` or `useCallback` by hand.
- Don't remove `tw-animate-css`. The shadcn components use it.
- Nothing resizes images (`images.unoptimized`). Save a new one in `src/assets/` as WebP, 828px wide.
- TypeScript stays on 6.0, since `typescript-eslint` and `eslint-config-next` need it below 6.1. Move to 7 once both take it, and drop the `typescript` ignore in `.github/dependabot.yml`. The `typecheck` script is `bun check`, Bun's own copy of TypeScript 7.1, while `next build` still checks with 6.0.
- Every page is static. Caching anything between requests needs the R2 setup that's commented out in `open-next.config.ts` and `wrangler.jsonc`.
- Cloudflare builds this folder with commands saved in its dashboard, not here. It picks Bun because `bun.lock` is here, and the version from `packageManager` in `package.json`, the only place that's pinned. A dashboard command that starts with `pnpm` fails.
- `bun fmt` formats with the options in `.prettierrc.json`. The two plugins named there are built into Bun and not installed, so an editor that runs Prettier itself can't load them.
- Lint stays on ESLint. `bun lint` 1.5.0 can't run two of our `@eslint-react` rules and misses type-only imports that ESLint reports.
- `bunfig.toml` makes a new release wait three days before it can be installed. `trustedDependencies` in `package.json` is the full list of packages that may run install scripts.
- The `overrides` entry in `package.json` is there because `next-devtools-mcp` pins an old MCP SDK with open high alerts. Remove it once a newer `next-devtools-mcp` asks for 1.32.0 or later itself.
- Dependabot doesn't open security fixes for Bun projects. Its weekly PR covers only the packages in `package.json`, so run `bun audit` for the ones they pull in. A green check on that PR says nothing about the site, since CI doesn't look at `web/`: run the checks above before merging it.
