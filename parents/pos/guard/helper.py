# 봉다방 안전 지킴이 도우미 v003 (2026-12-20: 아버지 휴대폰 연결(집 와이파이 안, 연결 번호 잠금), 말하기, 스스로 최신판 받기)
# 부모님 포스기(Termux) 안에서만 돌아가는 작은 프로그램.
#  1) 카메라(타포 C210) 영상을 go2rtc로 받아 포스기 화면(127.0.0.1)에만 보냄
#  2) 상하좌우 이동(ONVIF), 카메라 자동 찾기, 카메라 계정 저장(이 기기 안에만)
# 밖(같은 와이파이의 다른 기기, 인터넷)에서는 접속되지 않도록 127.0.0.1에만 엽니다.
import base64, datetime, hashlib, http.server, ipaddress, json, os, secrets, socket, socketserver
import subprocess, sys, threading, time, urllib.parse, urllib.request, re

VER = 'v003'
BASE = os.path.dirname(os.path.abspath(__file__))
CFG = os.path.join(BASE, 'cam.json')
YAML = os.path.join(BASE, 'go2rtc.yaml')
LOG = os.path.join(BASE, 'guard.log')
G2 = os.environ.get('G2BIN') or os.path.join(BASE, 'go2rtc')
HP = int(os.environ.get('HPORT', '1985'))   # 이 도우미
GP = int(os.environ.get('GPORT', '1984'))   # go2rtc 화면 연결
WP = int(os.environ.get('WPORT', '8555'))   # go2rtc 영상 통로
LP = int(os.environ.get('LPORT', '1986'))   # 집 와이파이 휴대폰용(연결 번호 필요)
LH = os.environ.get('LHOST', '0.0.0.0')     # 시험할 때는 127.0.0.1
ORIGINS = ('https://jo-family.github.io', 'http://127.0.0.1', 'http://localhost')

START = time.time()
lock = threading.Lock()
state = {'g2': None, 'ip': '', 'model': '', 'err': '', 'finding': False, 'camOk': False, 'last': 0}


def log(t):
    try:
        with open(LOG, 'a', encoding='utf-8') as f:
            f.write(time.strftime('%m-%d %H:%M:%S ') + t + '\n')
        if os.path.getsize(LOG) > 300000:
            os.replace(LOG, LOG + '.old')
    except Exception:
        pass


def load():
    try:
        with open(CFG, encoding='utf-8') as f:
            return json.load(f)
    except Exception:
        return {}


def save(c):
    tmp = CFG + '.tmp'
    with open(tmp, 'w', encoding='utf-8') as f:
        json.dump(c, f, ensure_ascii=False)
    try:
        os.chmod(tmp, 0o600)
    except Exception:
        pass
    os.replace(tmp, CFG)


# ---------- ONVIF ----------
def soap(ip, user, pw, body, path='/onvif/device_service', timeout=5):
    nonce = secrets.token_bytes(16)
    created = datetime.datetime.now(datetime.timezone.utc).strftime('%Y-%m-%dT%H:%M:%S.000Z')
    digest = base64.b64encode(hashlib.sha1(nonce + created.encode() + pw.encode()).digest()).decode()
    esc = lambda s: s.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;')
    env = ('<s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope"><s:Header>'
           '<Security s:mustUnderstand="1" xmlns="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-secext-1.0.xsd">'
           '<UsernameToken><Username>' + esc(user) + '</Username>'
           '<Password Type="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-username-token-profile-1.0#PasswordDigest">' + digest + '</Password>'
           '<Nonce EncodingType="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-soap-message-security-1.0#Base64Binary">' + base64.b64encode(nonce).decode() + '</Nonce>'
           '<Created xmlns="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd">' + created + '</Created>'
           '</UsernameToken></Security></s:Header><s:Body>' + body + '</s:Body></s:Envelope>')
    req = urllib.request.Request('http://%s:2020%s' % (ip, path), data=env.encode('utf-8'),
                                 headers={'Content-Type': 'application/soap+xml; charset=utf-8'})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, r.read().decode('utf-8', 'replace')
    except urllib.error.HTTPError as e:
        try:
            return e.code, e.read().decode('utf-8', 'replace')
        except Exception:
            return e.code, ''


