import { createNarrasonRuntime, createNarrasonServer } from "./http.js";

function readArgument(name: string): string | undefined {
  const index = process.argv.indexOf(name);
  return index >= 0 ? process.argv[index + 1] : undefined;
}

const { runtime } = await createNarrasonRuntime(process.cwd(), process.env.NARRASON_HOME);
const config = runtime.store.config;
const host = readArgument("--host") ?? process.env.NARRASON_HOST ?? config.server.host;
const port = Number(readArgument("--port") ?? process.env.NARRASON_PORT ?? config.server.port);
const server = createNarrasonServer(runtime);

server.listen(port, host, () => {
  console.log(`Narrason is listening on http://${host}:${port}`);
});

for (const signal of ["SIGINT", "SIGTERM"] as const) {
  process.once(signal, () => server.close(() => process.exit(0)));
}
