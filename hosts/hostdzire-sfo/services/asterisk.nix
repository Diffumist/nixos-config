{
  config,
  lib,
  pkgs,
  ...
}:
let
  sipDomain = "sip.diffumist.dn42";
  dn42Ipv4 = "172.22.64.66";
  dn42Ipv6 = "fd22:1056:95a4:2::1";
  sipPort = 5060;
  rtpStartPort = 10000;
  rtpEndPort = 10100;
  ownPool = config.my.services.dn42.mesh.ipv4Pool;
  fallbackResolvers = [
    "1.0.0.1"
    "8.8.4.4"
    "2606:4700:4700::1001"
    "2001:4860:4860::8844"
  ];
  asteriskPrompts = pkgs.runCommand "asterisk-prompts" { } ''
    mkdir -p "$out"
    ${pkgs.mili-tts}/bin/mili-tts --stdin <<EOF
    $out/voicemail-greeting.sln24	您好，您拨打的用户暂时无人接听，请在提示音后留言，留言后请挂机。The subscriber you have dialed is not available. Please leave a message after the tone, then hang up.
    $out/ivr-menu.sln24	您好，欢迎使用零六四二语音服务。呼叫用户请按一，报时服务请按二，回音测试请按三，语音留言请按四，重新收听请按零。Welcome to zero six four two voice services. For the subscriber, press 1. For the speaking clock, press 2. For the echo test, press 3. To leave a message, press 4. To repeat this menu, press 0.
    $out/ivr-invalid.sln24	您输入的按键有误，请重新选择。Invalid entry. Please try again.
    $out/ivr-timeout.sln24	您长时间未按键，感谢您的来电，再见。No selection was received. Thank you for calling. Goodbye.
    $out/echo-start.sln24	欢迎使用回音测试服务，请对着话筒说话，完成后请按井号键返回主菜单。Echo test active. Please speak into the microphone. Press the pound key to return to the main menu.
    $out/echo-done.sln24	回音测试已结束，正在为您返回主菜单。Echo test complete. Returning to the main menu.
    $out/enum-not-found.sln24	对不起，您拨打的号码是空号，请核对后再拨。Sorry, the number you have dialed does not exist. Please check the number and try again.
    EOF
    for f in voicemail-greeting ivr-menu ivr-invalid ivr-timeout echo-start echo-done enum-not-found; do
      test -s "$out/$f.sln24"
    done
  '';
  speakingClock = pkgs.writers.writePython3 "speaking-clock" { } ''
    import datetime
    import math
    import os
    import subprocess
    import sys
    import tempfile
    import time

    MILI_TTS = (
        "${pkgs.mili-tts}"
        "/bin/mili-tts"
    )
    SAMPLE_RATE = 24000.0
    BEIJING_TZ = datetime.timezone(datetime.timedelta(hours=8))
    UTC_TZ = datetime.timezone.utc
    ROUNDS = 4
    LEAD_SECONDS = 6.2
    POST_SPEECH_GAP = 0.35

    DIGITS = "零一二三四五六七八九"
    WEEKDAYS = ("一", "二", "三", "四", "五", "六", "日")
    EN_UNDER_20 = (
        "zero", "one", "two", "three", "four", "five", "six", "seven",
        "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen",
        "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
    )
    EN_TENS = ("", "", "twenty", "thirty", "forty", "fifty")


    def zh_num(n: int) -> str:
        if n < 10:
            return DIGITS[n]
        tens, ones = divmod(n, 10)
        head = "十" if tens == 1 else f"{DIGITS[tens]}十"
        return head if ones == 0 else f"{head}{DIGITS[ones]}"


    def zh_year(year: int) -> str:
        return "".join(DIGITS[int(ch)] for ch in str(year))


    def en_num(n: int) -> str:
        if n < 20:
            return EN_UNDER_20[n]
        tens, ones = divmod(n, 10)
        if ones == 0:
            return EN_TENS[tens]
        return f"{EN_TENS[tens]} {EN_UNDER_20[ones]}"


    def format_date(dt: datetime.datetime) -> str:
        return (
            f"今天是{zh_year(dt.year)}年{zh_num(dt.month)}月"
            f"{zh_num(dt.day)}日，星期{WEEKDAYS[dt.weekday()]}。"
        )


    def format_time_zh(dt: datetime.datetime) -> str:
        hour = "两" if dt.hour == 2 else zh_num(dt.hour)
        if dt.minute == 0 and dt.second == 0:
            return f"北京时间，{hour}点整。"
        if dt.minute == 0:
            return f"北京时间，{hour}点零分{zh_num(dt.second)}秒。"
        minute = f"零{DIGITS[dt.minute]}" if dt.minute < 10 else zh_num(dt.minute)
        if dt.second == 0:
            return f"北京时间，{hour}点{minute}分整。"
        return f"北京时间，{hour}点{minute}分{zh_num(dt.second)}秒。"


    def format_time_en(dt: datetime.datetime) -> str:
        prefix = "At the tone, UTC time will be"
        hour = en_num(dt.hour)
        if dt.minute == 0 and dt.second == 0:
            return f"{prefix} {hour} hundred hours."
        if dt.minute == 0:
            return f"{prefix} {hour} hundred, and {en_num(dt.second)} seconds."
        if dt.minute < 10:
            minute = f"oh {en_num(dt.minute)}"
        else:
            minute = en_num(dt.minute)
        if dt.second == 0:
            return f"{prefix} {hour} {minute} exactly."
        return f"{prefix} {hour} {minute}, and {en_num(dt.second)} seconds."


    def format_tick(target: float, idx: int) -> str:
        if idx % 2 == 0:
            dt = datetime.datetime.fromtimestamp(target, BEIJING_TZ)
            return format_time_zh(dt)
        dt = datetime.datetime.fromtimestamp(target, UTC_TZ)
        return format_time_en(dt)


    def read_agi_env() -> None:
        while True:
            line = sys.stdin.readline()
            if not line or line == "\n":
                break


    def agi_cmd(cmd: str) -> bool:
        try:
            sys.stdout.write(f"{cmd}\n")
            sys.stdout.flush()
            resp = sys.stdin.readline()
        except BrokenPipeError:
            return False
        if not resp or not resp.startswith("200 "):
            return False
        return "result=-1" not in resp


    def synth(proc: subprocess.Popen, out_path: str, text: str) -> float:
        assert proc.stdin is not None and proc.stdout is not None
        proc.stdin.write(f"{out_path}\t{text}\n")
        proc.stdin.flush()
        resp = proc.stdout.readline().strip()
        if not resp.startswith("OK "):
            raise RuntimeError(f"mili-tts failed: {resp}")
        return int(resp.split()[1]) / SAMPLE_RATE


    def next_ten_sec(now: float, min_lead: float) -> float:
        return math.ceil((now + min_lead) / 10.0) * 10.0


    def main() -> None:
        read_agi_env()
        proc = subprocess.Popen(
            [MILI_TTS, "--stdin"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            text=True,
        )
        try:
            assert proc.stdout is not None
            if proc.stdout.readline().strip() != "READY":
                return

            with tempfile.TemporaryDirectory(prefix="speaking-clock-") as tmpdir:
                now = time.time()
                first_gap = math.ceil(now / 10.0) * 10.0 - now
                played_intro = False
                if first_gap < LEAD_SECONDS:
                    dt_now = datetime.datetime.fromtimestamp(now, BEIJING_TZ)
                    intro_base = os.path.join(tmpdir, "intro")
                    synth(proc, f"{intro_base}.sln24", format_date(dt_now))
                    if not agi_cmd(f'STREAM FILE {intro_base} ""'):
                        return
                    played_intro = True

                target = 0.0
                for idx in range(ROUNDS):
                    now = time.time()
                    min_target = next_ten_sec(now, LEAD_SECONDS)
                    target = max(min_target, target + 10.0)
                    audio_base = os.path.join(tmpdir, f"tick-{idx}")
                    audio_path = f"{audio_base}.sln24"

                    dur = synth(proc, audio_path, format_tick(target, idx))
                    if target - time.time() < dur + 0.15:
                        target += 10.0
                        dur = synth(proc, audio_path, format_tick(target, idx))

                    lead = target - time.time() - dur - POST_SPEECH_GAP
                    if lead > 0 and (idx > 0 or played_intro or lead <= 1.5):
                        time.sleep(lead)

                    if not agi_cmd(f'STREAM FILE {audio_base} ""'):
                        return

                    remaining = target - time.time()
                    if remaining > 0:
                        time.sleep(remaining)
                    if not agi_cmd('STREAM FILE beep ""'):
                        return
        finally:
            if proc.stdin is not None:
                proc.stdin.close()
            try:
                proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                proc.kill()


    if __name__ == "__main__":
        main()
  '';
  voicemailNotify = pkgs.writers.writePython3 "voicemail-notify" { } ''
    import glob
    import json
    import os
    import subprocess
    import sys
    import urllib.request

    TOKEN_PATH = "${config.secretspec.templates."asterisk-ntfy-token".path}"
    TINYASR = "${pkgs.tinyasr}/bin/tinyasr"  # noqa: E501
    NTFY_URL = "https://ntfy.diffumist.me"
    NTFY_TOPIC = "in-svc"
    SPOOL_ROOT = "/var/spool/asterisk/voicemail"


    def latest_msg(context: str, mailbox: str) -> tuple[dict[str, str], str]:
        inbox = os.path.join(SPOOL_ROOT, context, mailbox, "INBOX")
        files = sorted(glob.glob(os.path.join(inbox, "msg*.txt")))
        if not files:
            return {}, ""
        txt_path = files[-1]
        meta: dict[str, str] = {}
        with open(txt_path, encoding="utf-8", errors="replace") as fh:
            for line in fh:
                if "=" in line:
                    key, val = line.split("=", 1)
                    meta[key.strip()] = val.strip()
        base = txt_path[:-4]
        audio_path = ""
        for ext in (".wav16", ".wav", ".WAV"):
            candidate = base + ext
            if os.path.isfile(candidate):
                audio_path = candidate
                break
        return meta, audio_path


    def transcribe(audio_path: str) -> str:
        if not audio_path:
            return ""
        try:
            res = subprocess.run(
                [TINYASR, audio_path],
                capture_output=True,
                text=True,
                timeout=30,
            )
            if res.returncode == 0:
                return res.stdout.strip()
            sys.stderr.write(f"tinyasr failed: {res.stderr.strip()}\n")
        except Exception as exc:
            sys.stderr.write(f"tinyasr error: {exc}\n")
        return ""


    def main() -> None:
        if len(sys.argv) < 4:
            return
        context, mailbox, new_str = sys.argv[1], sys.argv[2], sys.argv[3]
        try:
            new_count = int(new_str)
        except ValueError:
            return
        if new_count <= 0:
            return

        with open(TOKEN_PATH, encoding="utf-8") as fh:
            token = fh.read().strip()

        meta, audio_path = latest_msg(context, mailbox)
        caller = meta.get("callerid") or "未知来电"
        duration = meta.get("duration")
        dur_part = f" · 时长 {duration}s" if duration else ""
        header = (
            f"来电：{caller}{dur_part}"
            f"（信箱 {mailbox} 未读 {new_count} 条）"
        )
        transcript = transcribe(audio_path)
        message = f"{header}\n留言：{transcript}" if transcript else header
        body = json.dumps(
            {
                "topic": NTFY_TOPIC,
                "title": "Asterisk 新语音留言",
                "message": message,
                "tags": ["telephone_receiver", "voicemail"],
            }
        ).encode("utf-8")
        req = urllib.request.Request(
            NTFY_URL,
            data=body,
            headers={
                "Authorization": f"Bearer {token}",
                "Content-Type": "application/json",
            },
            method="POST",
        )
        try:
            with urllib.request.urlopen(req, timeout=10):
                pass
        except Exception as exc:
            sys.stderr.write(f"voicemail-notify failed: {exc}\n")


    if __name__ == "__main__":
        main()
  '';
in
{
  imports = [ ../../../profiles/common/services/ntfy/publisher.nix ];

  secretspec = {
    enable = true;
    providers.sops-asterisk = "sops:../nixos-secrets/hosts/hostdzire-sfo/services/asterisk.yaml";
    secrets."asterisk/phone_password" = {
      description = "Asterisk phone extension password";
      providers = [ "sops-asterisk" ];
    };
    templates."asterisk-phone-auth.conf" = {
      owner = "asterisk";
      restartUnits = [ "asterisk.service" ];
      content = ''
        [phone]
        type=auth
        username=phone
        password=${config.secretspec.placeholder."asterisk/phone_password"}
      '';
    };
    templates."asterisk-ntfy-token" = {
      owner = "asterisk";
      mode = "0400";
      restartUnits = [ "asterisk.service" ];
      content = config.secretspec.placeholder."ntfy/in_pub_token";
    };
  };

  networking.nameservers = lib.mkBefore fallbackResolvers;

  networking.firewall.extraInputRules = ''
    iifname "wg-*" ip saddr 172.20.0.0/14 udp dport ${toString sipPort} accept
    iifname "wg-*" ip saddr ${ownPool} tcp dport ${toString sipPort} accept
    iifname "wg-*" ip saddr 172.20.0.0/14 udp dport ${toString rtpStartPort}-${toString rtpEndPort} accept
    iifname "wg-*" ip6 saddr fd00::/8 udp dport ${toString sipPort} accept
    iifname "wg-*" ip6 saddr fd00::/8 udp dport ${toString rtpStartPort}-${toString rtpEndPort} accept
  '';

  my.services.dn42.mesh.extraInputRules = ''
    udp dport ${toString sipPort} accept
    ip saddr ${ownPool} tcp dport ${toString sipPort} accept
    udp dport ${toString rtpStartPort}-${toString rtpEndPort} accept
  '';

  environment.etc."tel42verifier/enum_config.yaml".text = ''
    default:
      domain: "tel.dn42"
      nameservers:
        - "172.20.0.53"
        - "172.23.0.53"
        - "fd42:d42:d42:54::1"
        - "fd42:d42:d42:53::1"
      dnssec: true
  '';

  services.asterisk = {
    enable = true;
    confFiles = {
      "modules.conf" = ''
        [modules]
        autoload=yes
        load = res_pjsip_endpoint_identifier_anonymous.so
        noload = app_alarmreceiver.so
        noload = app_festival.so
        noload = app_followme.so
        noload = app_minivm.so
        noload = cdr_custom.so
        noload = cdr_manager.so
        noload = cdr_sqlite3_custom.so
        noload = cel_custom.so
        noload = cel_sqlite3_custom.so
        noload = chan_motif.so
        noload = pbx_ael.so
        noload = pbx_lua.so
        noload = res_hep.so
        noload = res_hep_pjsip.so
        noload = res_hep_rtcp.so
        noload = res_http_media_cache.so
        noload = res_pjsip_notify.so
        noload = res_prometheus.so
        noload = res_stun_monitor.so
        noload = res_xmpp.so
      '';

      "pjsip.conf" = ''
        [global]
        type=global
        endpoint_identifier_order=ip,username,anonymous
        user_agent=${sipDomain}

        [transport-udp-v4]
        type=transport
        protocol=udp
        bind=${dn42Ipv4}

        [transport-udp-v6]
        type=transport
        protocol=udp
        bind=${dn42Ipv6}

        [transport-tcp-v4]
        type=transport
        protocol=tcp
        bind=${dn42Ipv4}

        [anonymous]
        type=endpoint
        context=from-tel42
        disallow=all
        allow=opus,g722,ulaw,alaw
        dtmf_mode=auto
        direct_media=no
        allow_subscribe=no

        ; The phone reaches us through a proxy that exits on one of our own
        ; DN42 nodes, so its packets arrive from our address pool only.
        [phone]
        type=endpoint
        context=from-phone
        callerid=diffumist <+042406420642>
        disallow=all
        allow=opus,g722,ulaw,alaw
        dtmf_mode=auto
        auth=phone
        aors=phone
        direct_media=no
        rtp_symmetric=yes
        force_rport=yes
        rewrite_contact=yes
        deny=0.0.0.0/0.0.0.0
        deny=::/0
        permit=${ownPool}

        [phone]
        type=aor
        max_contacts=1
        remove_existing=yes
        qualify_frequency=30

        #include ${config.secretspec.templates."asterisk-phone-auth.conf".path}
      '';

      "extensions.conf" = ''
        [general]
        static=yes
        writeprotect=yes

        [from-tel42]
        exten => _+X!,1,NoOp(Inbound Telephony42 call to ''${EXTEN} from ''${CALLERID(all)})
          same => n,Goto(tel42-verify,''${EXTEN},1)
        exten => _X!,1,NoOp(Inbound Telephony42 call to ''${EXTEN} from ''${CALLERID(all)})
          same => n,Goto(tel42-verify,+''${EXTEN},1)
        exten => s,1,Hangup(21)
        exten => i,1,Hangup(21)

        [tel42-verify]
        exten => _+X!,1,Set(CALLED_EXTEN=''${EXTEN})
          same => n,Set(CALLERID_NUM=''${CALLERID(num)})
          same => n,Set(REAL_SRC=''${CHANNEL(pjsip,remote_addr)})
          same => n,AGI(tel42verifier,''${CALLERID_NUM},''${REAL_SRC})
          same => n,GotoIf($["''${ENUM_VERIFY_RESULT}" = "PASS"]?trusted,1)
          same => n,Goto(reject,1)

        exten => trusted,1,NoOp(Verified Telephony42 caller ''${CALLERID_NUM} -> ''${CALLED_EXTEN})
          same => n,Set(JITTERBUFFER(adaptive)=default)
          same => n,ExecIf($["''${ENUM_CID_NAME}" != ""]?Set(CALLERID(name)=''${ENUM_CID_NAME}))
          same => n,Goto(from-tel42-verified,''${CALLED_EXTEN},1)

        exten => reject,1,NoOp(Rejected caller because ''${ENUM_VERIFY_RESULT})
          same => n,Hangup(21)

        [from-tel42-verified]
        exten => +04240642,1,Goto(ivr,s,1)
        exten => +042406420642,1,Dial(PJSIP/phone,25)
          same => n,Goto(inbox,600,1)
        exten => +042406420117,1,Goto(speaking-clock,s,1)
        exten => i,1,Hangup(1)

        [ivr]
        exten => s,1,Answer()
          same => n,Set(IVR_TRIES=0)
          same => n,Wait(0.5)
          same => n(menu),Set(TIMEOUT(digit)=3)
          same => n,Set(TIMEOUT(response)=8)
          same => n,Background(${asteriskPrompts}/ivr-menu)
          same => n,WaitExten(8)

        exten => 1,1,Dial(PJSIP/phone,25)
          same => n,Goto(inbox,600,1)
        exten => 2,1,Goto(speaking-clock,s,1)
        exten => 3,1,Goto(lab,600,1)
        exten => 4,1,Goto(inbox,600,1)
        exten => 0,1,Goto(s,menu)
        exten => *,1,Goto(s,menu)

        exten => i,1,Set(IVR_TRIES=$[''${IVR_TRIES} + 1])
          same => n,GotoIf($[''${IVR_TRIES} >= 3]?bye)
          same => n,Playback(${asteriskPrompts}/ivr-invalid)
          same => n,Goto(s,menu)
          same => n(bye),Playback(${asteriskPrompts}/ivr-timeout)
          same => n,Hangup()

        exten => t,1,Set(IVR_TRIES=$[''${IVR_TRIES} + 1])
          same => n,GotoIf($[''${IVR_TRIES} >= 2]?bye)
          same => n,Goto(s,menu)
          same => n(bye),Playback(${asteriskPrompts}/ivr-timeout)
          same => n,Hangup()

        [speaking-clock]
        exten => s,1,Answer()
          same => n,Set(TIMEOUT(absolute)=90)
          same => n,AGI(speaking-clock)
          same => n,Hangup()

        [inbox]
        exten => 600,1,Answer()
          same => n,Wait(0.5)
          same => n,Playback(${asteriskPrompts}/voicemail-greeting)
          same => n,VoiceMail(600@default,s)
          same => n,Hangup()

        [lab]
        exten => 600,1,Answer()
          same => n,Set(TIMEOUT(absolute)=120)
          same => n,Playback(${asteriskPrompts}/echo-start)
          same => n,Echo()
          same => n,Playback(${asteriskPrompts}/echo-done)
          same => n,Goto(ivr,s,1)

        [from-phone]
        include => outbound-tel42
        exten => 0,1,Goto(ivr,s,1)
        exten => 117,1,Goto(speaking-clock,s,1)
        exten => 600,1,Goto(lab,600,1)
        exten => *97,1,Answer()
          same => n,VoiceMailMain(600@default)
          same => n,Hangup()

        [outbound-tel42]
        exten => _042X!,1,Goto(outbound-tel42,+''${EXTEN},1)
        exten => _+042X!,1,NoOp(Resolving Telephony42 destination ''${EXTEN})
          same => n,Set(JITTERBUFFER(adaptive)=default)
          same => n,Set(TEL42_TARGET=''${ENUMLOOKUP(''${EXTEN},sip,,1,tel.dn42)})
          same => n,GotoIf($["''${TEL42_TARGET}" != ""]?dial)
          same => n,Answer()
          same => n,Playback(${asteriskPrompts}/enum-not-found)
          same => n,Hangup(3)
          same => n(dial),Dial(PJSIP/anonymous/sip:''${TEL42_TARGET},60)
          same => n,Hangup()
      '';

      "enum.conf" = ''
        [general]
        search => tel.dn42
      '';

      "voicemail.conf" = ''
        [general]
        format = wav16|wav
        maxsecs = 180
        externnotify = ${voicemailNotify}

        [default]
        600 => 0642,DN42 Inbox
      '';

      "rtp.conf" = ''
        [general]
        rtpstart=${toString rtpStartPort}
        rtpend=${toString rtpEndPort}
        strictrtp=yes
        icesupport=no
      '';
    };
  };

  my.systemd.harden = [ "asterisk" ];

  systemd.services.asterisk = {
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    restartIfChanged = lib.mkForce true;
    restartTriggers = lib.mapAttrsToList (
      name: _: config.environment.etc."asterisk/${name}".source
    ) config.services.asterisk.confFiles;
    preStart = lib.mkAfter ''
      install -d -m755 /var/lib/asterisk/agi-bin
      ln -sfn ${pkgs.tel42verifier}/bin/tel42verifier /var/lib/asterisk/agi-bin/tel42verifier
      ln -sfn ${speakingClock} /var/lib/asterisk/agi-bin/speaking-clock
    '';
    serviceConfig = {
      # Upstream preStart initializes /var/{lib,spool,log}/asterisk as root before dropping via -U asterisk.
      ProtectSystem = "full";
      CapabilityBoundingSet = [
        "CAP_CHOWN"
        "CAP_DAC_OVERRIDE"
        "CAP_FOWNER"
        "CAP_SETGID"
        "CAP_SETUID"
      ];
      SystemCallFilter = [
        "@system-service"
        "@setuid"
        "@chown"
        "~@clock @cpu-emulation @debug @module @mount @obsolete @raw-io @reboot @swap"
      ];
    };
  };

  my.networking.usedTCPPorts.asterisk-sip = sipPort;
  my.networking.usedUDPPorts = {
    asterisk-sip = sipPort;
  }
  // lib.listToAttrs (
    map (port: lib.nameValuePair "asterisk-rtp/${toString port}" port) (
      lib.range rtpStartPort rtpEndPort
    )
  );
}