def device_info(ip, user, pw):
    """계정이 맞으면 모델 이름, 틀리면 None, 카메라가 아니면 False"""
    try:
        st, txt = soap(ip, user, pw, '<GetDeviceInformation xmlns="http://www.onvif.org/ver10/device/wsdl"/>', timeout=4)
    except Exception:
        return False
    if st == 200 and 'GetDeviceInformationResponse' in txt:
        m = re.search(r'<[^>]*Model>([^<]*)<', txt)
        return (m.group(1) if m else 'camera') or 'camera'
    if 'NotAuthorized' in txt or 'Sender' in txt or st in (400, 401, 500):
        return None
    return False


def ptz(d, big):
    c = load()
    if not c.get('user') or not state['ip']:
        return {'ok': False, 'err': '카메라 계정이 없습니다'}
    st = 0.15 if big else 0.08
    xs = float(c.get('ptzX', -1)); ys = float(c.get('ptzY', 1))
    x = y = 0.0
    if d == 'l': x = -st * xs
    elif d == 'r': x = st * xs
    elif d == 'u': y = st * ys
    elif d == 'd': y = -st * ys
    else: return {'ok': False, 'err': '방향 없음'}
    body = ('<RelativeMove xmlns="http://www.onvif.org/ver20/ptz/wsdl"><ProfileToken>profile_1</ProfileToken>'
            '<Translation><PanTilt x="%.3f" y="%.3f" xmlns="http://www.onvif.org/ver10/schema"/></Translation></RelativeMove>' % (x, y))
    try:
        s, txt = soap(state['ip'], c['user'], c['pw'], body, path='/onvif/service')
        if s == 200:
            return {'ok': True}
        log('이동 실패 %s %s' % (s, txt[:120]))
        return {'ok': False, 'err': '카메라가 움직이지 않았어요'}
    except Exception as e:
        log('이동 오류 ' + str(e))
        return {'ok': False, 'err': '카메라가 응답하지 않아요'}


# ---------- 카메라 찾기 ----------
def port_open(ip, port, t=0.4):
    s = socket.socket(); s.settimeout(t)
    try:
        s.connect((ip, port)); return True
    except Exception:
        return False
    finally:
        s.close()


def my_ip():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(('10.255.255.255', 1)); return s.getsockname()[0]
    except Exception:
        return ''
    finally:
        s.close()


def find_camera(user, pw, hint=''):
    cands = []
    if hint: cands.append(hint)
    me = my_ip()
    if me:
        net = ipaddress.ip_network(me + '/24', strict=False)
        found = []
        def probe(h):
            if port_open(str(h), 2020) and port_open(str(h), 554):
                found.append(str(h))
        ths = []
        for h in net.hosts():
            if str(h) == me: continue
            t = threading.Thread(target=probe, args=(h,), daemon=True); t.start(); ths.append(t)
            if len(ths) >= 64:
                for x in ths: x.join()
                ths = []
        for x in ths: x.join()
        cands += [f for f in sorted(found, key=lambda a: int(a.split('.')[-1])) if f not in cands]
    wrong = False
    for ip in cands:
        r = device_info(ip, user, pw)
        if r:
            return ip, r, ''
        if r is None:
            wrong = True
    if wrong:
        return '', '', '카메라는 찾았지만 계정이 맞지 않아요'
    return '', '', '같은 와이파이에서 카메라를 못 찾았어요'


# ---------- go2rtc ----------
def q(s):
    return json.dumps(s, ensure_ascii=False)


