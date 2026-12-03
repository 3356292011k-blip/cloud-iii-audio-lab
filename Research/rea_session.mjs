// Project-local REA stdio client. Does not register or change any MCP settings.
import { Client } from "./Tools/rea/node_modules/@modelcontextprotocol/client/dist/index.mjs";
import { StdioClientTransport } from "./Tools/rea/node_modules/@modelcontextprotocol/client/dist/stdio.mjs";
import { writeFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { createInterface } from "node:readline";

const root = fileURLToPath(new URL("../", import.meta.url));
const client = new Client({name: "cloud-iii-research", version: "1.0.0"});
const transport = new StdioClientTransport({
  command: process.execPath,
  args: [root + "Research/Tools/rea/node_modules/rea-agents/scripts/rea.mjs", "--mcp"],
  env: {
    ...process.env,
    GHIDRA_INSTALL_DIR: root + "Research/Tools/ghidra/ghidra_12.1.4_PUBLIC",
  },
  stderr: "inherit",
});
try {
  await client.connect(transport);
  const inventory = await client.listTools();
  await writeFile(root + "Research/Evidence/rea-tool-schemas.json", JSON.stringify(inventory, null, 2));
  if (process.argv[2] !== "session") {
    console.log(JSON.stringify(inventory.tools.filter(t => /pseudo|procedures|bytes|data_type|open_binary/.test(t.name)), null, 2));
  } else {
    console.log("REA local session ready. One JSON tool request per line; exit closes it.");
    const lines = createInterface({input: process.stdin});
    const allowed = new Set(["open_binary", "close_binary", "procedure_pseudo_code", "read_bytes", "list_procedures", "search_procedures", "inspect_native_data_type", "inspect_address_context"]);
    for await (const line of lines) {
      if (line.trim() === "exit") break;
      if (!line.trim()) continue;
      try {
        const request = JSON.parse(line);
        if (!allowed.has(request.name) || !/^[a-zA-Z0-9_-]+$/.test(request.label)) throw new Error("Invalid research request");
        const result = await client.callTool({name: request.name, arguments: request.arguments ?? {}}, {timeout: 360000});
        const path = root + "Research/Evidence/" + request.label + ".json";
        await writeFile(path, JSON.stringify(result, null, 2));
        console.log(JSON.stringify({saved: path, isError: result.isError ?? false, result: result.structuredContent ?? result.content}).slice(0, 10000));
      } catch (error) {
        console.log(JSON.stringify({error: String(error)}));
      }
    }
  }
} finally {
  await client.close();
}
