#!/usr/bin/env node
// Exports canonical app metadata (Smart Clean screens + detected coding agents) from Swift sources into
// docs/app-metadata.json so the website can sync without reaching across repositories into Swift code.
// Usage:
//   node scripts/export-site-metadata.mjs          # write docs/app-metadata.json
//   node scripts/export-site-metadata.mjs --check  # exit non-zero if docs/app-metadata.json is out of date
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const CATALOG_SWIFT = fileURLToPath(new URL("../macos/Sources/Tiny/CleanCatalog.swift", import.meta.url));
const AGENTS_SWIFT = fileURLToPath(new URL("../macos/Sources/Tiny/AgentSessions.swift", import.meta.url));
const OUTPUT_PATH = fileURLToPath(new URL("../docs/app-metadata.json", import.meta.url));

/** Extract a call's argument list starting at openIndex ("("), skipping parentheses inside string literals. */
function extractCallArgs(source, openIndex) {
  let depth = 0;
  let inString = false;
  for (let index = openIndex; index < source.length; index += 1) {
    const char = source[index];
    if (inString) {
      if (char === "\\") index += 1;
      else if (char === '"') inString = false;
      continue;
    }
    if (char === '"') {
      inString = true;
    } else if (char === "(") {
      depth += 1;
    } else if (char === ")") {
      depth -= 1;
      if (depth === 0) return source.slice(openIndex + 1, index);
    }
  }
  throw new Error("CleanCatalog.swift: unterminated card(...) call");
}

function extractStringLiterals(text) {
  return [...text.matchAll(/"((?:[^"\\]|\\.)*)"/g)].map((match) => match[1]);
}

function parseCleanScreens(swiftSource) {
  const screenTitles = Object.fromEntries(
    [...swiftSource.matchAll(/case \.(\w+): "([^"]+)"/g)].map((match) => [match[1], match[2]]),
  );
  const tableStart = swiftSource.indexOf("static let releasedCards: [Screen: [Card]] = [");
  if (tableStart < 0) throw new Error("CleanCatalog.swift: cards table not found");
  const tableEnd = swiftSource.indexOf("\n    ]\n", tableStart);
  if (tableEnd < 0) throw new Error("CleanCatalog.swift: cards table closing bracket not found");

  const tableBody = swiftSource.slice(tableStart, tableEnd);
  const screenHeaders = [...tableBody.matchAll(/^\s{8}\.(\w+): \[/gm)];
  if (screenHeaders.length === 0) throw new Error("CleanCatalog.swift: no screens found in cards table");

  return screenHeaders.map((header, index) => {
    const nextStart = index + 1 < screenHeaders.length ? screenHeaders[index + 1].index : tableBody.length;
    const screenBody = tableBody.slice(header.index, nextStart);
    const categoryIds = [];
    for (const callMatch of screenBody.matchAll(/\bcard\(/g)) {
      const args = extractCallArgs(screenBody, callMatch.index + "card".length);
      // Group cards end with an explicit array of category IDs; single cards use their own ID.
      const idListMatch = args.match(/\[([^\]]*)\]\s*$/);
      categoryIds.push(...(idListMatch ? extractStringLiterals(idListMatch[1]) : [extractStringLiterals(args)[0]]));
    }
    const screenId = header[1];
    return { id: screenId, name: screenTitles[screenId] ?? screenId, ids: categoryIds };
  });
}

function parseDetectedAgents(swiftSource) {
  const tableStart = swiftSource.indexOf("static let names: [(tool: AgentTool, name: String, command: String)] = [");
  if (tableStart < 0) throw new Error("AgentSessions.swift: AgentTool.names table not found");
  const tableEnd = swiftSource.indexOf("\n    ]\n", tableStart);
  if (tableEnd < 0) throw new Error("AgentSessions.swift: AgentTool.names closing bracket not found");

  const tableBody = swiftSource.slice(tableStart, tableEnd);
  const agents = [...tableBody.matchAll(/\(\.(\w+),\s*"([^"]+)",\s*"([^"]+)"\)/g)].map((match) => ({
    id: match[1],
    name: match[2],
    command: match[3],
  }));
  if (agents.length === 0) throw new Error("AgentSessions.swift: no agents parsed from AgentTool.names");
  return agents;
}

function buildMetadata() {
  const cleanScreens = parseCleanScreens(readFileSync(CATALOG_SWIFT, "utf8"));
  const detectedAgents = parseDetectedAgents(readFileSync(AGENTS_SWIFT, "utf8"));
  return {
    schemaVersion: 1,
    cleanScreens,
    detectedAgents,
  };
}

const checkOnly = process.argv.includes("--check");
const unexpectedArgs = process.argv.slice(2).filter((arg) => arg !== "--check");
if (unexpectedArgs.length > 0) {
  console.error(`Usage: node scripts/export-site-metadata.mjs [--check]`);
  process.exit(2);
}

const serialized = `${JSON.stringify(buildMetadata(), null, 2)}\n`;

if (checkOnly) {
  if (!existsSync(OUTPUT_PATH) || readFileSync(OUTPUT_PATH, "utf8") !== serialized) {
    console.error("FAIL: docs/app-metadata.json is out of date; run: node scripts/export-site-metadata.mjs");
    process.exit(1);
  }
  console.log("PASS: docs/app-metadata.json matches CleanCatalog.swift and AgentSessions.swift");
  process.exit(0);
}

writeFileSync(OUTPUT_PATH, serialized);
const parsed = JSON.parse(serialized);
const totalPlaces = parsed.cleanScreens.reduce((sum, screen) => sum + screen.ids.length, 0);
console.log(
  `Wrote ${OUTPUT_PATH} (${totalPlaces} clean places across ${parsed.cleanScreens.length} screens, ${parsed.detectedAgents.length} agents)`,
);
