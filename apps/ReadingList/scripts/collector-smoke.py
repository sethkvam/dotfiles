#!/usr/bin/env python3
"""Exercise the bundled writer through its real local socket; synthetic data only."""
import json
import os
from pathlib import Path
import socket
import subprocess
import tempfile
import time
import uuid

binary = Path('/tmp/reading-build/Build/Products/Debug/LaterMac.app/Contents/MacOS/ReadingCollector')
root = Path(tempfile.mkdtemp(prefix='later-smoke-'))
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
    initial = call('snapshot'); assert len(initial['items'])==5
    item=initial['items'][0]
    denied=call('decide',expectedAccountID='different-account',url=item['url'],occurrenceID=item['occurrenceID'],state='read')
    assert denied.get('error') and denied['items'][0]['state']=='unread'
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
    undo=call('undo',eventID=request); assert undo['items'][0]['state']=='unread'
    call('failure'); assert 'failed' in call('snapshot')['collectionStatus']
    assert len(call('snapshot')['items'])==5
    print(f'PASS collector socket permissions, account gate, single writer, replay, crash/restart, Undo, failure preservation ({time.monotonic()-started:.2f}s)')
    print(f'Synthetic fixture store: {root}')
finally:
    proc.terminate(); proc.wait(timeout=5)
