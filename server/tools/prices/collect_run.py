"""Tell a MealPal server that a price run has finished, as Anthropic's webhook would.

    MEALPAL_PRICES_WEBHOOK_KEY=whsec_... python3 -I collect_run.py <run> [server url]

<run> is the session id of a price checker run, or the name of a report in the server's
MEALPAL_PRICES_REPORTS_DIR. The key must be the server's own. Use it on a local server, which
Anthropic cannot reach, or for a run whose event was lost; collecting a run twice does nothing."""
import base64, hashlib, hmac, json, os, sys, time, urllib.error, urllib.request, uuid


def signed(run, key):
    """The event and the headers Anthropic would send for it."""
    event_id = 'whe_' + uuid.uuid4().hex
    now = int(time.time())
    body = json.dumps({
        'type': 'event', 'id': event_id, 'created_at': time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime(now)),
        'data': {'type': 'session.status_idled', 'id': run, 'session_id': run,
                 'organization_id': 'local', 'workspace_id': 'local'}}).encode()
    secret = base64.b64decode(key.removeprefix('whsec_'))
    signature = hmac.new(secret, f'{event_id}.{now}.'.encode() + body, hashlib.sha256).digest()
    return body, {'Content-Type': 'application/json', 'webhook-id': event_id, 'webhook-timestamp': str(now),
                  'webhook-signature': 'v1,' + base64.b64encode(signature).decode()}


def main():
    key = os.environ.get('MEALPAL_PRICES_WEBHOOK_KEY')
    if len(sys.argv) not in (2, 3) or not key:
        sys.exit(__doc__)
    url = (sys.argv[2] if len(sys.argv) == 3 else 'http://127.0.0.1:8090').rstrip('/') + '/webhooks/anthropic'
    body, headers = signed(sys.argv[1], key)
    try:
        with urllib.request.urlopen(urllib.request.Request(url, body, headers), timeout=60) as answer:
            print(json.load(answer)['message'])
    except urllib.error.HTTPError as e:
        sys.exit(f'The server answered {e.code}: {e.read().decode()}')
    except urllib.error.URLError as e:
        sys.exit(f'Could not reach {url}: {e.reason}')


if __name__ == '__main__':
    main()
