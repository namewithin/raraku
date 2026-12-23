"""One place for the category names, labels, session-list names, hints and colours the checks expect.
They mirror the table in Sources/RarakuCore/Category.swift; `python3 checks/spec.py` fails if they drift."""
import os, re, sys

KEYS = ['input_total', 'expired', 'invalidated', 'compaction', 'model_switch', 'unread_tail_write', 'compact_loop', 'cold_start']
WASTE = ['expired', 'invalidated', 'model_switch', 'unread_tail_write', 'compact_loop']
INFO = ['compaction', 'cold_start']
USD = ['usd_total', 'usd_waste', 'usd_compaction'] + ['usd_' + k for k in WASTE]
WINS = ('today', '7d', '30d', 'all')
PRICE_NOTE = 'API list prices, not your subscription bill'

LABEL = {'expired': 'Expired', 'invalidated': 'Invalidated', 'model_switch': 'Model switch',
         'unread_tail_write': 'Unread tail', 'compact_loop': 'Compact loop'}
CAUSE = {'expired': 'Cache expired', 'invalidated': 'Prefix changed', 'model_switch': 'Model switch',
         'unread_tail_write': 'Unread tail', 'compact_loop': 'Compact loop'}
HINT = {
    'expired': 'Came back after the cache expired. Finish or compact before a long break; start a new session instead of resuming an old one.',
    'invalidated': 'Prompt prefix changed mid-session. Avoid editing CLAUDE.md, tools, MCP servers or settings during a session.',
    'model_switch': 'Model changed mid-session, so the new model started with an empty cache. Pick the model at the start.',
    'unread_tail_write': 'Cache written at the end and never read. Normal for a last turn; many short sessions add up.',
    'compact_loop': 'Auto-compact left the prompt near the limit, so it was written to cache again and compacts again soon. Start a fresh session; trim MCP servers, tools and CLAUDE.md.',
}
COLOR = {'expired': (0xE4, 0x57, 0x2E), 'invalidated': (0x4C, 0x78, 0xA8), 'model_switch': (0xF2, 0xB7, 0x01),
         'unread_tail_write': (0x8E, 0x6C, 0x8A), 'compact_loop': (0x54, 0xA2, 0x4B)}

def last_30_days():
    import datetime as dt  # whole calendar days, so a DST change neither repeats nor drops a date
    return [(dt.date.today() - dt.timedelta(days=i)).isoformat() for i in range(29, -1, -1)]

if __name__ == '__main__':
    src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'Sources/RarakuCore/Category.swift')).read()
    bad = 0
    for k in WASTE:
        for what, text in (('label', LABEL[k]), ('causeLabel', CAUSE[k]), ('hint', HINT[k]),
                           ('colorHex', '0x%02X%02X%02X' % COLOR[k])):
            if f'{what}: "{text}"' not in src and f'{what}: {text}' not in src:
                bad += 1; print(f'BAD {k}.{what} differs from Category.swift: {text!r}')
    for k in WASTE + INFO:
        if f'"{k}"' not in src and k.replace('_', '') not in src.lower().replace('_', ''):
            bad += 1; print('BAD key not in Category.swift', k)
    print('spec', 'FAIL' if bad else 'OK', bad); sys.exit(1 if bad else 0)
