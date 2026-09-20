#!/usr/bin/env python3
"""Exercise the bundled writer through its real local socket; synthetic data only."""
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time
import uuid

binary = Path(sys.argv[1] if len(sys.argv) > 1 else '/tmp/reading-build/Build/Products/Debug/LaterMac.app/Contents/MacOS/ReadingCollector')
root = Path(tempfile.mkdtemp(prefix='lr-smoke-', dir='/tmp'))
started = time.monotonic()
def launch():
    proc = subprocess.Popen([str(binary), '--root', str(root), '--demo'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    for _ in range(100):
        if proc.poll() is not None: raise RuntimeError('Collector exited')
        try:
            call('snapshot'); return proc
        except (FileNotFoundError, ConnectionRefusedError): time.sleep(.05)
    raise RuntimeError('Collector socket never became ready')
def call(command, **fields):
    req = dict(command=command, requestID=str(uuid.uuid4()), expectedAccountID='demo') | fields
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as conn:
        conn.settimeout(10); conn.connect(str(root/'library.sock'))
        conn.sendall(json.dumps(req).encode()+b'\n')
        chunks=b''
        while b'\n' not in chunks: chunks+=conn.recv(65536)
    return json.loads(chunks)
proc = launch()
try:
    assert (root/'library.sock').stat().st_mode & 0o777 == 0o600
    initial = call('snapshot'); assert len(initial['items'])==7
    texts=[item for item in initial['items'] if item.get('textBody') is not None]
    assert [item['textBody'] for item in texts]==['Buy batteries','Book haircut ✂️']
    text_request=str(uuid.uuid4())
    read_text=call('decide',requestID=text_request,url=texts[0]['url'],occurrenceID=texts[0]['occurrenceID'],state='read')
    assert [item['state'] for item in read_text['items'] if item.get('textBody') is not None]==['read','unread']
    assert call('decide',requestID=text_request,url=texts[0]['url'],occurrenceID=texts[0]['occurrenceID'],state='read')['eventID']==text_request
    # Text decisions survive the same writer crash/restart as links.
    proc.kill(); proc.wait(); proc=launch()
    recovered_text=call('snapshot')
    assert [item['state'] for item in recovered_text['items'] if item.get('textBody') is not None]==['read','unread']
    call('undo',eventID=text_request)
    assert all(item['state']=='unread' for item in call('snapshot')['items'] if item.get('textBody') is not None)
    item=initial['items'][0]
    denied=call('decide',expectedAccountID='different-account',url=item['url'],occurrenceID=item['occurrenceID'],state='read')
    assert denied.get('error') and denied['items'][0]['state']=='unread'
    category=str(uuid.uuid4())
    created=call('setCategory',categoryID=category,categoryName='Smoke reading')
    assert created['categories'][0]['id']==category
    assigned=call('assignCategory',url=item['url'],categoryID=category,assigned=True)
    assert assigned['assignments']==[dict(url=item['url'],categoryID=category)]
    content=call('content',url=item['url'])
    assert not content.get('content',{}).get('snapshot'), 'Viewing must not start a download'
    content=call('downloadContent',url=item['url'])
    for _ in range(40):
        if content.get('content',{}).get('snapshot'): break
        time.sleep(.1); content=call('content',url=item['url'])
    assert content['content']['snapshot']['body']
    ordinary=call('snapshot')
    assert 'content' not in ordinary and ordinary['items'][0]['state']=='unread'
    settings=dict(model='gpt-5.6-terra',budgetNanodollars=2_500_000_000,enabled=False)
    configured=call('summarySettings',expectedAccountID='different-account',summarySettings=settings)
    assert configured['summaryUsage']['settings']==settings and not configured.get('error')
    title='An owner-written title for this synthetic reading item'
    edited=call('editTitle',url=item['url'],text=title)
    assert edited['items'][0]['summaryTitle']==title and edited['items'][0]['state']=='unread'
    regenerated=call('regenerateTitle',url=item['url'])
    assert regenerated['items'][0]['summaryTitle']==title and regenerated['items'][0]['state']=='unread'
    request=str(uuid.uuid4())
    decision=call('decide',requestID=request,url=item['url'],occurrenceID=item['occurrenceID'],state='read')
    assert decision['items'][0]['state']=='read'
    replay=call('decide',requestID=request,url=item['url'],occurrenceID=item['occurrenceID'],state='read')
    assert replay['eventID']==decision['eventID']
    contender=subprocess.run([str(binary),'--root',str(root),'--demo'],capture_output=True,timeout=5)
    assert contender.returncode != 0, 'A second writer acquired the lock'
    # Kill only the fixture-owned process after commit, then replay the same request.
    proc.kill(); proc.wait(); proc=launch()
    recovered=call('decide',requestID=request,url=item['url'],occurrenceID=item['occurrenceID'],state='read')
    assert recovered['eventID']==decision['eventID'] and recovered['items'][0]['state']=='read'
    assert recovered['items'][0]['summaryTitle']==title and recovered['summaryUsage']['settings']==settings
    undo=call('undo',eventID=request); assert undo['items'][0]['state']=='unread'
    assert undo['assignments']==assigned['assignments']
    deleted=call('deleteCategory',categoryID=category)
    assert not deleted['categories'] and not deleted['assignments'] and len(deleted['items'])==7
    call('failure'); assert 'failed' in call('snapshot')['collectionStatus']
    assert len(call('snapshot')['items'])==7
    print(f'PASS collector socket permissions, account gate, single writer, replay, crash/restart, Undo, explicit downloads, categories, text actions, summary edits/regeneration/settings, failure preservation ({time.monotonic()-started:.2f}s)')
    print(f'Synthetic fixture store: {root}')
finally:
    proc.terminate(); proc.wait(timeout=5)
