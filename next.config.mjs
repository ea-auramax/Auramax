/** @type {import('next').NextConfig} */
const nextConfig = {
  reactStrictMode: true,
  // Standalone output: produces a minimal .next/standalone bundle with only
  // the runtime dependencies required to serve the app, plus node_modules
  // pruned. This shrinks the Docker image from ~1GB to ~150-200MB.
  output: "standalone",
};

export default nextConfig;
