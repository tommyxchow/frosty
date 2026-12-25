# frostyapp.io

The landing page and privacy policy: Next.js App Router on Cloudflare Workers, through OpenNext. Each push to `main` publishes it, and no CI checks it first, so the checks below are the only ones.

## Commands

```bash
pnpm install
pnpm dev
pnpm exec next typegen               # once in a fresh checkout, or the next two fail
pnpm typecheck && pnpm lint
pnpm exec prettier --check .
pnpm build
pnpm preview                         # the real Workers build, on this machine
```

Run typecheck, lint, Prettier, and the build before a pull request. Never run `pnpm deploy` or `pnpm upload`: they send the site to Cloudflare from your machine.

## Gotchas

- Next.js here may be newer than what you know. Its docs for the installed version are in `node_modules/next/dist/docs/`, and `llms.txt` there is the index.
- The shadcn components are built on `@base-ui/react`, not Radix, so there's no `asChild`. Look in `src/components/ui/` before making your own, and add one with `pnpm dlx shadcn@latest add <component>`.
- React Compiler is on, so don't add `useMemo` or `useCallback` by hand.
- Don't remove `tw-animate-css`. The shadcn components use it.
- Nothing resizes images (`images.unoptimized`). Save a new one in `src/assets/` as WebP, 828px wide.
- TypeScript stays on 6.0, since `typescript-eslint` and `eslint-config-next` need it below 6.1. Move to 7 once both take it.
- Every page is static. Caching anything between requests needs the R2 setup that's commented out in `open-next.config.ts` and `wrangler.jsonc`.