def write_yaml(c, ip):
    u = urllib.parse.quote(c['user'], safe=''); p = urllib.parse.quote(c['pw'], safe='')
    y = ['api:', '  listen: "127.0.0.1:%d"' % GP, '  origin: "*"',
         'rtsp:', '  listen: ""',
         'webrtc:', '  listen: ":%d"' % WP,
         'log:', '  level: warn',
         'streams:',
         '  cam: ' + q('rtsp://%s:%s@%s:554/stream1' % (u, p, ip)),
         '  cam_sd: ' + q('rtsp://%s:%s@%s:554/stream2' % (u, p, ip))]
    if c.get('tpw'):
        y.append('  talk: ' + q('tapo://admin:%s@%s' % (urllib.parse.quote(c['tpw'], safe=''), ip)))
    with open(YAML, 'w', encoding='utf-8') as f:
        f.write('\n'.join(y) + '\n')
    try:
        os.chmod(YAML, 0o600)
    except Exception:
        pass


def stop_g2():
    p = state['g2']
    if p and p.poll() is None:
        try:
            p.terminate(); p.wait(5)
        except Exception:
            try: p.kill()
            except Exception: pass
    state['g2'] = None


def start_g2():
    stop_g2()
    if not os.path.exists(G2):
        state['err'] = '영상 프로그램(go2rtc)이 없어요'; return
    try:
        state['g2'] = subprocess.Popen([G2, '-config', YAML], cwd=BASE, stdout=subprocess.DEVNULL,
                                       stderr=open(os.path.join(BASE, 'go2rtc.log'), 'ab'))
        log('영상 프로그램 시작 ' + state['ip'])
    except Exception as e:
        state['err'] = '영상 프로그램을 못 켰어요'; log('go2rtc 시작 실패 ' + str(e))


def connect(force_find=False):
    with lock:
        c = load()
        if not c.get('user'):
            state['err'] = ''; stop_g2(); return
        ip = c.get('ip', '')
        ok = ip and port_open(ip, 554, 1.5) and port_open(ip, 2020, 1.5)
        if force_find or not ok:
            state['finding'] = True
            ip2, model, err = find_camera(c['user'], c['pw'], ip)
            state['finding'] = False
            if not ip2:
                state['err'] = err; state['camOk'] = False; log('카메라 찾기 실패: ' + err); return
            if ip2 != ip or model:
                c['ip'] = ip2; c['model'] = model or c.get('model', ''); save(c)
            ip = ip2
        state['ip'] = ip; state['model'] = c.get('model', ''); state['camOk'] = True; state['err'] = ''
        changed = True
        try:
            with open(YAML, encoding='utf-8') as f:
                changed = ('@' + ip + ':554/') not in f.read()
        except Exception:
            pass
        if changed or not state['g2'] or state['g2'].poll() is not None:
            write_yaml(c, ip); start_g2()


def fetch_page():
    # 화면 파일을 6시간마다 새로 받아 둠(최신 크롬에서 로컬 주소로 열 때 쓰는 예비 화면)
    try:
        with urllib.request.urlopen('https://jo-family.github.io/parents/pos/guard.html?t=%d' % time.time(), timeout=15) as r:
            b = r.read()
        if b'app-version' in b:
            with open(os.path.join(BASE, 'guard.html.tmp'), 'wb') as f:
                f.write(b)
            os.replace(os.path.join(BASE, 'guard.html.tmp'), os.path.join(BASE, 'guard.html'))
    except Exception as e:
        log('화면 받기 실패 ' + str(e)[:80])


def self_update():
    # 도우미 최신판을 받아 버전이 바뀌었으면 바꿔 끼우고 다시 켬
    try:
        with urllib.request.urlopen('https://jo-family.github.io/parents/pos/guard/helper.py?t=%d' % time.time(), timeout=20) as r:
            b = r.read()
        m = re.search(rb"^VER = '([^']+)'", b, re.M)
        if not m or m.group(1).decode() == VER:
            return
        compile(b, 'helper.py', 'exec')
        p = os.path.abspath(__file__)
        with open(p + '.new', 'wb') as f:
            f.write(b)
        os.replace(p + '.new', p)
        log('도우미 새 판 ' + m.group(1).decode() + ' 받음, 다시 켬')
        stop_g2()
        os.execv(sys.executable, [sys.executable, p])
    except Exception as e:
        log('도우미 업데이트 실패 ' + str(e)[:80])


