"""Run with impacket, wsgidav and cheroot installed. No personal shares or audio."""

import os, tempfile, wave, threading, logging, subprocess, socket
from pathlib import Path
from impacket import smbserver
from impacket.ntlm import compute_lmhash, compute_nthash
from wsgidav.wsgidav_app import WsgiDAVApp
from cheroot.wsgi import Server

logging.disable(logging.CRITICAL)
user = "Fixture User"
pw = "LocalFixture"
with tempfile.TemporaryDirectory() as root:
    for name in ["One", "Two"]:
        folder = (
            Path(root)
            / "Test Artist"
            / ("Test Artist - Álbum " + name + " - 2026 - WAV")
        )
        folder.mkdir(parents=True)
        for title in [
            "01 Test Artist feat. Guest - Sample.wav",
            "02 Test Artist - More.wav",
        ]:
            with wave.open(str(folder / title), "w") as w:
                w.setparams((1, 2, 44100, 0, "NONE", ""))
                w.writeframes(bytes(range(256)) * 2000)
        (folder / "Cover.JPG").write_bytes(b"cover")
        (folder / "folder.png").write_bytes(b"other")
        (folder / "ignore.exe").write_bytes(b"")
        (folder / ".hidden.mp3").write_bytes(b"")
    s = smbserver.SimpleSMBServer(listenAddress="127.0.0.1", listenPort=15445)
    s.addShare("Music Share", root, readOnly="yes")
    s.setSMB2Support(True)
    s.addCredential(user, 0, compute_lmhash(pw), compute_nthash(pw))
    threading.Thread(target=s.start, daemon=True).start()
    app = WsgiDAVApp(
        {
            "provider_mapping": {"/": root},
            "http_authenticator": {
                "accept_basic": True,
                "accept_digest": False,
                "default_to_digest": False,
            },
            "simple_dc": {"user_mapping": {"*": {user: {"password": pw}}}},
            "verbose": 0,
            "logging": {"enable": False},
        }
    )

    def readonly(environ, start_response):
        if environ["REQUEST_METHOD"] not in ("PROPFIND", "GET"):
            start_response("403 Forbidden", [])
            return []
        return app(environ, start_response)

    web = Server(("127.0.0.1", 18091), readonly)
    web.prepare()
    threading.Thread(target=web.serve, daemon=True).start()
    try:
        with socket.socket() as unavailable:
            unavailable.bind(("127.0.0.1", 0))
            env = dict(
                os.environ,
                MEIKYO_FOLDER_FIXTURES="1",
                MEIKYO_UNAVAILABLE_PORT=str(unavailable.getsockname()[1]),
            )
            subprocess.run(
                ["bash", "Tools/ServerChecks.sh"],
                cwd=Path(__file__).resolve().parents[1],
                env=env,
                check=True,
            )
    finally:
        web.stop()
        s.stop()
