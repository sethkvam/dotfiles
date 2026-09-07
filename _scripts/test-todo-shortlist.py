#!/usr/bin/env python3
"""Network-free tests for shortlist disclosure, progress, and failure boundaries."""
import contextlib
import copy
import datetime
import importlib.util
import io
import json
import os
from pathlib import Path
import stat
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'STOWED/agents/.local/share/imessage-todo'))
import shortlist as app


def issue(n, body=None):
    return {'number': n, 'title': 'PRIVATE TITLE', 'createdAt': f'2026-09-06T00:00:{n%60:02}Z',
            'body': body if body is not None else f'PRIVATE NOTE https://x.com/example/status/{1000+n}?private=SECRET'}


def fetch(url):
    return url, 'A dotfiles script automates a repeatable setup.'


def results(public, key='unused'):
    return [{'id': p['id'], 'recommend': True, 'topic': 'dotfiles',
             'reason': 'Automates dotfiles setup.', 'first_step': 'Try the script in a disposable folder.',
             'minutes': 60, 'evidence': 'dotfiles script'} for p in public]


class Response(io.BytesIO):
    status = 200


class ShortlistTests(unittest.TestCase):
    def test_local_collection_keys_by_uuid_and_excludes_private_fields(self):
        items = [{'id': '8f1d6e50-0b7b-4c4d-b7d2-0d6d7a2e9b10',
                  'title': 'PRIVATE TITLE', 'notes': 'PRIVATE NOTE', 'labels': ['secret'],
                  'workflow': 'inbox', 'state': 'active',
                  'urls': ['https://x.com/example/status/77']}]
        public, members, states = app.collect_local(items, {}, fetch, set())
        self.assertNotEqual(public[0]['id'], items[0]['id'])
        self.assertNotIn(items[0]['id'], json.dumps(app.make_request(public)))
        self.assertEqual(members[public[0]['id']], [items[0]['id']])
        self.assertEqual(states[items[0]['id']], 'ready for assessment')
        wire = json.dumps(app.make_request(public))
        self.assertNotIn('PRIVATE', wire)
        self.assertNotIn('secret', wire)

    def test_local_run_persists_uuid_receipt_and_skips_second_assessment(self):
        item = {'id': '8f1d6e50-0b7b-4c4d-b7d2-0d6d7a2e9b10', 'title': 'PRIVATE',
                'notes': 'PRIVATE NOTE', 'urls': ['https://x.com/example/status/77?private=SECRET'],
                'workflow': 'inbox', 'state': 'active', 'labels': []}
        with tempfile.TemporaryDirectory() as tmp:
            args = SimpleNamespace(command='assess', state_dir=Path(tmp), dry_run=False,
                                   reassess=[], local=True, inbox=None,
                                   translate_legacy=False, legacy_map=None)
            evaluator = mock.Mock(side_effect=lambda public, key: results(public))
            with mock.patch.object(app, 'read_local_items', return_value=[item]), contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(app.run(args, 'key', fetch=fetch, evaluator=evaluator), 0)
                self.assertEqual(app.run(args, 'key', fetch=fetch, evaluator=evaluator), 0)
            receipt_path = Path(tmp) / 'assessed-local.json'
            self.assertEqual(set(json.loads(receipt_path.read_text())), {item['id']})
            self.assertEqual(evaluator.call_count, 1)
            self.assertNotIn('SECRET', json.dumps(evaluator.call_args.args[0]))

    def test_local_receipts_and_legacy_translation_require_exact_external_url_mapping(self):
        items = [{'id': 'uuid-1', 'state': 'archived', 'external_url': 'https://github.com/sethkvam/todo/issues/3'}]
        with tempfile.TemporaryDirectory() as tmp:
            mapping = Path(tmp) / 'mapping.json'
            mapping.write_text(json.dumps({'3': items[0]['external_url']}))
            translated = app.translate_legacy_receipts({'3': '2026-09-06T00:00:00+00:00'}, mapping, items)
            self.assertEqual(translated, {'uuid-1': '2026-09-06T00:00:00+00:00'})
            mapping.write_text(json.dumps({'3': 'https://github.com/sethkvam/todo/issues/999'}))
            with self.assertRaises(app.Error):
                app.translate_legacy_receipts({'3': '2026-09-06T00:00:00+00:00'}, mapping, items)

    def test_local_translation_reads_all_states_and_locks_list_write(self):
        item = {'id': '8f1d6e50-0b7b-4c4d-b7d2-0d6d7a2e9b10', 'state': 'done',
                'external_url': 'https://github.com/sethkvam/todo/issues/3', 'title': 'closed'}
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / 'assessments.json').write_text(json.dumps({'3': '2026-09-06T00:00:00+00:00'}))
            mapping = root / 'mapping.json'
            mapping.write_text(json.dumps({'3': item['external_url']}))
            args = SimpleNamespace(command='list', state_dir=root, local=True, inbox=None,
                                   translate_legacy=True, legacy_map=mapping)
            lock = mock.MagicMock()
            lock.__enter__.return_value = None
            lock.__exit__.return_value = False
            with mock.patch.object(app, 'read_local_items', return_value=[item]) as read, \
                 mock.patch.object(app.ingest, 'advisory_lock', return_value=lock) as advisory, \
                 contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(app.run(args, '', evaluator=mock.Mock()), 0)
            read.assert_called_once_with(None, state='all')
            advisory.assert_called_once()
            self.assertEqual(json.loads((root / 'assessed-local.json').read_text()),
                             {item['id']: '2026-09-06T00:00:00+00:00'})

    def test_public_packet_excludes_private_issue_context_and_credentials(self):
        public, members, states = app.collect([issue(1)], {}, fetch, set())
        public[0]['private_note'] = 'PRIVATE EXTRA'
        request = app.make_request(public)
        wire = json.dumps(request)
        for secret in ('PRIVATE', 'SECRET', '?private', 'createdAt', 'source_hash', 'github.com'):
            self.assertNotIn(secret, wire)
        self.assertEqual(set(json.loads(request['input'])[0]), {'id', 'url', 'text'})
        self.assertEqual(request['tools'], [])
        self.assertEqual(request['tool_choice'], 'none')
        self.assertFalse(request['store'])
        self.assertNotIn('previous_response_id', request)
        self.assertEqual(members[public[0]['id']], [1])

    def test_next_batch_progress_reassessment_and_repeated_links(self):
        issues = [issue(n) for n in range(45, 0, -1)]
        public, members, _ = app.collect(issues, {}, fetch, set())
        self.assertEqual(len(public), 20)
        done = {str(n): '2026-09-06T00:00:00+00:00' for ns in members.values() for n in ns}
        second, members2, _ = app.collect(issues, done, fetch, set())
        self.assertEqual({n for ns in members2.values() for n in ns}, set(range(6,26)))
        again, refs, _ = app.collect(issues, done, fetch, {45})
        self.assertEqual(list(refs.values()), [[45]])
        both = [issue(1), issue(2, issue(1)['body'])]
        public, refs, _ = app.collect(both, {}, fetch, set())
        self.assertEqual(len(public), 1)
        self.assertEqual(list(refs.values()), [[1,2]])

    def test_unsupported_does_not_consume_batch_and_failure_attempts_are_bounded(self):
        issues = [issue(n, 'https://elsewhere.test/article') for n in range(60)] + [issue(99)]
        public, _, states = app.collect(issues, {}, fetch, set())
        self.assertEqual(len(public), 1)
        self.assertIn('no single supported', states[1])
        failure = mock.Mock(return_value=None)
        public, _, states = app.collect([issue(n) for n in range(60)], {}, failure, set())
        self.assertEqual(failure.call_count, 40)
        self.assertEqual(public, [])
        self.assertIn('outside this batch', states[59])

    def test_budget_rejects_oversized_packet_before_network(self):
        with self.assertRaisesRegex(app.Error, 'budget'):
            app.make_request([{'id':'a','url':'https://x.com/a/status/1','text':'x'*100000}])
        packet = app.make_request([{'id':str(i),'url':f'https://x.com/a/status/{i}',
                                    'text':'x'*2000} for i in range(20)])
        bound = (len(json.dumps(packet).encode())+4096)*app.INPUT_RATE+app.MAX_OUTPUT*app.OUTPUT_RATE
        self.assertLessEqual(bound, app.BUDGET)

    def test_invalid_results_and_unsupported_evidence_fail_closed(self):
        public, _, _ = app.collect([issue(1)], {}, fetch, set())
        row = results(public)[0]
        cases = [[], [row,row]]
        for key,value in [('id','unknown'), ('minutes',121), ('minutes',True),
                          ('topic','none'), ('evidence','invented quote'), ('first_step','')]:
            changed = dict(row);changed[key] = value;cases.append([changed])
        for rows in cases:
            with self.subTest(rows=rows), self.assertRaises(app.Error):
                app.validate_results({'items':rows}, public)
        evil = dict(row);evil['reason'] = '\x1b]52;c;SECRET\x07'
        valid = app.validate_results({'items':[evil]}, public)
        self.assertNotIn('\x1b', app.safe(valid[0]['reason']))

    def test_http_request_is_fixed_tool_free_and_not_retried(self):
        public, _, _ = app.collect([issue(1)], {}, fetch, set())
        response = {'status':'completed','output':[{'type':'message','content':[
            {'type':'output_text','text':json.dumps({'items':results(public)})}]}]}
        opener = mock.Mock()
        opener.open.return_value = Response(json.dumps(response).encode())
        self.assertEqual(len(app.assess(public,'secret-key',opener)),1)
        request = opener.open.call_args.args[0]
        self.assertEqual(request.full_url, app.API)
        self.assertEqual(json.loads(request.data)['tools'], [])
        self.assertEqual(request.get_header('Authorization'), 'Bearer secret-key')
        opener.open.side_effect = OSError('secret-key PRIVATE RESPONSE')
        with self.assertRaises(app.Error) as error:
            app.assess(public,'secret-key',opener)
        self.assertNotIn('secret-key', str(error.exception))
        self.assertEqual(opener.open.call_count,2)

    def test_refusal_incomplete_and_tool_calls_never_create_assessment(self):
        public, _, _ = app.collect([issue(1)], {}, fetch, set())
        for response in [
            {'status':'incomplete'},
            {'status':'completed','output':[{'type':'function_call','name':'shell'}]},
            {'status':'completed','output':[{'type':'message','content':[{'type':'refusal'}]}]},
        ]:
            opener = mock.Mock()
            opener.open.return_value = Response(json.dumps(response).encode())
            with self.assertRaises(app.Error): app.assess(public,'key',opener)

    def test_receipts_contain_only_ids_dates_and_dry_run_writes_nothing(self):
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp)/'state'
            args = SimpleNamespace(command='assess',state_dir=state,dry_run=True,reassess=[])
            evaluator = mock.Mock(side_effect=results)
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(app.run(args,'',lambda:[issue(1)],fetch,evaluator),0)
            self.assertFalse(state.exists())
            evaluator.assert_not_called()
            args.dry_run=False
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(app.run(args,'key',lambda:[issue(1)],fetch,evaluator),0)
            data=json.loads((state/'assessments.json').read_text())
            self.assertEqual(set(data),{'1'})
            datetime.datetime.fromisoformat(data['1'])
            self.assertEqual(stat.S_IMODE((state/'assessments.json').stat().st_mode),0o600)
            self.assertNotIn('PRIVATE',(state/'assessments.json').read_text())

    def test_missing_key_and_model_failure_preserve_receipts(self):
        with tempfile.TemporaryDirectory() as tmp:
            args=SimpleNamespace(command='assess',state_dir=Path(tmp),dry_run=False,reassess=[])
            with self.assertRaisesRegex(app.Error,'missing'):
                app.run(args,'',mock.Mock(side_effect=AssertionError))
            with contextlib.redirect_stdout(io.StringIO()),contextlib.redirect_stderr(io.StringIO()):
                rc=app.run(args,'key',lambda:[issue(1)],fetch,mock.Mock(side_effect=app.Error('failed')))
            self.assertEqual(rc,1)
            self.assertFalse((Path(tmp)/'assessments.json').exists())
            (Path(tmp)/'assessments.json').write_text('{bad')
            with self.assertRaises(app.Error): app.load_receipts(Path(tmp)/'assessments.json')

    def test_hidden_key_prompt_requires_terminal_and_never_exports_key(self):
        with mock.patch.object(sys, 'argv', ['todo-shortlist', 'assess', '--ask-key']), \
             mock.patch.object(sys.stdin, 'isatty', return_value=True), \
             mock.patch.object(app.getpass, 'getpass', return_value='prompt-secret'), \
             mock.patch.object(app, 'run', return_value=0) as run, \
             mock.patch.dict(os.environ, {}, clear=True):
            self.assertEqual(app.main(), 0)
            self.assertEqual(run.call_args.args[1], 'prompt-secret')
            self.assertNotIn('OPENAI_API_KEY', os.environ)
        with mock.patch.object(sys, 'argv', ['todo-shortlist', 'assess', '--ask-key']), \
             mock.patch.object(sys.stdin, 'isatty', return_value=False), \
             contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(app.main(), 1)

    def test_github_pagination_is_read_only_and_strips_model_key(self):
        pages=[]
        for index in range(2):
            pages.append({'data':{'repository':{'issues':{'nodes':[issue(index+1)],
                'pageInfo':{'hasNextPage': index==0, 'endCursor':'next' if index==0 else None}}}}})
        response=SimpleNamespace(returncode=0,stdout=json.dumps(pages))
        with mock.patch.dict(os.environ,{'OPENAI_API_KEY':'secret'}), mock.patch.object(
            app.subprocess,'run',return_value=response) as run:
            self.assertEqual(len(app.read_issues()),2)
        command=run.call_args.args[0]
        self.assertEqual(command[:5],['gh','api','graphql','--paginate','--slurp'])
        self.assertIn('states: OPEN',command[-1])
        self.assertNotIn('mutation',command[-1])
        self.assertNotIn('OPENAI_API_KEY',run.call_args.kwargs['env'])
        response.stdout=json.dumps(pages[:1])
        with mock.patch.object(app.subprocess,'run',return_value=response),self.assertRaises(app.Error):
            app.read_issues()


if __name__ == '__main__': unittest.main()