def watcher():
    misses = 0; nextpage = 0
    while True:
        if time.time() > nextpage:
            fetch_page(); nextpage = time.time() + 6 * 3600
            if time.time() - START > 60:
                self_update()
        try:
            c = load()
            if c.get('user'):
                g2dead = not state['g2'] or state['g2'].poll() is not None
                camok = bool(state['ip']) and port_open(state['ip'], 554, 2)
                state['camOk'] = camok
                misses = 0 if camok else misses + 1
                if g2dead or misses >= 3:
                    connect(force_find=misses >= 3); misses = 0
        except Exception as e:
            log('지킴이 오류 ' + str(e))
        time.sleep(30)


# ---------- 화면과 대화 (127.0.0.1 전용) ----------
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def cors(self):
        o = self.headers.get('Origin', '')
        if o in ORIGINS or o.startswith('http://127.0.0.1:') or o.startswith('http://localhost:'):
            self.send_header('Access-Control-Allow-Origin', o)
            self.send_header('Vary', 'Origin')
        self.send_header('Access-Control-Allow-Private-Network', 'true')
        self.send_header('Access-Control-Allow-Headers', 'Content-Type')
        self.send_header('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')

    def ok_origin(self):
        o = self.headers.get('Origin', '')
        return (not o) or o in ORIGINS or o.startswith('http://127.0.0.1:') or o.startswith('http://localhost:')

    def js(self, obj, code=200):
        b = json.dumps(obj, ensure_ascii=False).encode('utf-8')
        self.send_response(code); self.cors()
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Length', str(len(b))); self.end_headers(); self.wfile.write(b)

    def do_OPTIONS(self):
        self.send_response(204); self.cors(); self.send_header('Content-Length', '0'); self.end_headers()

    def body(self):
        n = int(self.headers.get('Content-Length') or 0)
        try:
            return json.loads(self.rfile.read(n).decode('utf-8') or '{}') if n else {}
        except Exception:
            return {}

    def do_GET(self):
        if not self.ok_origin():
            return self.js({'ok': False, 'err': 'origin'}, 403)
        u = urllib.parse.urlparse(self.path); qs = urllib.parse.parse_qs(u.query)
        if u.path == '/status':
            c = load()
            g2 = bool(state['g2'] and state['g2'].poll() is None)
            return self.js({'ok': True, 'v': VER, 'hasAcc': bool(c.get('user')), 'ip': state['ip'], 'model': state['model'],
                            'g2': g2, 'gport': GP, 'camOk': state['camOk'], 'finding': state['finding'], 'err': state['err'],
                            'ptzX': c.get('ptzX', -1), 'talk': bool(c.get('tpw')),
                            'phone': {'url': 'http://%s:%d' % (my_ip(), LP), 'pin': get_pin(), 'n': len(load().get('tokens', []))}})
        if u.path == '/ptz':
            return self.js(ptz((qs.get('d') or [''])[0], (qs.get('big') or ['0'])[0] == '1'))
        if u.path in ('/', '/guard.html'):
            try:
                with open(os.path.join(BASE, 'guard.html'), 'rb') as f:
                    b = f.read()
            except Exception:
                b = '<meta charset=utf-8><h1>화면 파일이 없어요</h1>'.encode('utf-8')
            self.send_response(200); self.send_header('Content-Type', 'text/html; charset=utf-8')
            self.send_header('Cache-Control', 'no-store'); self.send_header('Content-Length', str(len(b))); self.end_headers(); self.wfile.write(b)
            return
        if u.path == '/find':
            threading.Thread(target=connect, kwargs={'force_find': True}, daemon=True).start()
            return self.js({'ok': True})
        return self.js({'ok': False, 'err': 'not found'}, 404)

    def do_POST(self):
        if not self.ok_origin():
            return self.js({'ok': False, 'err': 'origin'}, 403)
        u = urllib.parse.urlparse(self.path); b = self.body()
        if u.path == '/setup':
            user = (b.get('user') or '').strip(); pw = b.get('pw') or ''
            if not user or not pw:
                return self.js({'ok': False, 'err': '아이디와 비밀번호를 넣어 주세요'})
            ip, model, err = find_camera(user, pw, (b.get('ip') or load().get('ip') or '').strip())
            if not ip:
                return self.js({'ok': False, 'err': err})
            c = load(); c.update({'user': user, 'pw': pw, 'ip': ip, 'model': model}); save(c)
            log('계정 저장, 카메라 ' + ip + ' ' + model)
            connect()
            return self.js({'ok': True, 'ip': ip, 'model': model})
        if u.path == '/talk':
            pw = b.get('pw') or ''
            c = load()
            if not c.get('user'):
                return self.js({'ok': False, 'err': '카메라 계정을 먼저 넣어 주세요'})
            if not pw:
                c.pop('tpw', None)
            else:
                c['tpw'] = pw
            save(c); log('말하기 설정 ' + ('저장' if pw else '지움'))
            with lock:
                if state['ip']:
                    write_yaml(c, state['ip']); start_g2()
            return self.js({'ok': True})
        if u.path == '/phone_reset':
            c = load(); c['tokens'] = []; c['pin'] = '%06d' % secrets.randbelow(1000000); save(c)
            log('휴대폰 연결 모두 끊음, 새 번호')
            return self.js({'ok': True})
        if u.path == '/flip':
            c = load(); c['ptzX'] = -float(c.get('ptzX', -1)); save(c)
            return self.js({'ok': True, 'ptzX': c['ptzX']})
        if u.path == '/forget':
            with lock:
                stop_g2()
                for f in (CFG, YAML):
                    try: os.remove(f)
                    except Exception: pass
                state.update({'ip': '', 'model': '', 'camOk': False, 'err': ''})
            log('계정 지움')
            return self.js({'ok': True})
        return self.js({'ok': False, 'err': 'not found'}, 404)


