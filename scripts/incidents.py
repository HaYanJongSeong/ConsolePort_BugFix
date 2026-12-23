"""실행 중 로그와 마지막 저장본을 별도로 요약한다. Lua 파일은 실행하지 않는다."""
import argparse
import json
import re
from datetime import datetime
from pathlib import Path


def saved(text):
    records = []
    inside = False
    row = None
    for line in text.splitlines():
        line = line.strip()
        if not inside:
            inside = line == '["incidents"] = {'
        elif line.endswith('{'):
            row = {}
        elif line.startswith('}'):
            if row is None:
                break
            if 'msg' in row:
                records.append(row)
            row = None
        elif row is not None:
            match = re.fullmatch(r'\["(msg|kind|stack|count|first|last|session)"\]\s*=\s*(.*?),?', line)
            if match:
                key, value = match.groups()
                try:
                    row[key] = json.loads(value)
                except ValueError:
                    row[key] = value.strip('"')
    return records


def logs(path):
    groups = {}
    stack = None
    with path.open(errors='replace') as stream:
        for line in stream:
            if 'Lua Error: ' in line:
                msg = line.split('Lua Error: ', 1)[1].strip()[:640]
                stamp = line[:18]
                r = groups.setdefault(msg, dict(msg=msg, first=stamp, count=0, stack=[]))
                r['count'] += 1
                r['last'] = stamp
                stack = r['stack'] if not r['stack'] else None
            elif stack is not None and line.startswith('[') and len(stack)<20:
                stack.append(line.strip()[:300])
            else:
                stack = None
    return sorted(groups.values(), key=lambda r:r['count'], reverse=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--root', type=Path)
    parser.add_argument('--stack', action='store_true')
    args = parser.parse_args()
    root = args.root or (Path(__file__).resolve().parent / '../../../Games/World of Warcraft/_retail_').resolve()
    log = root/'Logs/General.log'
    sv = max(root.glob('WTF/Account/*/SavedVariables/ConsolePort_BugFix.lua'), key=lambda p:p.stat().st_mtime, default=None)
    for path in [log, sv]:
        if not path or not path.is_file():
            print('자료 없음')
            continue
        rows = logs(path) if path == log else saved(path.read_text(errors='replace'))
        if not args.stack:
            for row in rows:
                row.pop('stack',None)
        print(json.dumps(dict(source=path.name, modified=datetime.fromtimestamp(path.stat().st_mtime).isoformat(),
                              count=sum(row.get('count',0) for row in rows), rows=rows[:20]), ensure_ascii=False))
