"""Local protocol fixture, never a production gateway. Requires aiohttp."""
import asyncio, json, time, hashlib, uuid
from aiohttp import web

TICKETS = {}
STORED = {}

CONVERSATION = '00000000-0000-4000-8000-000000000001'
async def session(request):
    socket = web.WebSocketResponse()
    await socket.prepare(request)
    await socket.send_str(json.dumps({'type':'event','event':'connection.challenged','payload':{'minVersion':1,'maxVersion':1,'nonce':'test-nonce','expiresAtSeconds':time.time()+60},'seq':0,'stateVersion':0}))
    async for raw in socket:
        if raw.type != web.WSMsgType.TEXT: continue
        request=json.loads(raw.data)
        assert request['type']=='req'
        method, p = request['method'],request['params']
        result={}
        if method=='connection.authenticate':
            assert p['nonce']=='test-nonce' and p['credential']=='fixture'
            assert p['surface']['kind']=='panel' and p['minVersion']==p['maxVersion']==1
            result={'version':1, 'gatewayId':'fixture-gateway', 'principalId':'fixture-owner',
                'organizationId':'fixture-org', 'membershipId':'fixture-membership',
                'credentialId':'fixture-credential', 'audienceId':'fixture-audience',
                'expiresAtSeconds':None, 'grants':[], 'methods':[]}
        elif method=='agents.list':
            result={'items':[{'agent':a,'defaultModel':'test-model'} for a in ['nessa','codex','claude','opencode','research','planner','writer','reviewer','assistant']]}
        elif method=='sessions.list':
            result={'complete':True,'items':[{'sessionId':CONVERSATION,'title':'A little help with today','preview':'Let’s make room for what matters.','updatedAtMs':time.time()*1000,'running':False}]}
        elif method=='sessions.create':
            assert p['requestId']
            result={'sessionId':p['sessionId']}
        elif method=='sessions.get':
            result={'sessionId':p['sessionId'],'truncated':False,'messages':[{'turnId':'turn1','userText':'Can you help me plan my day?','status':'completed','parts':[{'offset':0,'kind':'text','text':'Hello ','messageId':'a'},{'offset':1,'kind':'text','text':'there','messageId':'a'},{'offset':2,'kind':'text','text':'Second reply','messageId':'b'}]}], 'permissions':[{'turnId':'turn1','permissionId':'permission1','title':'Read your calendar?','toolName':'calendar.read','argumentsJson':'{"date":"today"}','options':[{'id':'allow-once','label':'Allow once','effect':'allow'},{'id':'deny','label':'Don’t allow','effect':'deny'}]}]}
        elif method=='attachments.beginUpload':
            ticket = uuid.uuid4().hex
            TICKETS[ticket] = p
            result={'requestId':p['requestId'],'state':'upload_required','ticket':ticket,'expiresAtMs':time.time()*1000+60000,'digest':None,'mediaType':None,'size':None}
        elif method=='sessions.send':
            assert p['requestId'] and p['turnId'] and p['files']==[]
            if p['attachments']:
                assert p['text']=='' and len(p['attachments'])==1
                assert p['attachments'][0] == STORED[p['attachments'][0]['digest']]
            else: assert p['text']=='Hello Nessa'
        elif method=='reviews.answer':
            assert p['optionId']=='allow-once' and p['permissionId']=='permission1'
        else: raise AssertionError(method)
        await socket.send_str(json.dumps({'type':'res','id':request['id'],'ok':True,'payload':result}))
    return socket

async def upload(request):
    ticket = request.headers.get('x-nessa-upload-ticket')
    p = TICKETS.pop(ticket, None)
    assert p is not None
    assert not request.headers.get('Cookie') and not request.headers.get('Authorization')
    data = await request.read()
    assert len(data)==p['size'] and request.content_type==p['mediaType']
    assert 'sha256:'+hashlib.sha256(data).hexdigest()==p['digest']
    ref={k:p[k] for k in ['digest','mediaType','size']}
    STORED[p['digest']]=ref
    return web.json_response(ref)

app = web.Application(client_max_size=64*1024*1024)
app.router.add_get('/connection',session)
app.router.add_put('/attachments',upload)
web.run_app(app, host='127.0.0.1', port=18742, print=lambda line: print(line, flush=True))
