import type { NextConfig } from 'next'

if (process.env.NODE_ENV === 'development') {
  void import('@opennextjs/cloudflare').then(
    ({ initOpenNextCloudflareForDev }) => initOpenNextCloudflareForDev(),
  )
}

const nextConfig: NextConfig = {
  // TODO: re-enable image optimization once free transformation quota resets
  images: {
    unoptimized: true,
  },
  typedRoutes: true,
  // AGENTS.md is written by hand; both default to `next dev` adding blocks to it
  agentRules: false,
  experimental: {
    agentUpgrade: false,
  },
  reactCompiler: true,
  logging: {
    fetches: {
      fullUrl: true,
    },
  },
}

export default nextConfig
