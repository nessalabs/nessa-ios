/** The Swift phone sends files into a loaded chat on a real gateway, in the gateway's own evaluation world. */
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import {
  accessSync,
  constants,
  mkdirSync,
  readFileSync,
  writeFileSync,
} from "node:fs";
import { join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const [gatewayRoot = ".", evidenceRoot = "verification/phone-file-stress"] =
  process.argv.slice(2);
const engines = process.argv.slice(4);
if (engines.length === 0) engines.push("chromium", "webkit");
const evidence = resolve(evidenceRoot);
const verifier = process.env.NESSA_PHONE_FILES_VERIFIER;
assert.ok(
  verifier,
  "Set NESSA_PHONE_FILES_VERIFIER to the built PhoneSyncVerification",
);
accessSync(verifier, constants.X_OK);

const evaluation = (path) =>
  import(
    pathToFileURL(join(resolve(gatewayRoot), "verification/eval", path)).href
  );
const { gateway, mock, story, systemProcesses, waitFor } =
  await evaluation("src/index.ts");
const { newChat, sendText } = await evaluation("src/client-steps.ts");
const { lateCases, parseRunArgs, runChecks, summary, writeReceipts } =
  await evaluation("src/run.ts");
const { absences, systemCapabilityEnv } = await evaluation(
  "src/capabilities.ts",
);
const { lateStops } = await evaluation("src/story.ts");
const { realTimer } = await evaluation("src/time.ts");
const { startWorld, stopWorldsOnInterrupt, systemWorldDependencies } =
  await evaluation("src/world.ts");
const { chatRow } = await evaluation("desktop/pages/rows.ts");
const { settled } = await evaluation("desktop/conversations.ts");

const SEED = "1149";
const MINUTES = 8;
const BACKGROUND_CHATS = 2;
const BACKGROUND_TURNS = 3;
const FILES = [
  ["report.pdf", "application/pdf", "%PDF-1.7\n"],
  ["archive.zip", "application/zip", "PK\x03\x04"],
  ["notes.txt", "text/plain", "phone file sending\n"],
].map(([name, mediaType, header]) => {
  const bytes = Buffer.from(header + "0123456789abcdef".repeat(4500));
  const digest = `sha256:${createHash("sha256").update(bytes).digest("hex")}`;
  return { bytes, reference: { digest, mediaType, size: bytes.length, name } };
});
const WAYS = [
  ["journal", false],
  ["outbox", true],
];

/** Runs the phone's real sending code and returns what it says it sent. */
async function sendFromPhone(world, sessionId, abort) {
  const configuration = join(world.controlDir, "phone-files.json");
  writeFileSync(
    configuration,
    JSON.stringify({
      endpoint: `${world.gateway.url.replace(/^http/, "ws")}/connection`,
      credential: readFileSync(world.gateway.appTokenFile, "utf8").trim(),
      conversationID: sessionId,
      prefix: "Phone",
    }),
    { mode: 0o600 },
  );
  const { status, stdout, stderr } = await systemProcesses().runUntil(
    {
      command: verifier,
      args: ["--stress-files", configuration],
      env: process.env,
      tag: world.id,
    },
    abort,
  );
  assert.equal(status, 0, `The phone failed:\n${stdout}\n${stderr}`);
  const result = stdout
    .split("\n")
    .find((line) => line.startsWith("PHONE_FILES_RESULT:"));
  assert.ok(result, "The phone returned no sending evidence");
  return JSON.parse(result.slice("PHONE_FILES_RESULT:".length));
}

/** Sends turn after turn, at least the minimum, until the phone is done. */
async function keepBusy(client, sessionId, phoneIsDone, abort) {
  let turns = 0;
  while (turns < BACKGROUND_TURNS || !phoneIsDone()) {
    turns += 1;
    const text = `Background turn ${turns}`;
    await sendText(client, sessionId, text);
    assert.equal(await settled(client, sessionId, text, abort), "completed");
  }
  return turns;
}

/** Follows the chat on a connection of its own until every turn it must see has ended. */
async function followTurns(client, sessionId, wanted, signal) {
  for await (const { changes } of client.sessions.followView(sessionId, {
    signal,
  })) {
    const messages = changes.at(-1)?.view.messages ?? [];
    const ended = messages.filter(({ status }) => status === "completed");
    if (ended.length >= wanted) return ended.map(({ turnId }) => turnId);
  }
  throw new Error("The follower stopped before it saw every phone turn");
}

const phoneFiles = (engine) =>
  story(
    {
      rule: "PHONEFILES-001",
      scenario: `phone-files-in-a-loaded-chat-${engine}`,
      needs: ["world.local", "agent.mock", `world.window.${engine}`],
      world: { gateway: gateway.local(), agents: { codex: mock.codex() } },
    },
    async ({ world, people, abort }) => {
      const owner = await people.owner.app();
      const { sessionId } = await newChat(owner, { agent: "codex" });
      await sendText(owner, sessionId, "Opening turn");
      assert.equal(
        await settled(owner, sessionId, "Opening turn", abort),
        "completed",
      );
      const window = await people.owner.window(engine);
      await chatRow(window.page, sessionId).first().click({ timeout: 15_000 });

      const stopped = new AbortController();
      const signal = AbortSignal.any([abort, stopped.signal]);
      let phoneIsDone = false;
      const background = await Promise.all(
        Array.from({ length: BACKGROUND_CHATS }, () =>
          newChat(owner, { agent: "codex" }),
        ),
      );
      const follower = followTurns(
        await people.owner.connect({ app: true }),
        sessionId,
        1 + WAYS.length * FILES.length,
        signal,
      );
      let sent, followed, turns;
      try {
        [sent, followed, ...turns] = await Promise.all([
          sendFromPhone(world, sessionId, signal).finally(() => {
            phoneIsDone = true;
          }),
          follower,
          ...background.map((chat) =>
            keepBusy(owner, chat.sessionId, () => phoneIsDone, signal),
          ),
        ]);
      } finally {
        stopped.abort();
      }

      const view = await owner.sessions.get({ sessionId });
      assert.equal(sent.length, WAYS.length * FILES.length);
      assert.equal(
        view.messages.length,
        1 + sent.length,
        "one turn for each file, retries included",
      );
      for (const [way, usesOutbox] of WAYS) {
        for (const { bytes, reference } of FILES) {
          const what = `${reference.name} by the ${way}`;
          const file = sent.find(
            (each) =>
              each.name === reference.name && each.usesOutbox === usesOutbox,
          );
          assert.ok(file, `The phone did not send ${what}`);
          const stored = view.messages.filter(
            ({ turnId }) => turnId === file.executionID,
          );
          assert.equal(stored.length, 1, `one turn for ${what}`);
          assert.equal(stored[0].userText, file.text);
          assert.equal(stored[0].status, "completed");
          assert.deepEqual(stored[0].uploads, [reference]);
          assert.ok(
            followed.includes(file.executionID),
            `The follower saw ${what}`,
          );
          const placed = `nessa-${reference.digest.slice("sha256:".length)}-${reference.name}`;
          assert.deepEqual(
            readFileSync(join(view.runtime.workspace, placed)),
            bytes,
          );
        }
      }
      for (const { reference } of FILES)
        await waitFor(
          () =>
            window.page
              .locator(".workspace-transcript")
              .getByText(reference.name, { exact: true })
              .count(),
          (count) => count === WAYS.length,
          abort,
          `the window to show ${reference.name} once for each way of sending`,
        );
      assert.deepEqual(window.errors(), []);
      writeFileSync(
        join(evidence, `${engine}.json`),
        `${JSON.stringify({ sent, backgroundTurns: turns }, null, 2)}\n`,
      );
    },
  );

mkdirSync(evidence, { recursive: true });
const options = parseRunArgs(["--seed", SEED, "--out", evidence]);
const timer = realTimer();
const capabilities = systemCapabilityEnv();
const absence = absences(capabilities);
const late = lateStops();
const release = stopWorldsOnInterrupt();
let cases;
try {
  cases = await runChecks(
    engines.map((engine) => ({
      area: `phone-files-${engine}`,
      path: fileURLToPath(import.meta.url),
      check: phoneFiles(engine),
      profile: "quiet",
      budgetMinutes: MINUTES,
    })),
    options,
    {
      absence,
      start: (world) =>
        startWorld(world, { ...systemWorldDependencies(), capabilities }),
      late,
      seconds: () => timer.now() / 1000,
      sleep: timer.sleep,
    },
  );
  cases = [...cases, ...lateCases(await late.settle())];
} finally {
  release();
}
writeReceipts(evidence, options.seed, cases);
for (const { title, result } of cases) {
  const why =
    result.status === "notReached"
      ? result.missing.map((need) => `${need}: ${absence(need)}`)
      : [result.message, result.detail];
  console.log(
    [`${result.status} ${title}`, ...why.filter(Boolean)].join("\n"),
  );
}
console.log(summary(cases));
process.exit(cases.every(({ result }) => result.status === "passed") ? 0 : 1);