# ---------- 집 와이파이 휴대폰 연결 (연결 번호를 넣은 휴대폰만) ----------
fails = []


def get_pin():
    c = load()
    if not c.get('pin'):
        c['pin'] = '%06d' % secrets.randbelow(1000000); save(c)
    return c['pin']


PIN_PAGE = '''<!doctype html><html lang="ko"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>안전 지킴이 연결</title><style>body{margin:0;font-family:sans-serif;background:#1f3a5f;color:#fff;display:flex;min-height:100vh;align-items:center;justify-content:center}
.b{background:#fff;color:#111;border-radius:24px;padding:28px 22px;width:88vw;max-width:460px;text-align:center}h1{font-size:30px;margin:0 0 10px}p{font-size:20px;line-height:1.5;margin:0 0 16px}
input{width:100%;box-sizing:border-box;font-size:40px;text-align:center;letter-spacing:8px;padding:12px;border:3px solid #1f3a5f;border-radius:16px}
button{width:100%;margin-top:16px;height:72px;border:0;border-radius:18px;background:#c92a2a;color:#fff;font-size:28px;font-weight:800}.e{color:#c92a2a;font-weight:800;font-size:20px;min-height:28px}</style></head>
<body><form class="b" method="get" action="/pair"><h1>🛡 안전 지킴이</h1><p>처음 한 번만 연결 번호 6자리를 넣어 주세요.<br>(포스기 안전 지킴이 설정에 있어요)</p>
<input name="pin" inputmode="numeric" maxlength="6" autocomplete="off" required><div class="e">{E}</div><button type="submit">연결하기</button></form></body></html>'''


def lan_reply(conn, code, body, ctype='text/html; charset=utf-8', extra=''):
    b = body.encode('utf-8') if isinstance(body, str) else body
    conn.sendall(('HTTP/1.1 %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nCache-Control: no-store\r\nConnection: close\r\n%s\r\n'
                  % (code, ctype, len(b), extra)).encode('utf-8') + b)


def pipe(a, b):
    try:
        while True:
            d = a.recv(65536)
            if not d:
                break
            b.sendall(d)
    except Exception:
        pass
    for s in (a, b):
        try: s.shutdown(socket.SHUT_RDWR)
        except Exception: pass


