import json
import pathlib
import sys


def send(value):
    print(json.dumps(value), flush=True)


for line in sys.stdin:
    message = json.loads(line)
    method, params, ident = message.get('method'), message.get('params', {}), message.get('id')
    if method == 'initialize':
        send({'id': ident, 'result': {}})
    elif method == 'account/read':
        send({'id': ident, 'result': {'account': {'type': 'chatgpt'}}})
    elif method == 'config/read':
        send({'id': ident, 'result': {'config': {'features': {'apps': False, 'hooks': False, 'plugins': False, 'enable_mcp_apps': False}}}})
    elif method == 'mcpServerStatus/list':
        send({'id': ident, 'result': {'data': []}})
    elif method == 'thread/start':
        readonly = params['sandbox'] == 'read-only'
        assert params['approvalPolicy'] == ('never' if readonly else 'on-request')
        send({'id': ident, 'result': {'thread': {'id': 'synthetic-e2e', 'turns': []},
              'sandbox': {'type': 'readOnly' if readonly else 'workspaceWrite'}, 'approvalPolicy': params['approvalPolicy']}})
    elif method == 'turn/start':
        packet = json.loads(params['input'][0]['text'])
        role = packet['manifest']['role']
        inputs = {item['id']: item['text'] for item in packet['inputs']}
        send({'method': 'turn/started', 'params': {'threadId': 'synthetic-e2e', 'turn': {'id': 'turn-1'}}})
        send({'id': ident, 'result': {'turn': {'id': 'turn-1'}}})
        if role == 'planning':
            assert readonly
            try:
                pathlib.Path('forbidden').write_text('forbidden')
            except PermissionError:
                pass
            else:
                raise AssertionError('document write allowed')
            document = {'schemaVersion': 1, 'role': role, 'title': '합성 계획', 'sections': [
                {'id': 'approach', 'text': '합성 계획의 원문: 두 독립 분기를 구현한 뒤 합류한다.'},
                {'id': 'checks', 'text': '각 분기 검증과 후보 검토, 별도 E2E를 확인한다.'}]}
            response = json.dumps(document)
        else:
            assert role == 'implementation' and not readonly
            target = inputs['manual-prompt']
            assert target in ['src/left.txt', 'src/right.txt', 'src/join.txt']
            if target.endswith('left.txt'):
                send({'id': 77, 'method': 'item/tool/requestUserInput', 'params': {'threadId': 'synthetic-e2e', 'turnId': 'turn-1',
                      'questions': [{'id': 'q', 'question': '합성 분기의 명시 선택', 'isSecret': True}]}})
                answer = json.loads(sys.stdin.readline())
                assert answer['id'] == 77 and answer['result']['answers']['q']['answers'] == ['fixture-answer']
                send({'id': 78, 'method': 'item/commandExecution/requestApproval', 'params': {'threadId': 'synthetic-e2e',
                      'turnId': 'turn-1', 'itemId': 'tool', 'command': 'printf SYNTHETIC'}})
                approval = json.loads(sys.stdin.readline())
                assert approval['id'] == 78 and approval['result']['decision'] == 'accept'
                send({'method': 'item/started', 'params': {'threadId': 'synthetic-e2e', 'turnId': 'turn-1',
                      'item': {'id': 'tool', 'type': 'commandExecution'}}})
            if target.endswith('join.txt'):
                assert all(pathlib.Path('src', name + '.txt').read_text() == packet['manifest']['projectID'] for name in ['left', 'right'])
            pathlib.Path('src').mkdir(exist_ok=True)
            pathlib.Path(target).write_text(packet['manifest']['projectID'])
            response = '합성 산출물 작성'
        send({'method': 'item/agentMessage/delta', 'params': {'threadId': 'synthetic-e2e', 'turnId': 'turn-1', 'delta': response}})
        counts = {'inputTokens': 100, 'cachedInputTokens': 10, 'outputTokens': 20, 'reasoningOutputTokens': 0, 'totalTokens': 120}
        send({'method': 'thread/tokenUsage/updated', 'params': {'threadId': 'synthetic-e2e', 'turnId': 'turn-1', 'tokenUsage': {'total': counts, 'last': counts}}})
        send({'method': 'turn/completed', 'params': {'threadId': 'synthetic-e2e', 'turn': {'id': 'turn-1', 'status': 'completed'}}})
