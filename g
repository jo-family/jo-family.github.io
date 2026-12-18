#!/data/data/com.termux/files/usr/bin/bash
# 봉다방 안전 지킴이 설치 v001 (2026-12-18) - 부모님 포스기 Termux에서 한 번 실행
# 실행: curl -sL jo-family.github.io/parents/pos/guard/setup.sh | bash
U=https://jo-family.github.io/parents/pos/guard
D=$HOME/guard
G2V=v1.11.0
mkdir -p "$D" "$HOME/.termux/boot"
echo "== 1/4 프로그램 목록 갱신 =="
export DEBIAN_FRONTEND=noninteractive
yes | pkg update -y >/dev/null 2>&1 || true
n=0; until apt-get install -y --no-install-recommends -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold python curl; do n=$((n+1)); [ $n -ge 8 ] && { echo "!! 파이썬 설치 실패 (인터넷 확인)"; exit 1; }; echo "-- 인터넷 끊김, 20초 뒤 다시 ($n/8)"; sleep 20; done
echo "== 2/4 영상 프로그램(go2rtc $G2V) 받기 =="
case "$(uname -m)" in
  aarch64|arm64) A=arm64 ;;
  armv7l|armv8l|arm*) A=arm ;;
  x86_64) A=amd64 ;;
  i686|i386) A=386 ;;
  *) A=arm ;;
esac
if [ ! -x "$D/go2rtc" ] || [ "$(cat "$D/go2rtc.ver" 2>/dev/null)" != "$G2V-$A" ]; then
  curl -fL --retry 10 --retry-all-errors --retry-delay 10 -C - -o "$D/go2rtc.new" "https://github.com/AlexxIT/go2rtc/releases/download/$G2V/go2rtc_linux_$A" || { echo "!! go2rtc 받기 실패"; exit 1; }
  mv "$D/go2rtc.new" "$D/go2rtc"; chmod 700 "$D/go2rtc"; echo "$G2V-$A" > "$D/go2rtc.ver"
fi
"$D/go2rtc" -version || { echo "!! go2rtc 실행 안 됨 ($A)"; exit 1; }
echo "== 3/4 도우미 받기 =="
curl -fsL --retry 3 -o "$D/helper.py" "$U/helper.py?t=$(date +%s)" || { echo "!! 도우미 받기 실패"; exit 1; }
chmod 700 "$D"
cat > "$HOME/.termux/boot/guard.sh" <<'EOF'
#!/data/data/com.termux/files/usr/bin/sh
termux-wake-lock
cd "$HOME/guard" && nohup python helper.py >/dev/null 2>&1 &
EOF
chmod 700 "$HOME/.termux/boot/guard.sh"
echo "== 4/4 켜기 =="
pkill -f "python helper.py" 2>/dev/null; pkill -f "guard/go2rtc" 2>/dev/null; pkill -x go2rtc 2>/dev/null
sleep 1
sh "$HOME/.termux/boot/guard.sh"
sleep 4
if curl -s http://127.0.0.1:1985/status; then echo; echo "★ 설치 완료. 봉다방 > 안전 지킴이를 눌러 보세요."; else echo "!! 도우미가 켜지지 않았어요. guard/guard.log 확인"; fi