def lan_handle(conn):
    try:
        conn.settimeout(30); buf = b''
        while b'\r\n\r\n' not in buf:
            d = conn.recv(65536)
            if not d or len(buf) > 65536:
                return
            buf += d
        head, rest = buf.split(b'\r\n\r\n', 1)
        lines = head.decode('latin-1').split('\r\n')
        parts = lines[0].split(' ')
        if len(parts) < 3:
            return
        path = parts[1]; hd = {}
        for l in lines[1:]:
            k, _, v = l.partition(':'); hd[k.strip().lower()] = v.strip()
        u = urllib.parse.urlparse(path); qs = urllib.parse.parse_qs(u.query)
        ck = {}
        for kv in hd.get('cookie', '').split(';'):
            k, _, v = kv.strip().partition('='); ck[k] = v
        c = load(); toks = c.get('tokens', [])
        authed = bool(ck.get('bdb_t')) and ck.get('bdb_t') in toks
        if u.path == '/pair':
            now = time.time()
            while fails and now - fails[0] > 600:
                fails.pop(0)
            if len(fails) >= 5:
                return lan_reply(conn, '200 OK', PIN_PAGE.replace('{E}', '여러 번 틀려서 10분 뒤에 다시 넣어 주세요'))
            if (qs.get('pin') or [''])[0].strip() == get_pin():
                t = secrets.token_urlsafe(24); c = load(); c['tokens'] = (c.get('tokens', []) + [t])[-6:]; save(c)
                log('휴대폰 연결됨')
                return lan_reply(conn, '302 Found', '', extra='Location: /\r\nSet-Cookie: bdb_t=%s; Max-Age=315360000; Path=/; HttpOnly; SameSite=Lax\r\n' % t)
            fails.append(now)
            return lan_reply(conn, '200 OK', PIN_PAGE.replace('{E}', '번호가 맞지 않아요'))
        if not authed:
            return lan_reply(conn, '200 OK', PIN_PAGE.replace('{E}', ''))
        if u.path in ('/', '/guard.html', '/phone'):
            try:
                with open(os.path.join(BASE, 'guard.html'), 'rb') as f:
                    b = f.read()
            except Exception:
                b = '화면 파일이 없어요'.encode('utf-8')
            return lan_reply(conn, '200 OK', b)
        target = GP if u.path.startswith('/api/') else HP
        up = 'upgrade' in hd.get('connection', '').lower()
        keep = [l for l in lines[1:] if l.split(':', 1)[0].strip().lower() not in ('origin', 'host', 'cookie', 'referer') + (() if up else ('connection', 'keep-alive'))]
        req = '\r\n'.join([lines[0]] + keep + ['Host: 127.0.0.1:%d' % target] + ([] if up else ['Connection: close'])) + '\r\n\r\n'
        s = socket.create_connection(('127.0.0.1', target), 5)
        conn.settimeout(None); s.settimeout(None)
        s.sendall(req.encode('latin-1') + rest)
        t = threading.Thread(target=pipe, args=(conn, s), daemon=True); t.start()
        pipe(s, conn); t.join(5)
        s.close()
    except Exception as e:
        log('휴대폰 연결 오류 ' + str(e)[:80])
    finally:
        try: conn.close()
        except Exception: pass


def lan_server():
    while True:
        try:
            ls = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
            ls.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            ls.bind((LH, LP)); ls.listen(32)
            log('휴대폰 연결 열림 %d' % LP)
            while True:
                cn, _ = ls.accept()
                threading.Thread(target=lan_handle, args=(cn,), daemon=True).start()
        except Exception as e:
            log('휴대폰 연결 서버 오류 ' + str(e)[:80]); time.sleep(10)


class S(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True


if __name__ == '__main__':
    try:
        srv = S(('127.0.0.1', HP), H)
    except OSError:
        print('이미 켜져 있어요'); sys.exit(0)
    log('도우미 시작 ' + VER)
    threading.Thread(target=connect, daemon=True).start()
    threading.Thread(target=watcher, daemon=True).start()
    threading.Thread(target=lan_server, daemon=True).start()
    try:
        srv.serve_forever()
    finally:
        stop_g2()
