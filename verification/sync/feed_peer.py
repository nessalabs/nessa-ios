"""Scripted, loopback-only peer for native follow lifecycle experiments."""
import asyncio
import json
import sys
import time
import uuid
from pathlib import Path
import websockets

A = "00000000-0000-4000-8000-000000000001"
B = "00000000-0000-4000-8000-000000000002"
C = "00000000-0000-4000-8000-000000000003"
commands = {}
creation_counts = {}
refused_once = set()

def frozen(params, operation):
    fields = ["sessionId", "requestId", "agent", "model"] if operation == "create" else [
        "sessionId", "requestId", "turnId", "text", "attachments", "files"]
    return {"operation": operation, **{field: params.get(field) for field in fields}}

async def peer(socket):
    mode = ""
    live = {}
    jobs = set()
    nonce = "fixture-" + uuid.uuid4().hex
    await socket.send(json.dumps({"type": "event", "event": "connection.challenged", "payload": {
        "minVersion": 1, "maxVersion": 1, "nonce": nonce, "expiresAtSeconds": time.time() + 60}}))
    async def reply(request, payload=None, code=None):
        frame = {"type": "res", "id": request["id"], "ok": code is None}
        if code: frame["error"] = {"code": code, "message": code, "applied": "no"}
        else: frame["payload"] = payload or {}
        await socket.send(json.dumps(frame))
    async def event(name, payload):
        await socket.send(json.dumps({"type": "event", "event": name, "payload": payload}))
    async def followed(request, conversation):
        name = request["params"]["followId"]
        live[name] = conversation
        if conversation == A:
            if mode == "lost": return
            await asyncio.sleep(0.5)
        await reply(request)
        if mode == "missing" or name not in live: return
        target = B if mode == "foreign" else conversation
        await event("follows.changed", {"followId": name, "whole": True, "change": {
            "cursor": {"incarnation": "fixture", "position": "1"},
            "view": {"sessionId": target, "messages": [], "permissions": [], "truncated": False}}})
    async def stopped(request):
        live.pop(request["params"]["followId"], None)
        if mode == "active": await asyncio.sleep(0.2)
        await reply(request)
    try:
        async for raw in socket:
            request = json.loads(raw)
            method, params = request["method"], request["params"]
            if method == "connection.authenticate":
                if params["nonce"] != nonce:
                    Path(sys.argv[1]).parent.joinpath("foreign-challenge").touch()
                    await reply(request, code="not_signed_in")
                    return
                if params["credential"] != "fixture-only":
                    await reply(request, code="not_signed_in")
                    return
                mode = params["surface"]["instance"]
                ready = {"version": 1, "gatewayId": "fixture-gateway", "principalId": "owner-" + mode,
                    "organizationId": "fixture-org", "membershipId": "fixture-membership",
                    "credentialId": "fixture-credential", "audienceId": "fixture-audience",
                    "expiresAtSeconds": None, "grants": [], "methods": [], "buildVersion": "fixture", "complete": True}
                if mode.startswith("auth-delay-"):
                    Path(sys.argv[1]).parent.joinpath(mode).touch()
                    await asyncio.sleep(0.3)
                    if "refusal" in mode:
                        await reply(request, code="not_signed_in")
                        continue
                if mode == "identity-incomplete": ready.pop("principalId")
                await reply(request, ready)
                if mode == "identity-drop":
                    await asyncio.sleep(0.05)
                    await socket.close()
                    return
            elif mode.startswith("journal") and method in ("sessions.create", "sessions.send"):
                operation = "create" if method == "sessions.create" else "submit"
                value = frozen(params, operation)
                key = (mode, params["requestId"])
                existing = commands.get(key)
                if mode == "journal-product-refusal-" + operation and mode not in refused_once:
                    refused_once.add(mode)
                    await reply(request, code="model_unavailable" if operation == "create" else "image_input_unsupported")
                    continue
                if mode.endswith("-later-refusal") and existing is not None:
                    await reply(request, code="model_unavailable")
                    continue
                if existing is not None and existing != value:
                    await reply(request, code="request_reused")
                    continue
                if existing is None:
                    commands[key] = value
                    if operation == "create":
                        count_key = (mode, params["sessionId"])
                        creation_counts[count_key] = creation_counts.get(count_key, 0) + 1
                    if mode == "journal-lost-" + operation or mode.startswith("journal-product-lost-" + operation):
                        await socket.close()
                        return
                if operation == "create":
                    target = B if mode == "journal-wrong" else params["sessionId"]
                    await reply(request, {"sessionId": target})
                else:
                    await reply(request, {"turnId": params["turnId"], "disposition": "queued"})
            elif mode.startswith("journal") and method == "sessions.getReceipt":
                params["requestId"] = params.pop("ofRequestId")
                value = frozen(params, params["operation"])
                existing = commands.get((mode, params["requestId"]))
                if existing is not None and existing != value:
                    await reply(request, code="request_reused")
                    continue
                found = existing is not None and not mode.endswith(("-unknown", "-later-refusal"))
                result = {"found": found, "ofRequestId": B if mode == "journal-wrong" else params["requestId"]}
                if found:
                    result["stage"] = "ready" if params["operation"] == "create" else "settled"
                    if params["operation"] == "submit": result["outcome"] = "dispatched"
                await reply(request, result)
            elif mode.startswith("journal") and method == "sessions.get":
                target = params["sessionId"]
                messages = [{"turnId": value["turnId"], "userText": value["text"], "parts": [], "status": "completed"}
                    for (instance, _), value in commands.items()
                    if instance == mode and value["operation"] == "submit" and value["sessionId"] == target]
                await reply(request, {"sessionId": target, "messages": messages, "permissions": [], "truncated": False,
                    "runtime": {"agent": "creates-" + str(creation_counts.get((mode, target), 0))}})
            elif mode.startswith("journal") and method == "sessions.list":
                await reply(request, {"items": [], "complete": True})
            elif mode.startswith("journal") and method == "agents.list":
                await reply(request, {"items": [{"agent": "fixture", "defaultModel": "text", "models": [
                    {"modelId": "text", "displayName": "Text", "imageInput": False}]}]})
            elif mode.startswith("journal") and method == "attachments.beginUpload":
                # Simulate an already-stored, content-addressed image without an HTTP upload.
                await reply(request, {"state": "stored", "digest": params["digest"],
                    "mediaType": params["mediaType"], "size": params["size"]})
            elif method == "sessions.followList":
                live[params["followId"]] = None
                await reply(request)
                await event("follows.changed", {"followId": params["followId"], "whole": True})
            elif method == "sessions.followView":
                job = asyncio.create_task(followed(request, params["sessionId"]))
                jobs.add(job)
                job.add_done_callback(jobs.discard)
            elif method == "follows.stop":
                job = asyncio.create_task(stopped(request))
                jobs.add(job)
                job.add_done_callback(jobs.discard)
            else: await reply(request, code="invalid_request")
    finally:
        chats = [chat for chat in live.values() if chat is not None]
        if len(chats) > 1:
            Path(sys.argv[1]).parent.joinpath("left-" + mode).write_text(" ".join(chats))
        for job in jobs: job.cancel()
        await asyncio.gather(*jobs, return_exceptions=True)

async def main():
    async with websockets.serve(peer, "127.0.0.1", 0) as server:
        port = server.sockets[0].getsockname()[1]
        Path(sys.argv[1]).write_text(str(port))
        print(json.dumps({"ready": port}), flush=True)
        await asyncio.Future()

asyncio.run(main())
