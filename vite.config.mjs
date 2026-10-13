import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

export default defineConfig({
  build: {
    outDir: "dist/client",
  },
  optimizeDeps: {
    include: ["react", "react-dom/client"],
  },
  server: {
    host: "127.0.0.1",
    allowedHosts: ["terminal.local"],
    warmup: {
      clientFiles: ["./src/main.tsx"],
    },
    proxy: {
      "/api": "http://127.0.0.1:17831",
      "/v1": "http://127.0.0.1:17831",
      "/health": "http://127.0.0.1:17831",
    },
  },
  plugins: [react()],
});
